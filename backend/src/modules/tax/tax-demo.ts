import { ForbiddenException, Injectable, ServiceUnavailableException } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { Database } from '../../common/database';
import type { Principal } from '../../common/http';
import { calculateTax, TaxBases } from './tax-engine';
import { TaxParams, validateParams } from './tax-params';
import { date, money } from '../ledger/helpers';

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

@Injectable()
export class TaxDemoService {
  constructor(private readonly database: Database) {}

  async createDraft(principal: Principal, raw: unknown) {
    assertTaxDemoEnvironment();
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    const params = validateParams({ ...(raw as Record<string, unknown>), id: undefined, status: 'DRAFT_UNVERIFIED', approved_by: undefined });
    const id = randomUUID();
    await this.database.query(`INSERT INTO tax_param_set(id,version,effective_from,effective_to,status,approved_by,payload)
      VALUES ($1,$2,$3,$4,'DRAFT_UNVERIFIED',NULL,$5::jsonb)`,
    [id, params.version, params.effective_from, params.effective_to ?? null, JSON.stringify({ ...params, id, approved_by: undefined })]);
    return { id, ...params, status: 'DRAFT_UNVERIFIED' as const, approved_by: null, official: false as const };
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
    return { ...calculateTax(params, bases, { mode: 'DEMO', rounding: 'HALF_UP' }), official: false as const,
      assumptions: ['Synthetic fixture parameters; not approved by BA', 'HALF_UP is a demo-only arithmetic choice', 'Not a tax filing result'] };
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
}
