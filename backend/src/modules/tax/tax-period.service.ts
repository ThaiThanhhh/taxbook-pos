import { ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { Database, type SqlClient } from '../../common/database';
import { date, hash, idempotent, lockHousehold, money, uuid } from '../ledger/helpers';
import { invalid, type Principal } from '../../common/http';
import { LedgerSummaryService, validateHousehold, validateRange } from '../ledger/ledger-summary.service';
import { randomUUID } from 'node:crypto';
import { DraftSnapshotReader, snapshotFromRow } from './draft-snapshot-reader';
import type { SnapshotPage } from './draft-snapshot-reader';
import { taxDemoReadVersion } from './tax-demo';
import { calculateDraftTaxV2, type PitMethod } from './tax-engine-v2';
import { parseTaxParameter } from './tax-parameter-config';
import { importPriorDeclaration, readDeclarationInputs, type PriorDeclarationInput } from './tax-declaration-inputs';
import type { TaxDemoReturnData } from './tax-demo-return';

const snapshotColumns = '*,start_date::text,end_date::text,source_revision::text';
const periodColumns = `p.id,p.label,p.start_date::text,p.end_date::text,p.status,
  p.revenue_vnd::text,p.vat_vnd::text,p.pit_vnd::text,p.method,p.param_set_id,
  l.ledger_revision::text AS ledger_revision,
  (SELECT SUM(amount)::text FROM (
    SELECT e.amount_vnd::numeric AS amount FROM ledger_entry e
    WHERE e.household_id=p.household_id AND e.type='REVENUE'
      AND e.entry_date BETWEEN date_trunc('year',p.end_date::timestamp)::date AND p.end_date
    UNION ALL
    SELECT a.value::numeric FROM tax_prior_declaration d
    CROSS JOIN LATERAL jsonb_each_text(d.revenue_by_sector) a
    WHERE d.household_id=p.household_id
      AND d.start_date >= date_trunc('year',p.end_date::timestamp)::date AND d.end_date < p.start_date
  ) amounts) AS ytd_revenue_vnd`;

type PeriodAmount = string | number | null;
interface PeriodRow {
  id: string;
  label: string;
  start_date: string;
  end_date: string;
  status: 'DRAFT' | 'CONFIRMED';
  method: string | null;
  param_set_id: string | null;
  ledger_revision: string | null;
  revenue_vnd?: PeriodAmount;
  vat_vnd?: PeriodAmount;
  pit_vnd?: PeriodAmount;
  ytd_revenue_vnd?: PeriodAmount;
}

function periodAmount(field: string, value: PeriodAmount | undefined) {
  return value == null ? {} : { [field]: money(Number(value), field, true) };
}

function periodFromRow(row: PeriodRow) {
  const pitMethod = canonicalPitMethod(row.method);
  return {
    id: row.id, label: row.label, start_date: row.start_date, end_date: row.end_date, status: row.status,
    ...(row.method == null ? {} : { method: row.method }),
    ...(pitMethod === undefined ? {} : { pit_method: pitMethod }),
    ...(row.param_set_id == null ? {} : { param_set_id: row.param_set_id }),
    ...periodAmount('revenue_vnd', row.revenue_vnd),
    ...periodAmount('vat_vnd', row.vat_vnd),
    ...periodAmount('pit_vnd', row.pit_vnd),
    ...periodAmount('ytd_revenue_vnd', row.ytd_revenue_vnd),
  };
}

function canonicalPitMethod(method: string | null | undefined): PitMethod | undefined {
  if (method === 'RATIO' || method === 'RATIO_REVENUE') return 'RATIO';
  if (method === 'INCOME' || /^PROFIT_(15|17|20)$/.test(method ?? '')) return 'INCOME';
}

@Injectable()
export class TaxPeriodService {
  constructor(private readonly database: Database, private readonly ledger: LedgerSummaryService,
    private readonly snapshots: DraftSnapshotReader = new DraftSnapshotReader(database)) {}

  async list(household: string, options: { cursor?: string; limit?: number } = {}) {
    validateHousehold(household);
    const limit = options.limit ?? 50;
    if (!Number.isInteger(limit) || limit < 1 || limit > 200) invalid('limit', 'Expected 1–200');
    let after: [string, string] | null = null;
    const scope = hash({ household });
    if (options.cursor) {
      try {
        const value = JSON.parse(Buffer.from(options.cursor, 'base64url').toString()) as { date: string; id: string; scope: string };
        if (value.scope !== scope) throw new Error();
        date(value.date, 'cursor'); uuid(value.id, 'cursor'); after = [value.date, value.id];
      } catch { invalid('cursor', 'Invalid cursor or different household'); }
    }
    const result = await this.database.query<PeriodRow>(`SELECT ${periodColumns}
      FROM tax_period p LEFT JOIN ledger_household_lock l ON l.household_id=p.household_id
      WHERE p.household_id=$1 AND ($2::date IS NULL OR (p.start_date,p.id)>($2::date,$3::uuid))
      ORDER BY p.start_date,p.id LIMIT $4`, [household, after?.[0] ?? null, after?.[1] ?? null, limit + 1]);
    const rows = result.rows;
    const items = await this.readAmounts(household, rows.slice(0, limit));
    const last = items.at(-1);
    return { items, next_cursor: rows.length > limit && last ? Buffer.from(JSON.stringify({
      date: last.start_date, id: last.id, scope,
    })).toString('base64url') : null };
  }

  private async readAmounts(household: string, rows: PeriodRow[]) {
    const demoVersion = taxDemoReadVersion();
    if (!demoVersion || !rows.length) return rows.map(periodFromRow);
    const demo = await this.database.query(`SELECT c.period_id,c.parameter_version,c.created_at::text,
        s.revenue_vnd::text AS period_revenue,c.response->'calculation' AS calculation,
        c.response->>'confirmed_by' AS confirmed_by
      FROM tax_demo_confirmation c JOIN tax_draft_snapshot s ON s.household_id=c.household_id AND s.id=c.snapshot_id
      WHERE c.household_id=$1 AND c.period_id=ANY($2::uuid[])
        AND current_database()='taxbook_sales_test' AND c.response->>'official'='false'`,
    [household, rows.map(row => row.id)]);
    const byPeriod = new Map(demo.rows.map(row => [row.period_id, row]));
    return rows.map(row => {
      const confirmation = byPeriod.get(row.id);
      if (!confirmation || row.status !== 'DRAFT') return periodFromRow(row);
      const calculation = confirmation.calculation;
      const v2 = 'parameter_version' in calculation;
      return {
        ...periodFromRow({ ...row, revenue_vnd: confirmation.period_revenue,
          ytd_revenue_vnd: calculation.revenue_ytd_vnd,
          vat_vnd: v2 ? calculation.vat_due_vnd : calculation.vat_vnd,
          pit_vnd: v2 ? calculation.pit_due_vnd : calculation.pit_vnd }),
        pit_method: calculation.pit_method === 'NONE' ? 'NONE' : canonicalPitMethod(calculation.pit_method ?? calculation.method),
        ...(calculation.activity_lines ? { activity_lines: calculation.activity_lines } : {}),
        confirmation_status: 'DEMO_CONFIRMED', confirmed_at: confirmation.created_at,
        confirmed_by: confirmation.confirmed_by, parameter_version: confirmation.parameter_version,
        param_status: 'DRAFT_UNVERIFIED', official: false,
      };
    });
  }

  async get(household: string, periodId: string): Promise<Record<string, unknown>> {
    validateHousehold(household); uuid(periodId, 'period_id');
    const result = await this.database.query<PeriodRow>(`SELECT ${periodColumns}
      FROM tax_period p LEFT JOIN ledger_household_lock l ON l.household_id=p.household_id
      WHERE p.household_id=$1 AND p.id=$2`, [household, periodId]);
    if (!result.rows.length) throw new NotFoundException('Tax period not found');
    return (await this.readAmounts(household, result.rows))[0];
  }

  async importPrior(user: Principal, input: PriorDeclarationInput, key: string) {
    return this.database.transaction(client => importPriorDeclaration(client, user, input, key));
  }

  async previewFromLedger(household: string, role: string, periodId: string, method: PitMethod, key: string) {
    return this.database.transaction(async client => {
      await lockHousehold(client, household);
      const period = await this.ledgerDraftPeriod(client, household, periodId);
      return idempotent(client, household, 'tax:draft-preview', key, { periodId, method,
        revision: period.revision, parameter: period.param_set_id, fingerprint: hash(period.payload) }, async () => {
        const draft = await this.evaluateLedgerDraft(client, household, period, method);
        await client.query(`INSERT INTO tax_period_audit(id,household_id,period_id,actor_role,action,details)
          VALUES ($1,$2,$3,$4,'DRAFT_TAX_CALCULATED',$5::jsonb)`, [randomUUID(), household, periodId, role,
          JSON.stringify({ official: false, parameter_id: period.param_set_id, source_revision: period.revision, pit_method: method })]);
        return { period_id: periodId, parameter_id: period.param_set_id, source_revision: period.revision,
          status: 'DRAFT_PREVIEW', official: false, stale: false, ...draft };
      });
    });
  }

  async confirmFromLedger(user: Principal, periodId: string, method: PitMethod, acceptExcluded: boolean, key: string, expectedRevision?: string) {
    const household = user.household_id;
    if (user.role !== 'OWNER' && user.role !== 'ACCOUNTANT' && user.role !== 'ADMIN') throw new ForbiddenException();
    if (!user.sub) invalid('actor', 'A named account is required to confirm a draft');
    return this.database.transaction(async client => {
      await lockHousehold(client, household);
      const fingerprint = hash({ periodId, method, acceptExcluded, expectedRevision });
      const { rows: [replay] } = await client.query(`SELECT response,request_fingerprint FROM tax_demo_confirmation
        WHERE household_id=$1 AND idempotency_key=$2`, [household, uuid(key, 'Idempotency-Key')]);
      if (replay) {
        if (replay.request_fingerprint !== fingerprint) throw new ConflictException('Idempotency key reused with different input');
        return replay.response;
      }
      const period = await this.ledgerDraftPeriod(client, household, periodId);
      if (expectedRevision !== undefined && expectedRevision !== period.revision) {
        throw new ConflictException({ code: 'SNAPSHOT_STALE', message: 'Refresh the Ledger-backed preview before confirming' });
      }
      const { rows: overlap } = await client.query(`SELECT 1 FROM tax_period p
        WHERE p.household_id=$1 AND p.id<>$2 AND p.start_date <= $4 AND p.end_date >= $3
        AND (p.status='CONFIRMED' OR EXISTS (SELECT 1 FROM tax_demo_confirmation c WHERE c.household_id=p.household_id AND c.period_id=p.id))
        LIMIT 1`, [household, periodId, period.start_date, period.end_date]);
      if (overlap.length) throw new ConflictException({ code: 'TAX_PERIOD_OVERLAP', message: 'Another confirmation overlaps this period' });
      const draft = await this.evaluateLedgerDraft(client, household, period, method);
      if (draft.calculation.annual_pit_settlement) throw new ConflictException({
        code: 'TAX_PERIOD_OVERLAP', message: 'Annual settlement is a draft export over closed filing periods',
      });
      if (draft.calculation.vat_period_vnd !== undefined && draft.calculation.bracket_code === 'B0' &&
          !draft.calculation.vat_threshold_crossed_before_period && (period.start_date.slice(5) !== '01-01' || period.end_date.slice(5) !== '12-31')) {
        throw new ConflictException({ code: 'PARAMETER_MISMATCH', message: 'Below-threshold revenue notice is an annual filing' });
      }
      const missing = draft.expense_review?.needs_information_count ?? 0;
      if (missing && !acceptExcluded) throw new ConflictException({ code: 'TAX_EXPENSE_REVIEW_REQUIRED',
        message: 'Resolve expenses needing evidence or explicitly accept their exclusion', details: draft.expense_review?.excluded_expenses });
      const snapshot = await this.saveSnapshot(client, household, periodId);
      const { rows: [time] } = await client.query('SELECT now() AS value');
      const confirmedAt = new Date(time.value).toISOString();
      const response = { ...draft, source: 'POSTED_LEDGER', id: randomUUID(), household_id: household, period_id: periodId, snapshot_id: snapshot.id,
        parameter_id: period.param_set_id, parameter_version: period.version, source_revision: period.revision,
        confirmed_at: confirmedAt, confirmed_by: user.sub, confirmed: true, status: 'DEMO_CONFIRMED', official: false };
      await client.query(`INSERT INTO tax_demo_confirmation(id,household_id,period_id,snapshot_id,parameter_id,
        parameter_version,source_revision,idempotency_key,request_fingerprint,response)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10::jsonb)`,
      [response.id, household, periodId, snapshot.id, period.param_set_id, period.version, period.revision, key, fingerprint, JSON.stringify(response)]);
      await client.query(`INSERT INTO tax_period_audit(id,household_id,period_id,actor_role,action,details)
        VALUES ($1,$2,$3,$4,'DEMO_TAX_CONFIRMED',$5::jsonb)`, [randomUUID(), household, periodId, user.role,
        JSON.stringify({ confirmed_by: user.sub, confirmed_at: confirmedAt, official: false, accepted_expense_exclusions: acceptExcluded,
          needs_information_count: missing, excluded_expenses: draft.expense_review?.excluded_expenses, source_revision: period.revision })]);
      await client.query(`UPDATE tax_demo_reminder SET status='COMPLETED'
        WHERE household_id=$1 AND period_label=$2 AND status='OPEN'`, [household, period.label]);
      return response;
    });
  }

  async exportLedgerDraft(user: Principal, periodId: string, method: PitMethod): Promise<TaxDemoReturnData> {
    const household = user.household_id;
    return this.database.transaction(async client => {
      await lockHousehold(client, household);
      const period = await this.ledgerDraftPeriod(client, household, periodId);
      const draft = await this.evaluateLedgerDraft(client, household, period, method);
      const totals = await this.ledger.range(household, { from: period.start_date, to: period.end_date }, client);
      return { household_id: household, period_id: periodId, start_date: period.start_date, end_date: period.end_date,
        ...totals, parameter_version: period.version, parameter_id: period.param_set_id, source_revision: period.revision,
        confirmed_at: '', source: 'POSTED_LEDGER', calculation: { ...draft.calculation, vat_vnd: draft.calculation.vat_due_vnd, pit_vnd: draft.calculation.pit_due_vnd } };
    });
  }

  private async ledgerDraftPeriod(client: SqlClient, household: string, periodId: string) {
    validateHousehold(household); uuid(periodId, 'period_id');
    const { rows: [period] } = await client.query(`SELECT p.start_date::text,p.end_date::text,p.label,p.status,p.param_set_id,
      t.version,t.status AS param_status,t.payload,l.ledger_revision::text AS revision,current_database() AS database,
      EXISTS (SELECT 1 FROM tax_demo_confirmation c WHERE c.household_id=p.household_id AND c.period_id=p.id) AS confirmed
      FROM tax_period p LEFT JOIN tax_param_set t ON t.id=p.param_set_id
      JOIN ledger_household_lock l ON l.household_id=p.household_id
      WHERE p.household_id=$1 AND p.id=$2 FOR UPDATE OF p`, [household, periodId]);
    if (!period) throw new NotFoundException('Tax period not found');
    if (period.status !== 'DRAFT' || period.confirmed) throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Confirmed period cannot be recalculated' });
    const version = taxDemoReadVersion();
    if (period.database !== 'taxbook_sales_test' || !version || period.param_status !== 'DRAFT_UNVERIFIED') {
      throw new ConflictException({ code: 'TAX_POLICY_UNAPPROVED', message: 'The period must pin the published sandbox parameter version' });
    }
    if (period.start_date.slice(0, 4) !== period.end_date.slice(0, 4)) {
      throw new ConflictException({ code: 'PARAMETER_MISMATCH', message: 'The sandbox tax period must be within one fiscal year' });
    }
    return period;
  }

  private async evaluateLedgerDraft(client: SqlClient, household: string, period: Awaited<ReturnType<TaxPeriodService['ledgerDraftPeriod']>>, method: PitMethod) {
    const parameter = parseTaxParameter({ ...period.payload, id: period.param_set_id, status: 'DRAFT_UNVERIFIED' });
    if (parameter.legacy) throw new ConflictException({ code: 'PARAMETER_MISMATCH', message: 'Tax Engine v2 requires schema_version 2' });
    const { input, expense_review } = await readDeclarationInputs(client, household, {start_date: period.start_date, end_date: period.end_date}, method, parameter);
    try {
      return { calculation: calculateDraftTaxV2(parameter, input), ...(expense_review ? { expense_review } : {}) };
    } catch (error) {
      invalid('pit_method', error instanceof Error ? error.message : 'Invalid tax inputs');
    }
  }

  async create(household: string, role: string, input: { label: string; start_date: string; end_date: string }, key: string) {
    validateHousehold(household); uuid(key, 'Idempotency-Key');
    if (typeof input.label !== 'string' || !input.label.trim() || input.label.trim().length > 64) {
      invalid('label', 'Must contain 1 to 64 characters');
    }
    date(input.start_date, 'start_date'); date(input.end_date, 'end_date');
    if (input.start_date > input.end_date) invalid('start_date', 'Must not be after end_date');
    const normalized = { label: input.label.trim(), start_date: input.start_date, end_date: input.end_date };
    return this.database.transaction(async client => {
      await lockHousehold(client, household);
      return idempotent(client, household, 'tax-period-create', key, normalized, async () => {
        const id = randomUUID();
        const version = taxDemoReadVersion();
        const parameter = version ? (await client.query(`SELECT id FROM tax_param_set WHERE version=$1
          AND status='DRAFT_UNVERIFIED' AND effective_from<=$2 AND (effective_to IS NULL OR effective_to >= $2)
          AND current_database()='taxbook_sales_test'`, [version, normalized.end_date])).rows[0] : undefined;
        try {
          await client.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,param_set_id)
            VALUES ($1,$2,$3,$4,$5,$6)`, [id, household, normalized.label, normalized.start_date, normalized.end_date, parameter?.id ?? null]);
        } catch (error) {
          if ((error as { code?: string }).code === '23505') throw new ConflictException('Tax period label already exists');
          throw error;
        }
        await client.query(`INSERT INTO tax_period_audit(id,household_id,period_id,actor_role,action,details)
          VALUES ($1,$2,$3,$4,'PERIOD_CREATED',$5::jsonb)`, [randomUUID(), household, id, role, JSON.stringify(normalized)]);
        return { id, household_id: household, ...normalized, status: 'DRAFT', official: false };
      });
    });
  }

  async auditHistory(household: string, periodId: string) {
    validateHousehold(household); uuid(periodId, 'period_id');
    const found = await this.database.query('SELECT id FROM tax_period WHERE household_id=$1 AND id=$2', [household, periodId]);
    if (!found.rows.length) throw new NotFoundException('Tax period not found');
    const result = await this.database.query(`SELECT id,action,actor_role,details,created_at::text
      FROM tax_period_audit WHERE household_id=$1 AND period_id=$2 ORDER BY created_at,id`, [household, periodId]);
    return { items: result.rows };
  }

  async pinDraftParameter(household: string, role: string, periodId: string, parameterId: string) {
    validateHousehold(household); uuid(periodId, 'period_id'); uuid(parameterId, 'parameter_id');
    return this.database.transaction(async client => {
      await lockHousehold(client, household);
      const period = await client.query<{ status: string; param_set_id: string | null }>(
        'SELECT status,param_set_id FROM tax_period WHERE household_id=$1 AND id=$2 FOR UPDATE', [household, periodId]);
      if (!period.rows.length) throw new NotFoundException('Tax period not found');
      const confirmed = await client.query('SELECT 1 FROM tax_demo_confirmation WHERE household_id=$1 AND period_id=$2', [household, periodId]);
      if (period.rows[0].status !== 'DRAFT' || confirmed.rows.length) throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Confirmed period parameters are immutable' });
      const parameter = await client.query<{ status: string; version: string }>(
        'SELECT status,version FROM tax_param_set WHERE id=$1 FOR SHARE', [parameterId]);
      if (!parameter.rows.length) throw new NotFoundException('Tax parameter set not found');
      if (parameter.rows[0].status !== 'DRAFT_UNVERIFIED') throw new ConflictException('Only draft parameters can be pinned by the sandbox API');
      if (period.rows[0].param_set_id !== parameterId) {
        await client.query('UPDATE tax_period SET param_set_id=$1 WHERE household_id=$2 AND id=$3', [parameterId, household, periodId]);
        await client.query(`INSERT INTO tax_period_audit(id,household_id,period_id,actor_role,action,details)
          VALUES ($1,$2,$3,$4,'DRAFT_PARAMETER_PINNED',$5::jsonb)`,
        [randomUUID(), household, periodId, role, JSON.stringify({ parameter_id: parameterId, parameter_version: parameter.rows[0].version })]);
      }
      return { period_id: periodId, parameter_id: parameterId, parameter_version: parameter.rows[0].version,
        status: 'DRAFT', official: false };
    });
  }

  /** Persist internal draft inputs only, never a financial calculation or period confirmation.
   * The revision trigger tracks any committed ledger mutation, even equal-total edits.
   */
  async prepareSnapshot(household: string, periodId: string) {
    validateHousehold(household);
    uuid(periodId, 'period_id');
    return this.database.transaction(async client => {
      await lockHousehold(client, household);
      return this.saveSnapshot(client, household, periodId);
    });
  }

  private async saveSnapshot(client: SqlClient, household: string, periodId: string) {
      const result = await client.query(`SELECT p.id,p.start_date::text,p.end_date::text,p.status,
        p.param_set_id,t.version AS param_version,t.status AS param_status,t.payload AS param_payload
        FROM tax_period p LEFT JOIN tax_param_set t ON t.id=p.param_set_id
        WHERE p.household_id=$1 AND p.id=$2 FOR UPDATE OF p`, [household, periodId]);
      if (!result.rows.length) throw new NotFoundException('Tax period not found');
      const period = result.rows[0];
      if (period.status !== 'DRAFT') throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Cannot rebuild inputs for confirmed period' });
      const range = { from: period.start_date as string, to: period.end_date as string };
      validateRange(household, range);
      const totals = await this.ledger.range(household, range, client);
      const revision = (await client.query('SELECT ledger_revision::text AS revision FROM ledger_household_lock WHERE household_id=$1', [household])).rows[0].revision as string;
      const snapshot = { schema_version: 1, household_id: household, period_id: periodId, ...range,
        source: 'POSTED_LEDGER' as const, status: 'DRAFT' as const, totals,
        param_set_id: period.param_set_id ?? null, param_version: period.param_version ?? null,
        param_status: period.param_status ?? null, param_fingerprint: period.param_set_id ? hash(period.param_payload) : null,
        source_revision: revision, tax_result: null, official: false as const };
      const saved = await client.query(`INSERT INTO tax_draft_snapshot
        (id,household_id,period_id,start_date,end_date,revenue_vnd,expense_vnd,entry_count,schema_version,
         param_set_id,param_version,param_status,param_fingerprint,source_revision,digest)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8,1,$9,$10,$11,$12,$13,$14)
        ON CONFLICT (household_id,period_id,source_revision,digest) DO NOTHING RETURNING ${snapshotColumns}`,
      [randomUUID(), household, periodId, range.from, range.to, totals.revenue_vnd, totals.expense_vnd, totals.entry_count,
        snapshot.param_set_id, snapshot.param_version, snapshot.param_status, snapshot.param_fingerprint, revision, hash(snapshot)]);
      const row = saved.rows[0] ?? (await client.query(`SELECT ${snapshotColumns} FROM tax_draft_snapshot
        WHERE household_id=$1 AND period_id=$2 AND source_revision=$3 AND digest=$4`, [household,periodId,revision,hash(snapshot)])).rows[0];
      if (saved.rows.length) await client.query(`INSERT INTO tax_period_audit(id,household_id,period_id,actor_role,action,details)
        VALUES ($1,$2,$3,'ADMIN','DRAFT_SNAPSHOT_CREATED',$4::jsonb)`,
      [randomUUID(), household, periodId, JSON.stringify({ snapshot_id: row.id, source_revision: revision, digest: row.digest })]);
      return snapshotFromRow(row);
  }

  async recordAudit(household: string, role: string, periodId: string, action: string, details: unknown) {
    validateHousehold(household); uuid(periodId, 'period_id');
    const result = await this.database.query('SELECT id FROM tax_period WHERE household_id=$1 AND id=$2', [household, periodId]);
    if (!result.rows.length) throw new NotFoundException('Tax period not found');
    await this.database.query(`INSERT INTO tax_period_audit(id,household_id,period_id,actor_role,action,details)
      VALUES ($1,$2,$3,$4,$5,$6::jsonb)`, [randomUUID(), household, periodId, role, action, JSON.stringify(details)]);
  }

  readSnapshot(household: string, snapshotId: string) { return this.snapshots.read(household,snapshotId); }
  listSnapshots(household: string, options: SnapshotPage = {}) { return this.snapshots.list(household,options); }
  snapshotFreshness(household: string, ids: string[]) { return this.snapshots.freshness(household,ids); }
}
