import { ConflictException, ForbiddenException, Injectable, NotFoundException, ServiceUnavailableException } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { Database, SqlClient } from '../../common/database';
import type { Principal } from '../../common/http';
import { calculateTax, TaxBases } from './tax-engine';
import { TaxParams, validateParams } from './tax-params';
import { date, hash, lockHousehold, money, uuid } from '../ledger/helpers';
import { invalid } from '../../common/http';
import type { TaxDemoReturnData } from './tax-demo-return';
import type { V2TaxParameter } from './tax-parameter-config';
import type { TaxEngineV2Input } from './tax-engine-v2';
import { calculateDraftTaxV2 } from './tax-engine-v2';
import { reminderDate } from './reminder-schedule';
import { CURRENT_BA_DRAFT_VERSION } from './tax-ba-source';
import { filingPeriodsThrough } from './tax-declaration-inputs';
import { baV2ThresholdPolicy, buildDraftFilingReminderPlan } from './tax-filing-calendar';

export function assertTaxDemoEnvironment() {
  if (process.env.NODE_ENV === 'production' || process.env.TAX_DEMO_ENABLED !== 'true') {
    throw new ServiceUnavailableException('Tax demo API is disabled');
  }
  let url: URL;
  try { url = new URL(process.env.DATABASE_URL ?? ''); }
  catch { throw new ServiceUnavailableException('Tax demo requires the PostgreSQL sandbox'); }
  if (!['localhost', '127.0.0.1', '::1'].includes(url.hostname) || url.pathname !== '/taxbook_sales_test') {
    throw new ServiceUnavailableException('Tax demo requires the PostgreSQL sandbox');
  }
}

export function taxDemoReadVersion() {
  const version = process.env.TAX_DEMO_READ_VERSION?.trim();
  if (process.env.NODE_ENV === 'production' || process.env.TAX_DEMO_ENABLED !== 'true') return undefined;
  // Explicit override retains the existing sandbox validation. Do not turn on
  // read mode merely because an unrelated local demo uses the feature flag.
  if (!version && !/\/taxbook_sales_test(?:[?#]|$)/.test(process.env.DATABASE_URL ?? '')) return undefined;
  assertTaxDemoEnvironment();
  return version || CURRENT_BA_DRAFT_VERSION;
}

@Injectable()
export class TaxDemoService {
  constructor(private readonly database: Database) {}

  private async recordAlertEvent(client: SqlClient, householdId: string, alertId: string, action: string,
    status: 'OPEN' | 'CLOSED', revenueVnd: string) {
    await client.query(`INSERT INTO tax_demo_threshold_alert_event(id,household_id,alert_id,action,status,revenue_vnd)
      VALUES ($1,$2,$3,$4,$5,$6)`, [randomUUID(), householdId, alertId, action, status, revenueVnd]);
  }

  async createDraft(principal: Principal, raw: unknown) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    const params = validateParams({ ...(raw as Record<string, unknown>), id: undefined, status: 'DRAFT_UNVERIFIED', approved_by: undefined });
    const id = randomUUID();
    await this.database.query(`INSERT INTO tax_param_set(id,version,effective_from,effective_to,status,approved_by,payload)
      VALUES ($1,$2,$3,$4,'DRAFT_UNVERIFIED',NULL,$5::jsonb)`,
    [id, params.version, params.effective_from, params.effective_to ?? null, JSON.stringify({ ...params, id, approved_by: undefined })]);
    return { ...params, id, status: 'DRAFT_UNVERIFIED' as const, approved_by: null, official: false as const };
  }

  async listDrafts(principal: Principal) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    const result = await this.database.query(`SELECT id,version,effective_from::text,effective_to::text,status,approved_by,payload
      FROM tax_param_set WHERE status='DRAFT_UNVERIFIED' ORDER BY effective_from DESC,version`);
    return { items: result.rows.map(row => ({ ...row, official: false })) };
  }

  calculate(params: TaxParams, bases: TaxBases[]) {
    assertTaxDemoEnvironment();
    if (params.status !== 'DRAFT_UNVERIFIED') throw new ForbiddenException('Only unverified parameters can be used in demo mode');
    return { ...calculateTax(params, bases, { mode: 'DEMO', rounding: 'FLOOR' }), official: false as const,
      assumptions: ['Synthetic fixture parameters; not approved by BA', 'Floored per tax and sector under ADR-017', 'Not a tax filing result'] };
  }

  confirmPreview(calculation: ReturnType<TaxDemoService['calculate']>) {
    assertTaxDemoEnvironment();
    return { status: 'DRAFT_PREVIEW' as const, confirmed: false as const, official: false as const,
      calculation, persisted: false as const };
  }

  thresholdPreview(revenueVnd: number, thresholdVnd: number) {
    assertTaxDemoEnvironment();
    money(revenueVnd, 'revenue_vnd'); money(thresholdVnd, 'threshold_vnd');
    if (thresholdVnd === 0) throw new Error('A positive demo threshold is required');
    const revenue = BigInt(revenueVnd); const threshold = BigInt(thresholdVnd);
    return { revenue_vnd: revenueVnd, threshold_vnd: thresholdVnd,
      at_80_percent: revenue * 100n >= threshold * 80n,
      at_100_percent: revenue >= thresholdVnd,
      official: false as const, persisted: false as const,
      note: 'Demo comparison only; threshold and alert policy are not approved.' };
  }

  reminderPreview(today: string, dueOn: string) {
    assertTaxDemoEnvironment();
    date(today, 'today'); date(dueOn, 'due_on');
    const daysUntilDue = (Date.parse(`${dueOn}T00:00:00Z`) - Date.parse(`${today}T00:00:00Z`)) / 86_400_000;
    return { today, due_on: dueOn, days_until_due: daysUntilDue,
      state: daysUntilDue < 0 ? 'OVERDUE' : daysUntilDue === 0 ? 'DUE_TODAY' : 'UPCOMING',
      official: false as const, persisted: false as const,
      note: 'Preview only; no filing deadline, reminder schedule, or delivery channel is defined.' };
  }

  async confirmPeriod(principal: Principal, input: {
    period_id: string; snapshot_id: string; parameter_id: string; bases: TaxBases[];
  }, idempotencyKey: string) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    uuid(input.period_id, 'period_id');
    uuid(input.snapshot_id, 'snapshot_id');
    uuid(input.parameter_id, 'parameter_id');
    uuid(idempotencyKey, 'Idempotency-Key');
    const requestFingerprint = hash({ household_id: principal.household_id, ...input });

    return this.database.transaction(async client => {
      await lockHousehold(client, principal.household_id);
      const prior = await client.query<{ request_fingerprint: string; response: unknown }>(
        'SELECT request_fingerprint,response FROM tax_demo_confirmation '
        + 'WHERE household_id=$1 AND idempotency_key=$2 FOR UPDATE',
        [principal.household_id, idempotencyKey],
      );
      if (prior.rows.length) {
        if (prior.rows[0].request_fingerprint !== requestFingerprint) {
          throw new ConflictException('Idempotency key reused with different input');
        }
        return prior.rows[0].response;
      }
      const confirmedPeriod = await client.query<{
        request_fingerprint: string; response: unknown;
      }>(
        'SELECT request_fingerprint,response FROM tax_demo_confirmation '
        + 'WHERE household_id=$1 AND period_id=$2 FOR UPDATE',
        [principal.household_id, input.period_id],
      );
      if (confirmedPeriod.rows.length) {
        if (confirmedPeriod.rows[0].request_fingerprint === requestFingerprint) {
          return confirmedPeriod.rows[0].response;
        }
        throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Demo period was already confirmed with different inputs' });
      }

      const periodResult = await client.query<{ id: string; status: string; label: string }>(
        'SELECT id,status,label FROM tax_period WHERE household_id=$1 AND id=$2 FOR UPDATE',
        [principal.household_id, input.period_id],
      );
      if (!periodResult.rows.length) throw new NotFoundException('Tax period not found');
      if (periodResult.rows[0].status !== 'DRAFT') {
        throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Period is already confirmed' });
      }

      const snapshotResult = await client.query<{
        id: string; param_set_id: string | null; param_version: string | null;
        param_fingerprint: string | null; source_revision: string;
      }>(
        `SELECT id,param_set_id,param_version,param_fingerprint,source_revision::text
         FROM tax_draft_snapshot WHERE household_id=$1 AND period_id=$2 AND id=$3 FOR UPDATE`,
        [principal.household_id, input.period_id, input.snapshot_id],
      );
      if (!snapshotResult.rows.length) throw new NotFoundException('Draft snapshot not found');
      const snapshot = snapshotResult.rows[0];
      const currentRevision = await client.query<{ revision: string }>(
        'SELECT ledger_revision::text AS revision FROM ledger_household_lock WHERE household_id=$1 FOR UPDATE',
        [principal.household_id],
      );
      if (!currentRevision.rows.length || currentRevision.rows[0].revision !== snapshot.source_revision) {
        throw new ConflictException({ code: 'SNAPSHOT_STALE', message: 'Refresh the draft snapshot before demo confirmation' });
      }

      const parameterResult = await client.query<{
        id: string; version: string; status: string; payload: unknown;
      }>(
        'SELECT id,version,status,payload FROM tax_param_set WHERE id=$1 FOR SHARE',
        [input.parameter_id],
      );
      if (!parameterResult.rows.length) throw new NotFoundException('Tax parameter set not found');
      const parameter = parameterResult.rows[0];
      if (parameter.status !== 'DRAFT_UNVERIFIED') {
        throw new ForbiddenException('Demo confirmation accepts only unverified parameters');
      }
      if (snapshot.param_set_id !== parameter.id) {
        throw new ConflictException({ code: 'PARAMETER_MISMATCH', message: 'Snapshot uses another parameter set' });
      }
      if (snapshot.param_version !== parameter.version) {
        throw new ConflictException({ code: 'PARAMETER_VERSION_CHANGED', message: 'Parameter version changed after snapshot creation' });
      }
      const payload = typeof parameter.payload === 'string'
        ? JSON.parse(parameter.payload) as Record<string, unknown>
        : parameter.payload as Record<string, unknown>;
      if (!snapshot.param_fingerprint || hash(payload) !== snapshot.param_fingerprint) {
        throw new ConflictException({ code: 'PARAMETER_CHANGED', message: 'Parameter contents changed after snapshot creation' });
      }
      const params = validateParams({ ...payload, id: parameter.id, version: parameter.version, status: 'DRAFT_UNVERIFIED' });
      const calculation = this.calculate(params, input.bases);
      const response = {
        id: randomUUID(), household_id: principal.household_id, period_id: input.period_id,
        snapshot_id: input.snapshot_id, parameter_id: parameter.id, parameter_version: parameter.version,
        source_revision: snapshot.source_revision, status: 'DEMO_CONFIRMED' as const,
        confirmed: true as const, official: false as const, calculation,
      };
      await client.query(
        `INSERT INTO tax_demo_confirmation
          (id,household_id,period_id,snapshot_id,parameter_id,parameter_version,source_revision,
           idempotency_key,request_fingerprint,response)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10::jsonb)`,
        [response.id, principal.household_id, input.period_id, input.snapshot_id, parameter.id,
          parameter.version, snapshot.source_revision, idempotencyKey, requestFingerprint, JSON.stringify(response)],
      );
      await client.query(`INSERT INTO tax_period_audit(id,household_id,period_id,actor_role,action,details)
        VALUES ($1,$2,$3,$4,'DEMO_TAX_CONFIRMED',$5::jsonb)`, [randomUUID(), principal.household_id, input.period_id,
        principal.role, JSON.stringify({ snapshot_id: input.snapshot_id, parameter_id: parameter.id,
          parameter_version: parameter.version, source_revision: snapshot.source_revision })]);
      await client.query(`UPDATE tax_demo_reminder SET status='COMPLETED'
        WHERE household_id=$1 AND period_label=$2 AND status='OPEN'`, [principal.household_id, periodResult.rows[0].label]);
      return response;
    });
  }

  async confirmDraftV2(principal: Principal, input: { period_id: string; snapshot_id: string; parameter_id: string;
    calculation_input: TaxEngineV2Input }, parameter: V2TaxParameter, idempotencyKey: string) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    uuid(input.period_id, 'period_id'); uuid(input.snapshot_id, 'snapshot_id'); uuid(input.parameter_id, 'parameter_id'); uuid(idempotencyKey, 'Idempotency-Key');
    const fingerprint = hash({ household_id: principal.household_id, ...input });
    return this.database.transaction(async client => {
      await lockHousehold(client, principal.household_id);
      const prior = await client.query<{ request_fingerprint: string; response: unknown }>(
        'SELECT request_fingerprint,response FROM tax_demo_confirmation WHERE household_id=$1 AND idempotency_key=$2 FOR UPDATE',
        [principal.household_id, idempotencyKey]);
      if (prior.rows.length) {
        if (prior.rows[0].request_fingerprint !== fingerprint) throw new ConflictException('Idempotency key reused with different input');
        return prior.rows[0].response;
      }
      const old = await client.query<{ request_fingerprint: string; response: unknown }>(
        'SELECT request_fingerprint,response FROM tax_demo_confirmation WHERE household_id=$1 AND period_id=$2 FOR UPDATE',
        [principal.household_id, input.period_id]);
      if (old.rows.length) {
        if (old.rows[0].request_fingerprint === fingerprint) return old.rows[0].response;
        throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Demo period was already confirmed with another draft' });
      }
      const period = await client.query<{ status: string; param_set_id: string | null; end_date: string; label: string }>(
        'SELECT status,param_set_id,end_date::text,label FROM tax_period WHERE household_id=$1 AND id=$2 FOR UPDATE',
        [principal.household_id, input.period_id]);
      if (!period.rows.length) throw new NotFoundException('Tax period not found');
      if (period.rows[0].status !== 'DRAFT') throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Period is already confirmed' });
      if (period.rows[0].param_set_id !== input.parameter_id) throw new ConflictException('Parameter is not pinned to this period');
      if (input.calculation_input.as_of !== period.rows[0].end_date) throw new ConflictException('Draft calculation as_of must equal period end_date');
      const param = await client.query<{ version: string; status: string; payload: unknown }>(
        'SELECT version,status,payload FROM tax_param_set WHERE id=$1 FOR SHARE', [input.parameter_id]);
      if (!param.rows.length) throw new NotFoundException('Tax parameter set not found');
      const storedPayload = typeof param.rows[0].payload === 'string' ? JSON.parse(param.rows[0].payload) : param.rows[0].payload;
      if (param.rows[0].status !== 'DRAFT_UNVERIFIED' || param.rows[0].version !== parameter.version || hash(storedPayload) !== hash(parameter.raw)) {
        throw new ConflictException({ code: 'PARAMETER_CHANGED', message: 'Draft parameter changed after preview' });
      }
      const snapshot = await client.query<{ param_set_id: string | null; param_version: string | null;
        param_fingerprint: string | null; source_revision: string; revenue_vnd: number }>(`SELECT param_set_id,param_version,param_fingerprint,source_revision::text,revenue_vnd
        FROM tax_draft_snapshot WHERE household_id=$1 AND period_id=$2 AND id=$3 FOR UPDATE`,
      [principal.household_id, input.period_id, input.snapshot_id]);
      if (!snapshot.rows.length) throw new NotFoundException('Draft snapshot not found');
      const saved = snapshot.rows[0];
      if (saved.param_set_id !== input.parameter_id || saved.param_version !== parameter.version ||
          !saved.param_fingerprint || hash(storedPayload) !== saved.param_fingerprint) {
        throw new ConflictException({ code: 'PARAMETER_MISMATCH', message: 'Snapshot parameter fingerprint does not match' });
      }
      const revision = await client.query<{ revision: string }>(
        'SELECT ledger_revision::text AS revision FROM ledger_household_lock WHERE household_id=$1 FOR UPDATE', [principal.household_id]);
      if (!revision.rows.length || revision.rows[0].revision !== saved.source_revision) {
        throw new ConflictException({ code: 'SNAPSHOT_STALE', message: 'Rebuild the Ledger snapshot before confirmation' });
      }
      const calculation = calculateDraftTaxV2(parameter, input.calculation_input);
      const periodRevenue = calculation.activity_lines.reduce((sum, line) => sum + line.period_revenue_vnd, 0);
      if (periodRevenue !== Number(saved.revenue_vnd)) throw new ConflictException({ code: 'SNAPSHOT_INPUT_MISMATCH', message: 'Current-period revenue differs from the saved Ledger snapshot' });
      const response = { id: randomUUID(), household_id: principal.household_id, period_id: input.period_id,
        snapshot_id: input.snapshot_id, parameter_id: input.parameter_id, parameter_version: parameter.version,
        source_revision: saved.source_revision, status: 'DEMO_CONFIRMED', confirmed: true, official: false, calculation,
        draft_input: {
          pit_method: input.calculation_input.pit_method,
          period_revenue_events: input.calculation_input.period_revenue_events,
          period_expenses: input.calculation_input.period_expenses,
          previously_declared_vat_vnd: input.calculation_input.previously_declared_vat_vnd,
          previously_declared_pit_vnd: input.calculation_input.previously_declared_pit_vnd,
        } };
      await client.query(`INSERT INTO tax_demo_confirmation
        (id,household_id,period_id,snapshot_id,parameter_id,parameter_version,source_revision,idempotency_key,request_fingerprint,response)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10::jsonb)`, [response.id, principal.household_id, input.period_id,
        input.snapshot_id, input.parameter_id, parameter.version, saved.source_revision, idempotencyKey, fingerprint, JSON.stringify(response)]);
      await client.query(`INSERT INTO tax_period_audit(id,household_id,period_id,actor_role,action,details)
        VALUES ($1,$2,$3,'ADMIN','DEMO_TAX_CONFIRMED',$4::jsonb)`, [randomUUID(), principal.household_id, input.period_id,
        JSON.stringify({ snapshot_id: input.snapshot_id, parameter_id: input.parameter_id, source_revision: saved.source_revision })]);
      await client.query(`UPDATE tax_demo_reminder SET status='COMPLETED'
        WHERE household_id=$1 AND period_label=$2 AND status='OPEN'`, [principal.household_id, period.rows[0].label]);
      return response;
    });
  }

  async readReturnDraft(principal: Principal, periodId: string): Promise<TaxDemoReturnData> {
    assertTaxDemoEnvironment();
    if (!['OWNER','ACCOUNTANT','ADMIN'].includes(principal.role)) throw new ForbiddenException();
    uuid(periodId, 'period_id');
    const result = await this.database.query<{
      household_id: string; period_id: string; start_date: string; end_date: string;
      revenue_vnd: string; expense_vnd: string; entry_count: string; parameter_version: string;
      source_revision: string; created_at: string; response: unknown; snapshot_id: string; parameter_id: string;
    }>(`SELECT c.household_id,c.period_id,c.snapshot_id,c.parameter_id,s.start_date::text,s.end_date::text,
        s.revenue_vnd::text,s.expense_vnd::text,s.entry_count::text,c.parameter_version,
        c.source_revision::text,c.created_at::text,c.response
       FROM tax_demo_confirmation c JOIN tax_draft_snapshot s
         ON s.household_id=c.household_id AND s.id=c.snapshot_id AND s.period_id=c.period_id
       WHERE c.household_id=$1 AND c.period_id=$2`, [principal.household_id, periodId]);
    if (!result.rows.length) throw new NotFoundException('Confirmed demo draft not found');
    const row = result.rows[0];
    const response = typeof row.response === 'string' ? JSON.parse(row.response) : row.response;
    const savedResponse = response as { calculation: Record<string, unknown>; draft_input?: TaxDemoReturnData['draft_input']; source?: TaxDemoReturnData['source'] };
    const rawCalculation = savedResponse.calculation;
    const calculation = 'parameter_version' in rawCalculation || 'vat_due_vnd' in rawCalculation || 'pit_due_vnd' in rawCalculation ? {
      ...rawCalculation,
      vat_vnd: typeof rawCalculation.vat_due_vnd === 'number' ? rawCalculation.vat_due_vnd : null,
      pit_vnd: typeof rawCalculation.pit_due_vnd === 'number' ? rawCalculation.pit_due_vnd : null,
    } : rawCalculation;
    return {
      household_id: row.household_id, period_id: row.period_id, start_date: row.start_date, end_date: row.end_date,
      revenue_vnd: Number(row.revenue_vnd), expense_vnd: Number(row.expense_vnd), entry_count: Number(row.entry_count),
      snapshot_id: row.snapshot_id, parameter_id: row.parameter_id, draft_input: savedResponse.draft_input,
      parameter_version: row.parameter_version, source_revision: row.source_revision, confirmed_at: row.created_at, source: savedResponse.source,
      calculation: calculation as TaxDemoReturnData['calculation'],
    };
  }

  async createThresholdAlerts(principal: Principal, input: { parameter_id: string; tax_year: number; threshold_vnd: number;
    threshold_ratios_percent: number[]; bracket_boundaries_vnd?: number[]; household_established_on?: string; new_household_grace_days?: number }) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    uuid(input.parameter_id, 'parameter_id');
    if (!Number.isInteger(input.tax_year) || input.tax_year < 2000 || input.tax_year > 2100) invalid('tax_year', 'Must be between 2000 and 2100');
    money(input.threshold_vnd, 'threshold_vnd');
    if (input.threshold_vnd === 0) invalid('threshold_vnd', 'Must be positive');
    const ratios = Array.isArray(input.threshold_ratios_percent) ? [...new Set(input.threshold_ratios_percent)].sort((left, right) => left - right) : [];
    if (!ratios.length || ratios.some(ratio => !Number.isInteger(ratio) || ratio < 1 || ratio > 10000)) invalid('threshold_ratios_percent', 'Must contain configured integer percentages from 1 to 10000');
    const boundaries = Array.isArray(input.bracket_boundaries_vnd) ? [...new Set(input.bracket_boundaries_vnd)].sort((left, right) => left - right) : [];
    if (boundaries.some(boundary => !Number.isSafeInteger(boundary) || boundary < 1)) invalid('bracket_boundaries_vnd', 'Must contain positive safe integer VND values');
    if ((input.household_established_on === undefined) !== (input.new_household_grace_days === undefined)) {
      invalid('new_household_grace_days', 'Both household_established_on and new_household_grace_days are required together');
    }
    if (input.household_established_on) date(input.household_established_on, 'household_established_on');
    return this.database.transaction(async client => {
      await lockHousehold(client, principal.household_id);
      const parameter = await client.query<{ status: string; version: string }>(
        'SELECT status,version FROM tax_param_set WHERE id=$1 FOR SHARE', [input.parameter_id]);
      if (!parameter.rows.length) throw new NotFoundException('Tax parameter set not found');
      if (parameter.rows[0].status !== 'DRAFT_UNVERIFIED') throw new ForbiddenException('Demo alerts require an unverified parameter');
      const total = await client.query<{ revenue: string }>(
        `SELECT COALESCE(sum(amount_vnd),0)::text AS revenue FROM ledger_entry
         WHERE household_id=$1 AND type='REVENUE' AND entry_date >= make_date($2,1,1)
           AND entry_date < make_date($2+1,1,1)`, [principal.household_id, input.tax_year]);
      const rawRevenue = BigInt(total.rows[0].revenue);
      const revenue = rawRevenue > 0n ? rawRevenue : 0n;
      const threshold = BigInt(input.threshold_vnd);
      if (revenue > BigInt(Number.MAX_SAFE_INTEGER)) invalid('revenue_vnd', 'Annual total exceeds the safe integer VND range');
      const levels = ratios.filter(ratio => revenue * 100n >= threshold * BigInt(ratio))
        .map(ratio => ratio === 100 ? 'AT_100_PERCENT' : `AT_${ratio}_PERCENT`);
      if (revenue > threshold) levels.push('ABOVE_100_PERCENT');
      const closed = await client.query<{ id: string; revenue_vnd: string }>(`UPDATE tax_demo_threshold_alert SET status='CLOSED',revenue_vnd=$6
        WHERE household_id=$1 AND parameter_id=$2 AND tax_year=$3
          AND (alert_level LIKE 'AT_%_PERCENT' OR alert_level='ABOVE_100_PERCENT')
          AND status='OPEN' AND (threshold_vnd<>$4 OR NOT (alert_level=ANY($5::text[]))) RETURNING id,revenue_vnd::text`,
      [principal.household_id, input.parameter_id, input.tax_year, input.threshold_vnd, levels, revenue.toString()]);
      for (const row of closed.rows) await this.recordAlertEvent(client, principal.household_id, row.id, 'CLOSED', 'CLOSED', row.revenue_vnd);
      const created: string[] = [];
      for (const level of levels) {
        const previousAlert = await client.query<{ id: string; status: string }>(`SELECT id,status FROM tax_demo_threshold_alert
          WHERE household_id=$1 AND parameter_id=$2 AND tax_year=$3 AND threshold_vnd=$4 AND alert_level=$5 FOR UPDATE`,
        [principal.household_id, input.parameter_id, input.tax_year, input.threshold_vnd, level]);
        if (previousAlert.rows.length) {
          if (previousAlert.rows[0].status === 'CLOSED') {
            await client.query(`UPDATE tax_demo_threshold_alert SET status='OPEN',revenue_vnd=$2 WHERE id=$1`,
              [previousAlert.rows[0].id, revenue.toString()]);
            await this.recordAlertEvent(client, principal.household_id, previousAlert.rows[0].id, 'REOPENED', 'OPEN', revenue.toString());
            created.push(previousAlert.rows[0].id);
          }
        } else {
          const row = await client.query<{ id: string }>(`INSERT INTO tax_demo_threshold_alert
            (id,household_id,parameter_id,tax_year,alert_level,revenue_vnd,threshold_vnd)
            VALUES ($1,$2,$3,$4,$5,$6,$7) ON CONFLICT DO NOTHING RETURNING id`,
          [randomUUID(), principal.household_id, input.parameter_id, input.tax_year, level, revenue.toString(), input.threshold_vnd]);
          if (row.rows.length) {
            await this.recordAlertEvent(client, principal.household_id, row.rows[0].id, 'CREATED', 'OPEN', revenue.toString());
            created.push(row.rows[0].id);
          }
        }
      }
      if (boundaries.length) {
        await client.query(`INSERT INTO tax_demo_revenue_observation(household_id,parameter_id,tax_year,revenue_vnd,bracket_index)
          VALUES ($1,$2,$3,0,-1) ON CONFLICT (household_id,parameter_id,tax_year) DO NOTHING`,
        [principal.household_id, input.parameter_id, input.tax_year]);
        const previous = await client.query<{ revenue_vnd: string; bracket_index: number }>(`SELECT revenue_vnd::text,bracket_index
          FROM tax_demo_revenue_observation WHERE household_id=$1 AND parameter_id=$2 AND tax_year=$3 FOR UPDATE`,
        [principal.household_id, input.parameter_id, input.tax_year]);
        const currentIndex = boundaries.filter(boundary => revenue >= BigInt(boundary)).length;
        const previousIndex = previous.rows[0].bracket_index;
        if (previousIndex >= 0 && previousIndex !== currentIndex) {
          const changedBoundary = boundaries[Math.min(previousIndex, currentIndex)];
          const alert = await client.query<{ id: string }>(`INSERT INTO tax_demo_threshold_alert
            (id,household_id,parameter_id,tax_year,alert_level,revenue_vnd,threshold_vnd)
            VALUES ($1,$2,$3,$4,'BRACKET_CHANGED',$5,$6) ON CONFLICT DO NOTHING RETURNING id`,
          [randomUUID(), principal.household_id, input.parameter_id, input.tax_year, revenue.toString(), changedBoundary]);
          if (alert.rows.length) {
            await this.recordAlertEvent(client, principal.household_id, alert.rows[0].id, 'CREATED', 'OPEN', revenue.toString());
            created.push(alert.rows[0].id);
          }
        }
        await client.query(`UPDATE tax_demo_revenue_observation SET revenue_vnd=$4,bracket_index=$5,observed_at=now()
          WHERE household_id=$1 AND parameter_id=$2 AND tax_year=$3`,
        [principal.household_id, input.parameter_id, input.tax_year, revenue.toString(), currentIndex]);
      }
      if (input.household_established_on !== undefined && input.new_household_grace_days !== undefined) {
        const establishedAt = Date.parse(`${input.household_established_on}T00:00:00.000Z`);
        const ageDays = Math.floor((Date.now() - establishedAt) / 86_400_000);
        if (ageDays >= 0 && ageDays <= input.new_household_grace_days) {
          const row = await client.query<{ id: string }>(`INSERT INTO tax_demo_threshold_alert
            (id,household_id,parameter_id,tax_year,alert_level,revenue_vnd,threshold_vnd)
            VALUES ($1,$2,$3,$4,'NEW_HOUSEHOLD',$5,$6) ON CONFLICT DO NOTHING RETURNING id`,
          [randomUUID(), principal.household_id, input.parameter_id, input.tax_year, revenue.toString(), input.threshold_vnd]);
          if (row.rows.length) {
            await this.recordAlertEvent(client, principal.household_id, row.rows[0].id, 'CREATED', 'OPEN', revenue.toString());
            created.push(row.rows[0].id);
          }
        } else {
          const noLongerNew = await client.query<{ id: string; revenue_vnd: string }>(`UPDATE tax_demo_threshold_alert SET status='CLOSED',revenue_vnd=$4
            WHERE household_id=$1 AND parameter_id=$2 AND tax_year=$3 AND alert_level='NEW_HOUSEHOLD' AND status='OPEN'
            RETURNING id,revenue_vnd::text`,
          [principal.household_id, input.parameter_id, input.tax_year, revenue.toString()]);
          for (const row of noLongerNew.rows) await this.recordAlertEvent(client, principal.household_id, row.id, 'CLOSED', 'CLOSED', row.revenue_vnd);
        }
      }
      const saved = await client.query<{ id: string; alert_level: string; revenue_vnd: string; threshold_vnd: string; status: string;
        tax_year: number; created_at: string; official: boolean; delivered: boolean }>(`SELECT id,alert_level,revenue_vnd::text,threshold_vnd::text,
        status,tax_year,created_at::text,official,delivered FROM tax_demo_threshold_alert
        WHERE household_id=$1 AND parameter_id=$2 AND tax_year=$3 ORDER BY created_at,alert_level`,
      [principal.household_id, input.parameter_id, input.tax_year]);
      return { tax_year: input.tax_year, parameter_version: parameter.rows[0].version,
        revenue_vnd: revenue.toString(), threshold_vnd: input.threshold_vnd, official: false,
        delivered: false, items: saved.rows.map(row => ({ ...row, created_now: created.includes(row.id) })) };
    });
  }

  async listThresholdAlerts(principal: Principal) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    const result = await this.database.query(`SELECT id,parameter_id,tax_year,alert_level,revenue_vnd::text,threshold_vnd::text,
      status,created_at::text,official,delivered FROM tax_demo_threshold_alert
      WHERE household_id=$1 ORDER BY tax_year DESC,created_at DESC,id`, [principal.household_id]);
    return { items: result.rows };
  }

  async createBaV2ThresholdAlerts(principal: Principal, input: { parameter_id: string; tax_year: number }) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    uuid(input.parameter_id, 'parameter_id');
    const { rows: [parameter] } = await this.database.query<{ version: string }>(
      'SELECT version FROM tax_param_set WHERE id=$1', [input.parameter_id]);
    if (!parameter) throw new NotFoundException('Tax parameter set not found');
    const policy = baV2ThresholdPolicy(parameter.version);
    const result = await this.createThresholdAlerts(principal, { ...input, ...policy });
    return { ...result, policy_version: policy.policy_version };
  }

  async listThresholdAlertHistory(principal: Principal) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    const result = await this.database.query(`SELECT id,alert_id,action,status,revenue_vnd::text,created_at::text
      FROM tax_demo_threshold_alert_event WHERE household_id=$1 ORDER BY created_at,id`, [principal.household_id]);
    return { items: result.rows, official: false as const, delivered: false as const };
  }

  async createReminder(principal: Principal, input: {
    parameter_id: string; filing_period: 'MONTH' | 'QUARTER' | 'YEAR'; period_label: string;
    due_on: string; days_before?: number; days_before_list?: number[]; timezone: string; holidays?: string[];
    holiday_adjustment?: 'NONE' | 'NEXT_CONFIGURED_BUSINESS_DAY' | 'PREVIOUS_CONFIGURED_BUSINESS_DAY';
  }, transaction?: SqlClient) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    uuid(input.parameter_id, 'parameter_id'); date(input.due_on, 'due_on');
    if (!input.period_label.trim() || input.period_label.length > 32) invalid('period_label', 'Must contain 1 to 32 characters');
    if (input.days_before !== undefined && (!Number.isInteger(input.days_before) || input.days_before < 0 || input.days_before > 90)) {
      invalid('days_before', 'Must be between 0 and 90');
    }
    try { new Intl.DateTimeFormat('en-US', { timeZone: input.timezone }); }
    catch { invalid('timezone', 'Must be a valid IANA timezone'); }
    const requestedLeads = input.days_before_list ?? (input.days_before === undefined ? [] : [input.days_before]);
    if (!Array.isArray(requestedLeads)) invalid('days_before_list', 'Must be an array of configured reminder offsets');
    const leads = [...new Set(requestedLeads)].sort((left, right) => right - left);
    if (!leads.length || leads.some(value => !Number.isInteger(value) || value < 0 || value > 90)) invalid('days_before_list', 'Must contain configured integer values from 0 to 90');
    const work = async (client: SqlClient) => {
      await lockHousehold(client, principal.household_id);
      const parameter = await client.query<{ status: string; version: string }>(
        'SELECT status,version FROM tax_param_set WHERE id=$1 FOR SHARE', [input.parameter_id]);
      if (!parameter.rows.length) throw new NotFoundException('Tax parameter set not found');
      if (parameter.rows[0].status !== 'DRAFT_UNVERIFIED') throw new ForbiddenException('Demo reminders require an unverified parameter');
      const schedules = [];
      for (const daysBefore of leads) {
        const reminderDay = reminderDate(input.due_on, daysBefore, input.holidays ?? [], input.holiday_adjustment ?? 'NONE');
        const previous = await client.query<{ id: string; due_on: string; remind_on: string; days_before: number; timezone: string; status: string }>(
          `SELECT id,due_on::text,remind_on::text,days_before,timezone,status FROM tax_demo_reminder
           WHERE household_id=$1 AND parameter_id=$2 AND filing_period=$3 AND period_label=$4 AND days_before=$5 FOR UPDATE`,
          [principal.household_id, input.parameter_id, input.filing_period, input.period_label, daysBefore]);
        if (previous.rows.length) {
          const row = previous.rows[0];
          if (row.due_on !== input.due_on || row.remind_on !== reminderDay || row.timezone !== input.timezone) {
            throw new ConflictException({ code: 'REMINDER_SCHEDULE_EXISTS', message: 'A different demo reminder already exists for this period and lead time' });
          }
          schedules.push({ ...row, created_now: false });
          continue;
        }
        const inserted = await client.query<{ id: string }>(`INSERT INTO tax_demo_reminder
          (id,household_id,parameter_id,filing_period,period_label,due_on,remind_on,days_before,timezone)
          VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id`,
        [randomUUID(), principal.household_id, input.parameter_id, input.filing_period, input.period_label,
          input.due_on, reminderDay, daysBefore, input.timezone]);
        schedules.push({ id: inserted.rows[0].id, due_on: input.due_on, remind_on: reminderDay, days_before: daysBefore,
          timezone: input.timezone, status: 'OPEN', created_now: true });
      }
      const common = { household_id: principal.household_id, filing_period: input.filing_period, period_label: input.period_label,
        parameter_version: parameter.rows[0].version, official: false as const, delivered: false as const };
      if (input.days_before_list === undefined) return { ...schedules[0], ...common };
      return { ...common, items: schedules };
    };
    return transaction ? work(transaction) : this.database.transaction(work);
  }

  async createBaV2ReminderSchedule(principal: Principal, input: { parameter_id: string; period_end: string;
    pit_method?: 'RATIO' | 'INCOME'; timezone: string; holidays?: string[] }) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    uuid(input.parameter_id, 'parameter_id');
    const year = Number(input.period_end.slice(0, 4));
    if (!Number.isInteger(year) || year < 2000 || year > 2100) invalid('period_end', 'Year must be between 2000 and 2100');
    return this.database.transaction(async client => {
      await lockHousehold(client, principal.household_id);
      date(input.period_end, 'period_end');
      const { rows: [parameter] } = await client.query<{ status: string; version: string }>(
        'SELECT status,version FROM tax_param_set WHERE id=$1 FOR SHARE', [input.parameter_id]);
      if (!parameter) throw new NotFoundException('Tax parameter set not found');
      if (parameter.status !== 'DRAFT_UNVERIFIED') throw new ForbiddenException('Demo reminders require an unverified parameter');
      const policy = baV2ThresholdPolicy(parameter.version);
      const { rows: daily } = await client.query<{ day: string; revenue: string }>(`
        SELECT entry_date::text AS day, sum(amount_vnd)::text AS revenue FROM ledger_entry
          WHERE household_id=$1 AND type='REVENUE' AND entry_date BETWEEN make_date($2,1,1) AND $3
          GROUP BY entry_date
        UNION ALL
        SELECT end_date::text, (SELECT sum(value::bigint)::text FROM jsonb_each_text(revenue_by_sector))
          FROM tax_prior_declaration WHERE household_id=$1 AND start_date >= make_date($2,1,1) AND end_date <= $3`,
      [principal.household_id, year, input.period_end]);
      const revenueThrough = (date: string) => daily.reduce((sum, day) => day.day <= date ? sum + BigInt(day.revenue) : sum, 0n);
      const annualRevenueVnd = Number(revenueThrough(input.period_end));
      if (!Number.isSafeInteger(annualRevenueVnd)) invalid('annual_revenue_vnd', 'Annual total exceeds the safe integer VND range');
      const { rows: [priorYear] } = await client.query<{ bracket: string }>(`
        SELECT c.response->'calculation'->>'bracket_code' AS bracket
          FROM tax_demo_confirmation c JOIN tax_period p ON p.id=c.period_id AND p.household_id=c.household_id
          WHERE p.household_id=$1 AND p.end_date=make_date($2,12,31) LIMIT 1`, [principal.household_id, year - 1]);
      const quarterlyLimit = BigInt(policy.bracket_boundaries_vnd[2] - 1);
      const filing = policy.policy_version === CURRENT_BA_DRAFT_VERSION
        ? filingPeriodsThrough(year, input.period_end, quarterlyLimit, revenueThrough, priorYear?.bracket === 'B3').at(-1) : undefined;
      const { rows: [previous] } = await client.query<{ method: string }>(`
        SELECT c.response->'calculation'->>'pit_method' AS method
          FROM tax_demo_confirmation c JOIN tax_period p ON p.id=c.period_id AND p.household_id=c.household_id
          WHERE p.household_id=$1 AND p.start_date >= make_date($2,1,1) AND p.end_date < $3
            AND c.response->'calculation'->>'pit_method' IN ('RATIO','INCOME') ORDER BY p.end_date DESC LIMIT 1`,
      [principal.household_id, year, filing?.start_date ?? input.period_end]);
      let plan: ReturnType<typeof buildDraftFilingReminderPlan>;
      try {
        plan = buildDraftFilingReminderPlan({ annualRevenueVnd: Math.max(0, annualRevenueVnd), periodEnd: input.period_end,
          pitMethod: input.pit_method, holidays: input.holidays, parameterVersion: parameter.version,
          filingCadence: filing?.cadence, retainedRatio: Boolean(filing && previous?.method === 'RATIO') });
      } catch (error) {
        if (!(error instanceof RangeError)) throw error;
        invalid('period_end', error.message);
      }
      const schedules = [];
      for (const filing of plan.filing) {
        const result = await this.createReminder(principal, { parameter_id: input.parameter_id,
          filing_period: filing.filing_period, period_label: filing.period_label, due_on: filing.due_on,
          days_before_list: filing.days_before, timezone: input.timezone, holidays: input.holidays, holiday_adjustment: 'NONE' }, client);
        schedules.push({ ...filing, reminder_records: 'items' in result ? result.items : [result] });
      }
      return { ...plan, annual_revenue_vnd: String(annualRevenueVnd), schedules };
    });
  }

  async listReminders(principal: Principal) {
    assertTaxDemoEnvironment();
    const version = principal.role === 'ADMIN' ? null : taxDemoReadVersion();
    if (principal.role !== 'ADMIN' && (principal.role !== 'OWNER' || !version)) throw new ForbiddenException();
    const result = await this.database.query(`SELECT r.id,r.parameter_id,r.filing_period,r.period_label,r.due_on::text,r.remind_on::text,
      r.days_before,r.timezone,r.status,r.created_at::text,r.official,r.delivered FROM tax_demo_reminder r
      JOIN tax_param_set p ON p.id=r.parameter_id
      WHERE r.household_id=$1 AND ($2::text IS NULL OR (p.version=$2 AND current_database()='taxbook_sales_test'))
      ORDER BY r.remind_on,r.filing_period,r.period_label`, [principal.household_id, version]);
    return { items: result.rows };
  }

  async completeReminder(principal: Principal, reminderId: string) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    uuid(reminderId, 'reminder_id');
    const result = await this.database.query<{ id: string; status: string }>(`UPDATE tax_demo_reminder SET status='COMPLETED'
      WHERE id=$1 AND household_id=$2 RETURNING id,status`, [reminderId, principal.household_id]);
    if (!result.rows.length) throw new NotFoundException('Demo reminder not found');
    return { ...result.rows[0], official: false as const, delivered: false as const };
  }
}
