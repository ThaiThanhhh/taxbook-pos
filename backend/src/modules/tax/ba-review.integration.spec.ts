import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import type { INestApplication } from '@nestjs/common';
import { sign } from 'jsonwebtoken';
import { createApp } from '../../app';
import { Database } from '../../common/database';
import { LedgerService } from '../ledger/ledger.service';
import { TaxDemoService } from './tax-demo';

const postgres = process.env.DATABASE_URL ? describe : describe.skip;

postgres('BA Ledger-backed tax and reminders on PostgreSQL', () => {
  const household = 'ba-review-' + randomUUID();
  const parameterId = randomUUID();
  const periodId = randomUUID();
  const secret = randomUUID();
  const version = 'ba-review-' + randomUUID();
  let db: Database;
  let app: INestApplication;
  let base: string;

  beforeAll(async () => {
    const url = new URL(process.env.DATABASE_URL!);
    expect(['localhost', '127.0.0.1']).toContain(url.hostname);
    expect(url.pathname).toBe('/taxbook_sales_test');
    Object.assign(process.env, { JWT_SECRET: secret, TAX_DEMO_ENABLED: 'true', TAX_DEMO_READ_VERSION: version });
    db = new Database();
    expect((await db.query('SELECT current_database() AS name')).rows[0].name).toBe('taxbook_sales_test');
    const fixture = JSON.parse(await readFile('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json', 'utf8'));
    await db.query(`INSERT INTO tax_param_set(id,version,effective_from,status,payload)
      VALUES ($1,$2,$3,'DRAFT_UNVERIFIED',$4::jsonb)`, [parameterId, version, fixture.effective_from, JSON.stringify({ ...fixture, version })]);
    await db.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,param_set_id)
      VALUES ($1,$2,'2026-Q4','2026-10-01','2026-12-31',$3)`, [periodId, household, parameterId]);
    app = await createApp(db);
    await app.listen(0, '127.0.0.1');
    base = (await app.getUrl()) + '/api/v1';
  });

  afterAll(async () => { if (app) await app.close(); else await db?.onModuleDestroy(); });

  async function call(path: string, role: string | null, home = household, body?: object, key = randomUUID()) {
    const token = role && sign({ household_id: home, role }, secret, {
      algorithm: 'HS256', issuer: 'taxbook-pos', audience: 'taxbook-pos-api', expiresIn: '5m',
    });
    const response = await fetch(base + path, { method: body ? 'POST' : 'GET', headers: {
      ...(token ? { authorization: 'Bearer ' + token } : {}),
      ...(body ? { 'content-type': 'application/json', 'idempotency-key': key } : {}),
    }, body: body ? JSON.stringify(body) : undefined });
    return { status: response.status, body: await response.json() };
  }

  test('OWNER preview calculates from the household Ledger, rejects client totals and tracks revision on retry', async () => {
    const path = '/tax/demo/periods/' + periodId + '/calculate';
    const method = { pit_method: 'RATIO' };
    expect((await call(path, 'OWNER', household, method)).body.calculation).toMatchObject({
      revenue_ytd_vnd: 0, pit_ytd_vnd: 0, vat_ytd_vnd: 0,
    });
    expect((await call(path, null, household, method)).status).toBe(401);
    expect((await call(path, 'STAFF', household, method)).status).toBe(403);
    expect((await call(path, 'OWNER', 'other-ba-household', method)).status).toBe(404);
    expect((await call(path, 'OWNER', household, { ...method, revenue_ytd_vnd: 1 })).status).toBe(422);
    const post = (day: string, amount: number) => app.get(LedgerService).recordSale(household, {
      sale_id: randomUUID(), entry_date: day, amount_vnd: amount, sector_code: 'SERVICE',
      payments: [{ method: 'CASH', amount_vnd: amount }],
    });
    await post('2026-09-30', 900_000_000);
    await post('2026-10-01', 300_000_000);
    const key = randomUUID();
    const [preview, replay] = await Promise.all([call(path, 'OWNER', household, method, key), call(path, 'OWNER', household, method, key)]);
    expect(preview.status).toBe(200);
    expect(replay).toEqual(preview);
    expect(preview.body).toMatchObject({ official: false, calculation: {
      revenue_ytd_vnd: 1_200_000_000, vat_ytd_vnd: 60_000_000, pit_ytd_vnd: 4_000_000,
      activity_lines: expect.arrayContaining([expect.objectContaining({
        industry_group: 'SERVICE', period_revenue_vnd: 300_000_000, allocated_threshold_vnd: 1_000_000_000,
      })]),
    } });
    expect((await call(path, 'ADMIN', household, method)).status).toBe(200);
    await post('2026-10-02', 10);
    expect((await call(path, 'OWNER', household, method, key)).status).toBe(409);
    const official = await call('/tax/periods/' + periodId + '/confirm', 'OWNER', household, method);
    expect(official).toMatchObject({ status: 409, body: { error: { code: 'TAX_POLICY_UNAPPROVED' } } });
  });

  test('coalesces sandbox reminder lead times, preserves source and scopes by household', async () => {
    await app.get(TaxDemoService).createReminder({ household_id: household, role: 'ADMIN' }, {
      parameter_id: parameterId, filing_period: 'QUARTER', period_label: '2026-Q4', due_on: '2027-02-01',
      timezone: 'Asia/Ho_Chi_Minh', days_before: 7, days_before_list: [7, 3, 1],
    });
    const result = await call('/reminders', 'OWNER');
    expect(result.status).toBe(200);
    expect(result.body.items).toEqual([expect.objectContaining({
      id: expect.any(String), kind: 'TAX_FILING', due_date: '2027-02-01', status: 'OPEN',
      filing_period: 'QUARTER', period_label: '2026-Q4', official: false, delivered: false,
      title: expect.stringContaining('sandbox'),
    })]);
    expect((await call('/reminders', 'OWNER', 'other-ba-household')).body).toEqual({ items: [] });
    expect((await call('/reminders', null)).status).toBe(401);
  });
});

