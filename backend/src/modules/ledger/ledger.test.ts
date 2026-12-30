import 'reflect-metadata';
import { after, before, test, mock } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { randomUUID } from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';
import { INestApplication } from '@nestjs/common';
import { sign } from 'jsonwebtoken';
import { Pool, QueryResultRow } from 'pg';
import { unzipSync } from 'fflate';
import { createApp } from '../../app';
import { Database, SqlClient } from '../../common/database';
import { LedgerService } from './ledger.service';
import { parseBankCsv } from './bank.service';
import type { SalePosting, SaleRefundPosting, SalesLedgerPort } from './sales-ledger.contract';
import { LedgerSummaryService } from './ledger-summary.service';
import { TaxPeriodService } from '../tax/tax-period.service';

// PGlite executes PostgreSQL SQL, constraints, and transactions in-process.
// This is not a pg Pool/network test; run the documented smoke check against PostgreSQL too.
class TestDatabase extends Database {
  readonly engine = new PGlite();
  override async query<T extends QueryResultRow = QueryResultRow>(sql: string, values?: unknown[]) {
    const result = await this.engine.query<T>(sql, values);
    return { rows: result.rows, command: '', rowCount: result.rows.length, oid: 0, fields: [] };
  }
  override async transaction<T>(work: (client: SqlClient) => Promise<T>): Promise<T> {
    return this.engine.transaction(client => work({ query: async <R extends QueryResultRow>(sql: string, values?: unknown[]) => {
      if (!values && sql.includes(';')) {
        const results = await client.exec(sql);
        return { rows: (results.at(-1)?.rows ?? []) as R[] };
      }
      return client.query<R>(sql, values);
    } }));
  }
  override async onModuleDestroy() { await this.engine.close(); await super.onModuleDestroy(); }
}
let app: INestApplication;
let database: Database;
let base: string;
const secret = 'integration-test-only-not-a-real-secret-123456';
function token(household = 'house-a', role = 'OWNER') {
  return sign({ household_id: household, role }, secret, { algorithm: 'HS256', issuer: 'taxbook-pos', audience: 'taxbook-pos-api', expiresIn: '5m' });
}
async function request(path: string, options: { method?: string; body?: unknown; household?: string; role?: string; key?: string; auth?: string | null } = {}) {
  const headers: Record<string, string> = {};
  const auth = options.auth === undefined ? token(options.household, options.role) : options.auth;
  if (auth) headers.authorization = `Bearer ${auth}`;
  if (options.key) headers['Idempotency-Key'] = options.key;
  if (options.body) headers['content-type'] = 'application/json';
  const response = await fetch(`${base}${path}`, { method: options.method ?? 'GET', headers,
    body: options.body ? JSON.stringify(options.body) : undefined });
  return { status: response.status, body: await response.json() as any };
}
const expense = { date: '2026-10-30', amount_vnd: 125000, category: 'supplies' };

async function uploadCsv(csv: string, household: string) {
  const form = new FormData(); form.append('file', new Blob([csv]), 'bank.csv');
  const response = await fetch(`${base}/bank-statements/import`, { method: 'POST',
    headers: { authorization: `Bearer ${token(household)}` }, body: form });
  return { status: response.status, body: await response.json() as any };
}

async function lockPeriod(household: string, start: string, end: string) {
  const paramId = randomUUID();
  await database.query(`INSERT INTO tax_param_set (id,version,effective_from,status,approved_by,payload)
    VALUES ($1,$2,'2026-01-01','APPROVED','test-reviewer','{}')`, [paramId, `test-${paramId}`]);
  await database.transaction(async client => {
    // Test-only fixture; production confirm API must take the same household lock.
    await client.query('INSERT INTO ledger_household_lock VALUES ($1) ON CONFLICT DO NOTHING', [household]);
    await client.query('SELECT household_id FROM ledger_household_lock WHERE household_id=$1 FOR UPDATE', [household]);
    await client.query(`INSERT INTO tax_period (id,household_id,label,start_date,end_date,status,param_set_id,vat_vnd,pit_vnd)
      VALUES ($1,$2,$3,$6,$4,'CONFIRMED',$5,0,0)`, [randomUUID(), household, start, end, paramId, start]);
  });
}

before(async () => {
  process.env.JWT_SECRET = secret;
  process.env.JWT_ISSUER = 'taxbook-pos';
  process.env.JWT_AUDIENCE = 'taxbook-pos-api';
  process.env.TAX_CONFIG_DIR = resolve('../config/tax');
  if (process.env.TEST_DATABASE_URL) {
    process.env.DATABASE_URL = process.env.TEST_DATABASE_URL;
    database = new Database();
    const tables = await database.query("SELECT tablename FROM pg_tables WHERE schemaname='public'");
    if (tables.rows.length) throw new Error('TEST_DATABASE_URL must point to a disposable empty database');
  } else { database = new TestDatabase(); }
  for (const module of ['ledger', 'tax']) {
    const sql = await readFile(resolve('src/modules', module, 'schema.sql'), 'utf8');
    if (database instanceof TestDatabase) await database.engine.exec(sql);
    else await database.query(sql);
  }
  const migration = await readFile(resolve('migrations/proposals/tax-draft-snapshot.sql'), 'utf8');
  await database.transaction(client => client.query(migration));
  await database.transaction(async client => client.query(await readFile(resolve('migrations/proposals/snapshot-list-index.sql'),'utf8')));
  await database.transaction(async client => client.query(await readFile(resolve('migrations/proposals/tax-demo-confirmation.sql'),'utf8')));
  await database.transaction(async client => client.query(await readFile(resolve('migrations/027_tax_declaration_inputs.sql'),'utf8')));
  await database.transaction(async client => client.query(await readFile(resolve('migrations/proposals/tax-api-audit.sql'),'utf8')));
  app = await createApp(database);
  await app.listen(0, '127.0.0.1');
  base = `${await app.getUrl()}/api/v1`;
});
after(async () => { if (app) await app.close(); else if (database) await database.onModuleDestroy(); });

test('requires a signed expiring JWT and restricts STAFF', async () => {
  const hello = await fetch(`${base}/`);
  assert.equal(hello.status, 200);
  assert.equal(await hello.text(), 'Hello World!');
  assert.equal((await request('/ledger', { auth: null })).status, 401);
  assert.equal((await request('/ledger', { auth: 'test' })).status, 401);
  assert.equal((await request('/ledger', { role: 'STAFF' })).status, 403);
  const expired = sign({ household_id: 'house-a', role: 'OWNER' }, secret, { issuer: 'taxbook-pos', audience: 'taxbook-pos-api', expiresIn: -1 });
  assert.equal((await request('/ledger', { auth: expired })).status, 401);
});

test('tax period API preserves OpenAPI states and isolates households', async () => {
  const id = randomUUID();
  await database.query("INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,'period-house','2026-Q4','2026-10-01','2026-12-31')", [id]);
  const result = await request('/tax/periods', { household: 'period-house' });
  assert.equal(result.status, 200);
  assert.deepEqual(result.body.items, [{ id, label: '2026-Q4', start_date: '2026-10-01', end_date: '2026-12-31', status: 'DRAFT' }]);
  assert.deepEqual((await request(`/tax/periods/${id}`, { household: 'period-house' })).body, result.body.items[0]);
  assert.equal(result.body.next_cursor, null);
  assert.deepEqual((await request('/tax/periods', { household: 'other-house' })).body.items, []);
  assert.equal((await request('/tax/periods', { auth: null })).status, 401);
  assert.equal((await request('/tax/periods', { role: 'STAFF' })).status, 403);
});

test('tax period list and detail preserve known amounts and derive YTD from posted Ledger without summing overlapping periods', async () => {
  const household = 'tax-amount-contract';
  const other = 'tax-amount-other';
  const draft = randomUUID();
  const partial = randomUUID();
  const zero = randomUUID();
  const calculated = randomUUID();
  const confirmed = randomUUID();
  const parameter = randomUUID();
  await database.query(`INSERT INTO tax_param_set(id,version,effective_from,status,payload)
    VALUES($1,'amount-contract-test','2026-01-01','DRAFT_UNVERIFIED','{}')`, [parameter]);
  await database.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,revenue_vnd,vat_vnd,pit_vnd,status,param_set_id) VALUES
    ($1,$6,'empty','2025-10-01','2025-12-31',NULL,NULL,NULL,'DRAFT',NULL),
    ($2,$6,'monthly','2026-01-01','2026-01-31',700,NULL,NULL,'DRAFT',NULL),
    ($3,$6,'net-zero','2026-02-01','2026-02-28',0,0,0,'DRAFT',NULL),
    ($4,$6,'quarterly','2026-01-01','2026-03-31',700,35,14,'DRAFT',NULL),
    ($5,$6,'confirmed','2026-04-01','2026-06-30',NULL,40,20,'CONFIRMED',$7)`,
  [draft, partial, zero, calculated, confirmed, household, parameter]);
  for (const [entryHouse, day, type, amount] of [
    [household, '2025-12-31', 'EXPENSE', 12],
    [household, '2026-01-01', 'REVENUE', 800],
    [household, '2026-01-31', 'REVENUE', -100],
    [household, '2026-02-01', 'REVENUE', -700],
    [household, '2026-03-31', 'REVENUE', 700],
    [household, '2026-07-01', 'REVENUE', 300],
    [other, '2026-01-01', 'REVENUE', 9999],
  ] as const) {
    const id = randomUUID();
    await database.query(`INSERT INTO ledger_entry(id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
      VALUES($1::uuid,$2,$4,$3,$4,$5,'TAX_AMOUNT_TEST',$1::uuid::text)`, [id, entryHouse, day, type, amount]);
  }
  const expected = {
    [draft]: {},
    [partial]: { revenue_vnd: 700, ytd_revenue_vnd: 700 },
    [zero]: { revenue_vnd: 0, vat_vnd: 0, pit_vnd: 0, ytd_revenue_vnd: 0 },
    [calculated]: { revenue_vnd: 700, vat_vnd: 35, pit_vnd: 14, ytd_revenue_vnd: 700 },
    [confirmed]: { vat_vnd: 40, pit_vnd: 20, ytd_revenue_vnd: 700 },
  };
  const result = await request('/tax/periods', { household });
  assert.equal(result.status, 200);
  assert.equal(result.body.items.length, 5);
  for (const item of result.body.items) {
    const detail = await request(`/tax/periods/${item.id}`, { household });
    assert.deepEqual(detail, { status: 200, body: item });
    const amounts = Object.fromEntries(Object.entries(item).filter(([key]) => key.endsWith('_vnd')));
    assert.deepEqual(amounts, expected[item.id]);
  }
  assert.equal(result.body.items.find((item: { id: string }) => item.id === confirmed).status, 'CONFIRMED');
  assert.deepEqual((await request('/tax/periods', { household: other })).body.items, []);
  assert.equal((await request(`/tax/periods/${confirmed}`, { household: other })).status, 404);
});

test('tax period create is household-scoped, idempotent, paginated and auditable on PostgreSQL', async () => {
  const body = { label: '2026-API-A', start_date: '2026-01-01', end_date: '2026-03-31' };
  const key = randomUUID();
  const created = await request('/tax/periods', { method: 'POST', body, key, household: 'tax-api-house', role: 'OWNER' });
  assert.equal(created.status, 201);
  assert.equal(created.body.status, 'DRAFT');
  assert.equal(created.body.official, false);
  assert.deepEqual(await request('/tax/periods', { method: 'POST', body, key, household: 'tax-api-house', role: 'OWNER' }), created);
  assert.equal((await request('/tax/periods', { method: 'POST', body, key: randomUUID(), household: 'tax-api-house' })).status, 409);
  assert.equal((await request('/tax/periods', { method: 'POST', body, key: randomUUID(), role: 'STAFF' })).status, 403);
  const detail = await request(`/tax/periods/${created.body.id}`, { household: 'tax-api-house' });
  assert.equal(detail.status, 200);
  assert.equal(detail.body.label, body.label);
  assert.equal((await request(`/tax/periods/${created.body.id}`, { household: 'another-tax-house' })).status, 404);
  const audit = await request(`/tax/periods/${created.body.id}/audit`, { household: 'tax-api-house' });
  assert.equal(audit.status, 200);
  assert.equal(audit.body.items[0].action, 'PERIOD_CREATED');
  assert.equal((await request('/tax/periods', { method: 'POST', body: { label: '2026-API-B', start_date: '2026-04-01', end_date: '2026-06-30' }, key: randomUUID(), household: 'tax-api-house' })).status, 201);
  const pageOne = await request('/tax/periods?limit=1', { household: 'tax-api-house' });
  assert.equal(pageOne.status, 200);
  assert.equal(pageOne.body.items.length, 1);
  assert.equal(typeof pageOne.body.next_cursor, 'string');
  const pageTwo = await request(`/tax/periods?limit=1&cursor=${encodeURIComponent(pageOne.body.next_cursor)}`, { household: 'tax-api-house' });
  assert.equal(pageTwo.status, 200);
  assert.equal(pageTwo.body.items.length, 1);
  assert.notEqual(pageOne.body.items[0].id, pageTwo.body.items[0].id);
});

test('Admin parameter API stores only immutable-version drafts and exposes audit without household data', async () => {
  const oldEnabled = process.env.TAX_DEMO_ENABLED; const oldUrl = process.env.DATABASE_URL;
  process.env.TAX_DEMO_ENABLED = 'true';
  process.env.DATABASE_URL = 'postgresql://127.0.0.1/taxbook_sales_test';
  try {
    const fixture = JSON.parse(await readFile(resolve('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json'), 'utf8'));
    fixture.version = `api-draft-${randomUUID()}`;
    fixture.status = 'APPROVED'; fixture.approved_by = 'caller-must-not-approve';
    const key = randomUUID();
    const created = await request('/admin/tax-param-sets', { method: 'POST', body: fixture, key, role: 'ADMIN' });
    assert.equal(created.status, 201, JSON.stringify(created.body));
    assert.equal(created.body.status, 'DRAFT_UNVERIFIED');
    assert.equal(created.body.official, false);
    assert.equal(created.body.approved_by, null);
    assert.deepEqual(await request('/admin/tax-param-sets', { method: 'POST', body: fixture, key, role: 'ADMIN' }), created);
    assert.equal((await request('/admin/tax-param-sets', { role: 'OWNER' })).status, 403);
    const stored = await database.query('SELECT status,approved_by,payload FROM tax_param_set WHERE id=$1', [created.body.id]);
    assert.equal(stored.rows[0].status, 'DRAFT_UNVERIFIED');
    assert.equal(stored.rows[0].approved_by, null);
    const audit = await request(`/admin/tax-param-sets/${created.body.id}/audit`, { role: 'ADMIN' });
    assert.equal(audit.status, 200);
    assert.equal(audit.body.items[0].action, 'PARAMETER_DRAFT_CREATED');
    assert.equal((await request('/tax/params?as_of=2026-12-21')).status, 404);
    const approvedId = randomUUID();
    const approved = { ...fixture, id: approvedId, version: `approved-test-${approvedId}`, status: 'APPROVED', approved_by: 'test-fixture-only', effective_from: '2027-01-01' };
    await database.query(`INSERT INTO tax_param_set(id,version,effective_from,effective_to,status,approved_by,payload)
      VALUES ($1,$2,$3,$4,'APPROVED',$5,$6::jsonb)`, [approvedId, approved.version, approved.effective_from,
      approved.effective_to, approved.approved_by, JSON.stringify(approved)]);
    const selected = await request('/tax/params?as_of=2027-01-01');
    assert.equal(selected.status, 200);
    assert.equal(selected.body.version, approved.version);
    assert.equal(selected.body.status, 'APPROVED');
  } finally {
    if (oldEnabled === undefined) delete process.env.TAX_DEMO_ENABLED; else process.env.TAX_DEMO_ENABLED = oldEnabled;
    if (oldUrl === undefined) delete process.env.DATABASE_URL; else process.env.DATABASE_URL = oldUrl;
  }
});

test('Tax v2 draft lifecycle recalculates fresh Ledger input, refuses stale snapshots and confirms only in sandbox', async () => {
  const oldEnabled = process.env.TAX_DEMO_ENABLED; const oldUrl = process.env.DATABASE_URL;
  const oldReadVersion = process.env.TAX_DEMO_READ_VERSION;
  process.env.TAX_DEMO_ENABLED = 'true'; process.env.DATABASE_URL = 'postgresql://127.0.0.1/taxbook_sales_test';
  try {
    const fixture = JSON.parse(await readFile(resolve('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json'), 'utf8'));
    fixture.version = `period-v2-${randomUUID()}`;
    const parameter = await request('/admin/tax-param-sets', { method: 'POST', key: randomUUID(), role: 'ADMIN', body: fixture });
    assert.equal(parameter.status, 201);
    const household = `tax-v2-api-${randomUUID()}`;
    const period = await request('/tax/periods', { method: 'POST', key: randomUUID(), household, role: 'ADMIN',
      body: { label: '2026-FY', start_date: '2026-01-01', end_date: '2026-12-31' } });
    assert.equal(period.status, 201);
    const pin = await request(`/tax/periods/${period.body.id}/parameter`, { method: 'POST', role: 'ADMIN', household,
      body: { parameter_id: parameter.body.id } });
    assert.equal(pin.status, 200);
    const official = await request(`/tax/periods/${period.body.id}/calculate`, { method: 'POST', role: 'ADMIN', household });
    assert.equal(official.status, 409);
    assert.equal(official.body.error.code, 'TAX_POLICY_UNAPPROVED');
    const ledger = app.get(LedgerService);
    const saleOne = { sale_id: `sale-${randomUUID()}`, entry_date: '2026-10-01', amount_vnd: 2_000_000_000,
      sector_code: 'SERVICE', payments: [{ method: 'CASH' as const, amount_vnd: 2_000_000_000 }] };
    await ledger.recordSale(household, saleOne);
    const snapshotOne = await request(`/tax/demo/periods/${period.body.id}/snapshot`, { method: 'POST', role: 'ADMIN', household });
    assert.equal(snapshotOne.status, 200);
    const makeInput = (saleIds: string[]) => ({ as_of: '2026-12-31', pit_method: 'RATIO',
      ytd_revenue_by_activity: {}, ytd_eligible_expense_by_activity: {}, period_expenses: [],
      period_revenue_events: saleIds.map((id, index) => ({ id, kind: 'SALE', activity_code: 'SERVICE', amount_vnd: index === 0 ? 2_000_000_000 : 100 })),
      previously_declared_vat_vnd: 0, previously_declared_pit_vnd: 0 });
    const preview = await request(`/tax/demo/periods/${period.body.id}/calculate`, { method: 'POST', role: 'ADMIN', household,
      body: { snapshot_id: snapshotOne.body.id, parameter_id: parameter.body.id, calculation_input: makeInput([saleOne.sale_id]) } });
    assert.equal(preview.status, 200);
    assert.equal(preview.body.official, false);
    assert.equal(preview.body.calculation.revenue_ytd_vnd, 2_000_000_000);
    const saleTwo = { ...saleOne, sale_id: `sale-${randomUUID()}`, amount_vnd: 100,
      payments: [{ method: 'CASH' as const, amount_vnd: 100 }] };
    await ledger.recordSale(household, saleTwo);
    const stale = await request(`/tax/demo/snapshots/${snapshotOne.body.id}`, { role: 'ADMIN', household });
    assert.equal(stale.status, 200);
    assert.equal(stale.body.stale, true);
    assert.ok(stale.body.stale_reasons.includes('LEDGER_REVISION_CHANGED'));
    const blocked = await request(`/tax/demo/periods/${period.body.id}/calculate`, { method: 'POST', role: 'ADMIN', household,
      body: { snapshot_id: snapshotOne.body.id, parameter_id: parameter.body.id, calculation_input: makeInput([saleOne.sale_id]) } });
    assert.equal(blocked.status, 409);
    assert.equal(blocked.body.error.code, 'SNAPSHOT_STALE');
    const snapshotTwo = await request(`/tax/demo/periods/${period.body.id}/snapshot`, { method: 'POST', role: 'ADMIN', household });
    assert.equal(snapshotTwo.status, 200);
    const calculationInput = makeInput([saleOne.sale_id, saleTwo.sale_id]);
    const calculated = await request(`/tax/demo/periods/${period.body.id}/calculate`, { method: 'POST', role: 'ADMIN', household,
      body: { snapshot_id: snapshotTwo.body.id, parameter_id: parameter.body.id, calculation_input: calculationInput } });
    assert.equal(calculated.status, 200);
    assert.equal(calculated.body.calculation.revenue_ytd_vnd, 2_000_000_100);
    const confirmationBody = { snapshot_id: snapshotTwo.body.id, parameter_id: parameter.body.id, calculation_input: calculationInput };
    const confirmKey = randomUUID();
    const confirmed = await request(`/tax/demo/periods/${period.body.id}/confirm`, { method: 'POST', role: 'ADMIN', household,
      key: confirmKey, body: confirmationBody });
    assert.equal(confirmed.status, 200);
    assert.equal(confirmed.body.status, 'DEMO_CONFIRMED');
    assert.equal(confirmed.body.official, false);
    assert.equal(confirmed.body.draft_input.pit_method, 'RATIO');
    assert.equal(confirmed.body.draft_input.period_revenue_events.length, 2);
    assert.deepEqual(await request(`/tax/demo/periods/${period.body.id}/confirm`, { method: 'POST', role: 'ADMIN', household,
      key: confirmKey, body: confirmationBody }), confirmed);
    const audit = await request(`/tax/periods/${period.body.id}/audit`, { role: 'ADMIN', household });
    assert.ok(audit.body.items.some((event: any) => event.action === 'DEMO_TAX_CONFIRMED'));
    const returned = await fetch(`${base}/tax/periods/${period.body.id}/return-draft?format=xlsx`, {
      headers: { authorization: `Bearer ${token(household, 'ADMIN')}` },
    });
    assert.equal(returned.status, 200);
    assert.match(returned.headers.get('content-type') ?? '', /spreadsheetml/);
    const csvReturn = await fetch(`${base}/tax/periods/${period.body.id}/return-draft?format=csv`, {
      headers: { authorization: `Bearer ${token(household, 'ADMIN')}` },
    });
    const csvText = Buffer.from(await csvReturn.arrayBuffer()).toString('utf8');
    assert.equal(csvReturn.status, 200);
    assert.match(csvReturn.headers.get('content-type') ?? '', /text\/csv/);
    assert.equal(csvText.charCodeAt(0), 0xfeff);
    assert.match(csvText, /BẢN NHÁP/);
    assert.match(csvText, /sale-/);
    await assert.rejects(() => ledger.recordSale(household, { ...saleTwo, sale_id: `post-confirm-${randomUUID()}` }));
    const current = await database.query('SELECT current_database() AS name');
    if (current.rows[0].name === 'taxbook_sales_test') {
      process.env.TAX_DEMO_READ_VERSION = fixture.version;
      const fresh = await request('/tax/periods', { household });
      assert.equal(fresh.status, 200);
      assert.equal(fresh.body.items[0].official, false);
      assert.equal(fresh.body.items[0].vat_vnd, confirmed.body.calculation.vat_due_vnd);
      assert.equal(fresh.body.items[0].pit_vnd, confirmed.body.calculation.pit_due_vnd);
      assert.equal(fresh.body.items[0].ytd_revenue_vnd, 2_000_000_100);
      const path = `/tax/periods/${period.body.id}`;
      assert.deepEqual((await request(path, { household })).body, fresh.body.items[0]);
      await ledger.recordSale(household, { ...saleTwo, sale_id: randomUUID(), entry_date: '2027-01-01' });
      const staleRead = await request(path, { household });
      for (const field of ['revenue_vnd', 'vat_vnd', 'pit_vnd', 'official']) {
        assert.equal(Object.hasOwn(staleRead.body, field), false, field);
      }
      assert.equal(staleRead.body.ytd_revenue_vnd, 2_000_000_100);
      assert.deepEqual((await request('/tax/periods', { household })).body.items, [staleRead.body]);
    }
  } finally {
    if (oldEnabled === undefined) delete process.env.TAX_DEMO_ENABLED; else process.env.TAX_DEMO_ENABLED = oldEnabled;
    if (oldUrl === undefined) delete process.env.DATABASE_URL; else process.env.DATABASE_URL = oldUrl;
    if (oldReadVersion === undefined) delete process.env.TAX_DEMO_READ_VERSION; else process.env.TAX_DEMO_READ_VERSION = oldReadVersion;
  }
});

test('derived QA cases retain exact VAT and PIT at 3b and 50b through Ledger, snapshot and Tax HTTP', async () => {
  const oldEnabled = process.env.TAX_DEMO_ENABLED;
  const oldUrl = process.env.DATABASE_URL;
  process.env.TAX_DEMO_ENABLED = 'true';
  process.env.DATABASE_URL = 'postgresql://127.0.0.1/taxbook_sales_test';
  try {
    const fixture = JSON.parse(await readFile(resolve('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json'), 'utf8'));
    const parameter = await request('/admin/tax-param-sets', { method: 'POST', key: randomUUID(), role: 'ADMIN',
      body: { ...fixture, version: `qa-boundary-${randomUUID()}` } });
    assert.equal(parameter.status, 201);
    const cases = [
      { revenue: 3_000_000_000, bracket: 'B1', method: 'RATIO', vat: 150_000_000, pit: 40_000_000 },
      { revenue: 3_000_000_001, bracket: 'B2', method: 'INCOME', vat: 150_000_000, pit: 510_000_000 },
      { revenue: 50_000_000_000, bracket: 'B2', method: 'INCOME', vat: 2_500_000_000, pit: 8_500_000_000 },
      { revenue: 50_000_000_001, bracket: 'B3', method: 'INCOME', vat: 2_500_000_000, pit: 10_000_000_000 },
    ];
    for (const { revenue, bracket, method, vat, pit } of cases) {
      const household = `qa-tax-boundary-${revenue}`;
      const admin = { role: 'ADMIN', household, method: 'POST' };
      const period = await request('/tax/periods', { ...admin, key: randomUUID(),
        body: { label: '2026-FY', start_date: '2026-01-01', end_date: '2026-12-31' } });
      assert.equal(period.status, 201);
      const path = `/tax/demo/periods/${period.body.id}`;
      const pin = await request(`/tax/periods/${period.body.id}/parameter`, { ...admin,
        body: { parameter_id: parameter.body.id } });
      assert.equal(pin.status, 200);
      const saleId = randomUUID();
      await app.get(LedgerService).recordSale(household, { sale_id: saleId, entry_date: '2026-10-01',
        amount_vnd: revenue, sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: revenue }] });
      const snapshot = await request(`${path}/snapshot`, admin);
      assert.equal(snapshot.status, 200);
      assert.equal(snapshot.body.totals.revenue_vnd, revenue);
      const preview = await request(`${path}/calculate`, { ...admin, body: {
        snapshot_id: snapshot.body.id, parameter_id: parameter.body.id,
        calculation_input: { as_of: '2026-12-31', pit_method: method,
          ytd_revenue_by_activity: {}, ytd_eligible_expense_by_activity: {}, period_expenses: [],
          period_revenue_events: [{ id: saleId, kind: 'SALE', activity_code: 'SERVICE', amount_vnd: revenue }],
          previously_declared_vat_vnd: 0, previously_declared_pit_vnd: 0 },
      } });
      assert.equal(preview.status, 200, JSON.stringify(preview.body));
      assert.equal(preview.body.official, false);
      const result = preview.body.calculation;
      assert.deepEqual([result.revenue_ytd_vnd, result.bracket_code, result.pit_method, result.vat_due_vnd, result.pit_due_vnd],
        [revenue, bracket, method, vat, pit]);
    }
  } finally {
    if (oldEnabled === undefined) delete process.env.TAX_DEMO_ENABLED; else process.env.TAX_DEMO_ENABLED = oldEnabled;
    if (oldUrl === undefined) delete process.env.DATABASE_URL; else process.env.DATABASE_URL = oldUrl;
  }
});

test('manual expense posts once; idempotent retries return the same response', async () => {
  const key = randomUUID();
  const first = await request('/expenses', { method: 'POST', key, body: expense });
  assert.equal(first.status, 201);
  assert.equal(first.body.confirmed, true);
  const retry = await request('/expenses', { method: 'POST', key, body: expense });
  assert.deepEqual(retry.body, first.body);
  const changed = await request('/expenses', { method: 'POST', key, body: { ...expense, amount_vnd: 1 } });
  assert.equal(changed.status, 409);
  const ledger = await request('/ledger');
  assert.equal(ledger.body.items.filter((row: any) => row.ref_id === first.body.id).length, 1);
  assert.equal(ledger.body.items[0].entry_date, expense.date);
  assert.equal(ledger.body.items[0].amount_vnd, expense.amount_vnd);
});

test('OCR draft stays outside ledger until confirmation; repeated confirmation is safe', async () => {
  const created = await request('/expenses', { method: 'POST', key: randomUUID(), body: { ...expense, source: 'OCR' } });
  assert.equal(created.status, 201);
  assert.equal(created.body.confirmed, false);
  const id = created.body.id;
  assert.equal((await request('/ledger')).body.items.some((row: any) => row.ref_id === id), false);
  assert.equal((await request(`/expenses/${id}/confirm`, { household: 'house-b', method: 'POST', key: randomUUID() })).status, 404);
  const confirmed = await request(`/expenses/${id}/confirm`, { method: 'POST', key: randomUUID() });
  assert.equal(confirmed.status, 200);
  assert.equal(confirmed.body.confirmed, true);
  await request(`/expenses/${id}/confirm`, { method: 'POST', key: randomUUID() });
  assert.equal((await request('/ledger')).body.items.filter((row: any) => row.ref_id === id).length, 1);
});

test('manual expense payment respects locked periods and rejects OCR guesses and invalid methods', async () => {
  const household = 'locked-paid-expense';
  await lockPeriod(household, '2026-10-01', '2026-10-31');
  const post = (body: object) => request('/expenses', { method: 'POST', household, key: randomUUID(), body });
  for (const payment_method of ['CASH', 'BANK_TRANSFER'] as const) {
    const locked = await post({ ...expense, payment_method });
    assert.equal(locked.status, 409);
    assert.equal(locked.body.error.code, 'PERIOD_LOCKED');
  }
  for (const input of [{ payment_method: 'UNPAID' }, { payment_method: null }, { payment_method: 'CASH', source: 'OCR' }]) {
    assert.equal((await post({ ...expense, ...input })).status, 422);
  }
  assert.deepEqual((await request('/ledger', { household })).body.items, []);
});

test('rejects unsafe money, impossible dates, unknown fields and missing idempotency keys', async () => {
  for (const change of [{ amount_vnd: -1 }, { amount_vnd: 1.5 }, { amount_vnd: Number.MAX_SAFE_INTEGER + 1 }, { date: '2026-02-30' }, { household_id: 'house-b' }]) {
    const response = await request('/expenses', { method: 'POST', key: randomUUID(), body: { ...expense, ...change } });
    assert.equal(response.status, 422);
    assert.equal(response.body.error.code, 'VALIDATION_FAILED');
    assert.ok(response.body.error.trace_id);
  }
  assert.equal((await request('/expenses', { method: 'POST', body: expense })).status, 422);
  assert.equal((await request('/ledger?from=2026-10-31&to=2026-10-01')).status, 422);
  assert.equal((await request('/ledger?limit=201')).status, 422);
});

test('SQL-like filter and expense text stay data and cannot widen household scope', async () => {
  const household = 'sql-input-a';
  const injectionBook = "REVENUE' OR TRUE --";
  const filtered = await request(`/ledger?book=${encodeURIComponent(injectionBook)}`, { household });
  assert.equal(filtered.status, 200);
  assert.deepEqual(filtered.body.items, []);

  const category = "supplies'); DROP TABLE ledger_entry;--";
  const created = await request('/expenses', { household, method: 'POST', key: randomUUID(),
    body: { ...expense, category } });
  assert.equal(created.status, 201);
  assert.equal(created.body.category, category);
  const ownRows = await request('/ledger', { household });
  assert.equal(ownRows.body.items.length, 1);
  assert.equal(ownRows.body.items[0].category, category);
  assert.deepEqual((await request('/ledger', { household: 'sql-input-b' })).body.items, []);
  assert.equal((await database.query("SELECT to_regclass(current_schema() || '.ledger_entry') AS relation")).rows[0].relation, 'ledger_entry');
});

test('stable cursor pagination is scoped to household and filters', async () => {
  const first = await request('/ledger?limit=1');
  assert.equal(first.body.items.length, 1);
  assert.ok(first.body.next_cursor);
  const second = await request(`/ledger?limit=1&cursor=${first.body.next_cursor}`);
  assert.equal(second.status, 200);
  assert.notEqual(first.body.items[0].id, second.body.items[0].id);
  assert.deepEqual((await request('/ledger', { household: 'house-b' })).body.items, []);
  assert.equal((await request(`/ledger?cursor=${first.body.next_cursor}`, { household: 'house-b' })).status, 422);
});

test('Ledger filters by entry type and performs literal case-insensitive search with cursor scope', async () => {
  const household = 'ledger-search-house';
  const sales = app.get(LedgerService);
  for (const saleId of ['sale-alpha', 'sale-alpine']) await sales.recordSale(household, {
    sale_id: saleId, entry_date: '2026-10-20', amount_vnd: 100,
    sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 100 }],
  });
  await sales.createExpense(household, randomUUID(), { date: '2026-10-21', amount_vnd: 50, category: 'Office supplies' });

  const revenue = await request('/ledger?type=REVENUE&search=ALPHA', { household });
  assert.equal(revenue.status, 200); assert.equal(revenue.body.items.length, 1);
  assert.equal(revenue.body.items[0].ref_id, 'sale-alpha');
  const expense = await request('/ledger?type=EXPENSE&search=OFFICE', { household });
  assert.equal(expense.body.items.length, 1); assert.equal(expense.body.items[0].category, 'Office supplies');
  const cashPage = await request('/ledger?type=CASH&search=sale-al&limit=1', { household });
  assert.equal(cashPage.body.items.length, 1); assert.ok(cashPage.body.next_cursor);
  const nextCashPage = await request(`/ledger?type=CASH&search=sale-al&limit=1&cursor=${cashPage.body.next_cursor}`, { household });
  assert.equal(nextCashPage.body.items.length, 1); assert.equal(nextCashPage.body.next_cursor, null);
  assert.equal((await request(`/ledger?type=CASH&search=alpha&limit=1&cursor=${cashPage.body.next_cursor}`, { household })).status, 422);
  assert.equal((await request('/ledger?type=UNKNOWN', { household })).status, 422);
  assert.equal((await request(`/ledger?search=${'x'.repeat(201)}`, { household })).status, 422);
  assert.deepEqual((await request('/ledger?search=sale-alpha', { household: 'other-ledger-search-house' })).body.items, []);
});

test('accepted sale integration records original sale date and rejects changed retries', async () => {
  const service = app.get(LedgerService);
  const sale = { sale_id: 'sale-01', entry_date: '2026-10-20', amount_vnd: 90000, sector_code: 'GOODS_DISTRIBUTION',
    payments: [{ method: 'QR_TRANSFER' as const, amount_vnd: 90000 }] };
  assert.deepEqual(await service.recordSale('house-bank', sale), { duplicate: false });
  assert.deepEqual(await service.recordSale('house-bank', sale), { duplicate: true });
  await assert.rejects(() => service.recordSale('house-bank', { ...sale, sector_code: 'SERVICE' }));
  const rows = (await request('/ledger', { household: 'house-bank' })).body.items;
  assert.equal(rows.filter((r: any) => r.type === 'REVENUE').length, 1);
  assert.ok(rows.every((r: any) => r.entry_date === '2026-10-20'));
});

test('CSV parser preserves identical rows, handles BOM and quotes, rejects a bad row atomically', async () => {
  const rows = parseBankCsv('\uFEFFtxn_date,amount_vnd,description\r\n2026-10-20,90000,"paid, thanks"\r\n2026-10-20,90000,"paid, thanks"');
  assert.equal(rows.length, 2);
  assert.equal(rows[0].description, 'paid, thanks');
  assert.throws(() => parseBankCsv('txn_date,amount_vnd,description\n2026-02-30,90000,x'));
  assert.throws(() => parseBankCsv('txn_date,amount_vnd,description\n2026-10-20,1.5,x'));
  assert.throws(() => parseBankCsv('a,b,c\n2026-10-20,90000,x'));
});

test('CSV retries preserve identical rows and ambiguous statement rows require manual selection', async () => {
  const csv = 'txn_date,amount_vnd,description\n2026-10-20,90000,paid\n2026-10-20,90000,paid';
  const household = 'bank-competing-lines';
  const other = 'bank-single-line';
  for (const scope of [household, other]) {
    await app.get(LedgerService).recordSale(scope, { sale_id: 'csv-payment', entry_date: '2026-10-20', amount_vnd: 90000,
      sector_code: 'SERVICE', payments: [{ method: 'QR_TRANSFER', amount_vnd: 90000 }] });
  }
  const imported = await uploadCsv(csv, household);
  assert.equal(imported.status, 201);
  assert.deepEqual(imported.body, { imported: 2, auto_matched: 0, unmatched: 2 });
  assert.equal((await uploadCsv(csv, household)).body.imported, 0);
  assert.equal((await uploadCsv('txn_date,amount_vnd,description\n2026-10-20,90000,paid', other)).status, 201);
  const path = '/bank-statements/matches';
  const first = (await request(`${path}?limit=1`, { household })).body;
  assert.ok(first.next_cursor);
  const second = (await request(`${path}?limit=1&cursor=${encodeURIComponent(first.next_cursor)}`, { household })).body;
  const lines = [...first.items, ...second.items];
  assert.equal(lines.length, 2);
  assert.ok(lines.every(line => line.status === 'UNMATCHED' && line.suggested_ledger_id === null));
  const [bankEntry] = (await request('/ledger?type=BANK', { household })).body.items;
  const [otherEntry] = (await request('/ledger?type=BANK', { household: other })).body.items;
  assert.equal((await request(path, { household: other })).body.items[0].suggested_ledger_id, otherEntry.id);
  const input = { action: 'CONFIRM', ledger_id: bankEntry.id };
  const matched = await request(`/bank-statements/${lines[0].id}/match`, { method: 'POST', household, key: randomUUID(), body: input });
  assert.equal(matched.status, 200);
  assert.equal(matched.body.status, 'MATCHED');
  assert.ok((await request(path, { household })).body.items.every((line: any) => line.suggested_ledger_id === null));
  assert.equal((await request(`/bank-statements/${lines[1].id}/match`, { method: 'POST', household, key: randomUUID(), body: input })).status, 409);
  assert.equal((await request(`/bank-statements/${lines[0].id}/match`, { method: 'POST', household: 'house-b', key: randomUUID(), body: input })).status, 404);
});

test('CSV suggestions use explicit references without guessing from descriptions or adjacent dates', async () => {
  const household = 'csv-reference-evidence';
  const day = '2026-10-20';
  const ledger = app.get(LedgerService);
  const post = (sale_id: string, amount: number, cash = 0) => ledger.recordSale(household, {
    sale_id, entry_date: day, amount_vnd: amount + cash, sector_code: 'SERVICE',
    payments: [...(cash ? [{ method: 'CASH' as const, amount_vnd: cash }] : []),
      { method: 'QR_TRANSFER', amount_vnd: amount }],
  });
  const split = randomUUID(); const equal = randomUUID(); const refund = randomUUID(); const cancelled = randomUUID();
  await post(split, 900, 300);
  await post(equal, 900);
  await ledger.refundSale(household, { refund_id: refund, sale_id: split, entry_date: day, amount_vnd: 250,
    sector_amounts: [{ sector_code: 'SERVICE', amount_vnd: 250 }],
    payments: [{ method: 'QR_TRANSFER', amount_vnd: 250 }], reason: 'CSV refund regression' });
  await post(cancelled, 500);
  await ledger.reverseSale(household, cancelled, 'CSV reversal regression');
  const entries = (await request('/ledger?type=BANK', { household })).body.items;
  const payment = (ref: string, amount: number) => entries.find((entry: any) => entry.ref_id === ref && entry.amount_vnd === amount).id;
  const reversal = entries.find((entry: any) => entry.ref_type === 'SALE_REVERSAL');
  const late = randomUUID();
  for (const [ref, amount] of [[late, 620], [randomUUID(), 630], [randomUUID(), 640]] as const) await post(ref, amount);
  await post(randomUUID(), 700);
  await ledger.recordSale(household, { sale_id: randomUUID(), entry_date: '2026-10-22', amount_vnd: 700,
    sector_code: 'SERVICE', payments: [{ method: 'QR_TRANSFER', amount_vnd: 700 }] });
  await database.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
    VALUES ($1,$2,'BANK',$3,'BANK',710,'ADJUSTMENT',$4)`, [randomUUID(), household, day, randomUUID()]);
  const lateEntry = (await request('/ledger?type=BANK', { household })).body.items.find((entry: any) => entry.ref_id === late);
  const duplicate = randomUUID();
  await ledger.recordSale(household, { sale_id: duplicate, entry_date: day, amount_vnd: 1_600, sector_code: 'SERVICE',
    sector_amounts: [{ sector_code: 'SERVICE', amount_vnd: 1_600 }],
    payments: [{ method: 'CARD', amount_vnd: 800 }, { method: 'QR_TRANSFER', amount_vnd: 800 }] });
  const cases = [
    [day, 900, `CK cua hang REF:${split.toUpperCase()}`, payment(split, 900)],
    [day, 900, `CK cua hang REF:${equal}`, payment(equal, 900)],
    ['2026-10-21', -250, `Hoan tien REF:${refund}`, payment(refund, -250)],
    [day, -500, `Dao giao dich REF:${reversal.ref_id}`, reversal.id],
    ['2026-10-21', 620, 'CK cua hang TXN:78469', lateEntry.id],
    ['2026-10-21', 700, 'CK hai phieu cung so tien', null],
    ['2026-10-21', 710, 'CK khong co phieu ban', null],
    [day, 630, `CK cua hang REF:${randomUUID()}`, null],
    [day, 640, 'CK cua hang REF:broken', null],
    [day, 800, `Hai but toan cung tham chieu REF:${duplicate}`, null],
  ] as const;
  const csv = ['txn_date,amount_vnd,description', ...cases.map(row => row.slice(0, 3).join(','))].join('\n');
  assert.deepEqual((await uploadCsv(csv, household)).body, { imported: cases.length, auto_matched: 0, unmatched: cases.length });
  assert.equal((await uploadCsv(csv, household)).body.imported, 0);
  const result = await request('/bank-statements/matches', { household });
  assert.equal(result.status, 200);
  assert.deepEqual(new Map(result.body.items.map((line: any) => [line.description, line.suggested_ledger_id])),
    new Map(cases.map(([, , description, expected]) => [description, expected])));
});

test('10, 50 and 100 concurrent identical CSV imports persist one statement batch', async () => {
  const csv = 'txn_date,amount_vnd,description\n2026-10-20,90000,concurrent-import';
  for (const requestCount of [10, 50, 100]) {
    const household = `csv-import-race-${requestCount}`;
    const results = await Promise.all(Array.from({ length: requestCount }, () => uploadCsv(csv, household)));
    assert.ok(results.every(result => result.status === 201));
    assert.equal(results.reduce((count, result) => count + result.body.imported, 0), 1);
    assert.equal((await request('/bank-statements/matches', { household })).body.items.length, 1);
  }
});

test('CSV reconciliation can be confirmed, replayed, unmatched and matched again (TC-LED-004)', async () => {
  const household = 'qa-csv-roundtrip';
  const service: SalesLedgerPort = app.get(LedgerService);
  await service.recordSale(household, {
    sale_id: 'qa-csv-sale', entry_date: '2026-10-20', amount_vnd: 12345, sector_code: 'SERVICE',
    payments: [{ method: 'QR_TRANSFER', amount_vnd: 12345 }],
  });
  const csv = 'txn_date,amount_vnd,description\n2026-10-20,12345,QA roundtrip';
  assert.deepEqual((await uploadCsv(csv, household)).body, { imported: 1, auto_matched: 0, unmatched: 1 });
  assert.equal((await uploadCsv(csv, household)).body.imported, 0);
  const path = '/bank-statements/matches';
  const [line] = (await request(path, { household })).body.items;
  assert.ok(line.suggested_ledger_id);
  const matchPath = `/bank-statements/${line.id}/match`;
  const confirm = { action: 'CONFIRM', ledger_id: line.suggested_ledger_id };
  const confirmKey = randomUUID();
  const matched = await request(matchPath, { method: 'POST', household, key: confirmKey, body: confirm });
  assert.equal(matched.status, 200);
  assert.equal(matched.body.status, 'MATCHED');
  assert.deepEqual(await request(matchPath, { method: 'POST', household, key: confirmKey, body: confirm }), matched);
  assert.equal((await request(path + '?status=MATCHED', { household })).body.items[0].matched_ledger_id, confirm.ledger_id);
  const unmatch = { action: 'UNMATCH' };
  const unmatchKey = randomUUID();
  const result = await request(matchPath, { method: 'POST', household, key: unmatchKey, body: unmatch });
  assert.equal(result.status, 200);
  assert.equal(result.body.status, 'UNMATCHED');
  assert.equal(result.body.matched_ledger_id, null);
  assert.deepEqual(await request(matchPath, { method: 'POST', household, key: unmatchKey, body: unmatch }), result);
  assert.deepEqual((await request(path + '?status=MATCHED', { household })).body.items, []);
  const unmatched = (await request(path + '?status=UNMATCHED', { household })).body.items;
  assert.equal(unmatched.length, 1);
  assert.equal(unmatched[0].id, line.id);
  assert.equal(unmatched[0].suggested_ledger_id, confirm.ledger_id);
  assert.equal((await request(matchPath, { method: 'POST', household, key: randomUUID(), body: confirm })).body.status, 'MATCHED');
  assert.equal((await request('/ledger', { household })).body.items.length, 2);
});

test('confirmed tax period prevents new postings and OCR confirmation without partial writes', async () => {
  const created = await request('/expenses', { method: 'POST', key: randomUUID(), body: { ...expense, date: '2026-11-10', source: 'OCR' } });
  const paramId = randomUUID();
  await database.query("INSERT INTO tax_param_set (id,version,effective_from,status,approved_by,payload) VALUES ($1,'test-only','2026-01-01','APPROVED','test-reviewer','{}')", [paramId]);
  await database.query("INSERT INTO tax_period (id,household_id,label,start_date,end_date,status,param_set_id,vat_vnd,pit_vnd) VALUES ($1,'house-a','2026-11','2026-11-01','2026-11-30','CONFIRMED',$2,0,0)", [randomUUID(), paramId]);
  const denied = await request('/expenses', { method: 'POST', key: randomUUID(), body: { ...expense, date: '2026-11-11' } });
  assert.equal(denied.status, 409);
  assert.equal(denied.body.error.code, 'PERIOD_LOCKED');
  const confirm = await request(`/expenses/${created.body.id}/confirm`, { method: 'POST', key: randomUUID() });
  assert.equal(confirm.status, 409);
  const result = await database.query('SELECT confirmed FROM expense WHERE id=$1', [created.body.id]);
  assert.equal(result.rows[0].confirmed, false);
  assert.equal((await request('/ledger?from=2026-11-01&to=2026-11-30')).body.items.length, 0);
});

test('unverified repository tax parameters are not published as official', async () => {
  const response = await request('/tax/params?as_of=2026-10-31');
  assert.equal(response.status, 503);
  assert.equal((await request('/tax/params?as_of=2026-02-30')).status, 422);
});

test('10, 50 and 100 concurrent expense retries create exactly one expense and posting', async () => {
  for (const requestCount of [10, 50, 100]) {
    const key = randomUUID();
    const household = `house-concurrent-${requestCount}`;
    const results = await Promise.all(Array.from({ length: requestCount }, () => request('/expenses', {
      household, method: 'POST', key, body: expense,
    })));
    assert.ok(results.every(result => result.status === 201));
    assert.equal(new Set(results.map(result => result.body.id)).size, 1);
    assert.equal((await request('/ledger', { household })).body.items.length, 1);
  }
});

test('sale cancellation creates balancing entries exactly once without deleting originals', async () => {
  const service = app.get(LedgerService);
  assert.deepEqual(await service.reverseSale('house-bank', 'sale-01', 'Customer cancelled'), { duplicate: false });
  assert.deepEqual(await service.reverseSale('house-bank', 'sale-01', 'Customer cancelled'), { duplicate: true });
  const rows = (await request('/ledger', { household: 'house-bank' })).body.items;
  const revenues = rows.filter((row: any) => row.type === 'REVENUE');
  assert.equal(revenues.length, 2);
  assert.equal(revenues.reduce((sum: number, row: any) => sum + row.amount_vnd, 0), 0);
  assert.equal(rows.filter((row: any) => row.ref_type === 'SALE').length, 1);
  await assert.rejects(() => service.reverseSale('house-b', 'sale-01', 'Wrong household'));
});

test('10, 50 and 100 concurrent cancellation retries create one balanced reversal set', async () => {
  const service = app.get(LedgerService);
  for (const requestCount of [10, 50, 100]) {
    const household = `cancel-race-${requestCount}`;
    const saleId = `cancel-sale-${requestCount}`;
    await service.recordSale(household, { sale_id: saleId, entry_date: '2026-10-31', amount_vnd: 100,
      sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 60 }, { method: 'QR_TRANSFER', amount_vnd: 40 }] });
    const results = await Promise.all(Array.from({ length: requestCount }, () => service.reverseSale(household, saleId, 'Stress test retry')));
    assert.equal(results.filter(result => !result.duplicate).length, 1);
    const rows = (await request(`/ledger?limit=50`, { household })).body.items;
    const originals = rows.filter((row: any) => ['SALE', 'SALE_PAYMENT'].includes(row.ref_type) && row.ref_id === saleId);
    const originalIds = new Set(originals.map((row: any) => row.id));
    const reversals = rows.filter((row: any) => row.ref_type === 'SALE_REVERSAL' && originalIds.has(row.ref_id));
    assert.equal(originals.length, 3);
    assert.equal(reversals.length, 3);
    assert.equal([...originals, ...reversals].reduce((sum: number, row: any) => sum + row.amount_vnd, 0), 0);
  }
});

test('cancelling a split payment preserves originals and dates, and respects a confirmed period', async () => {
  const household = 'qa-cancel-split';
  const other = 'qa-cancel-split-other';
  const service = app.get(LedgerService);
  const sale: SalePosting = {
    sale_id: 'same-sale-id', entry_date: '2026-10-31', amount_vnd: 15000, sector_code: 'SERVICE',
    payments: [{ method: 'CASH', amount_vnd: 5000 }, { method: 'QR_TRANSFER', amount_vnd: 10000 }],
  };
  await service.recordSale(household, sale);
  await service.recordSale(other, sale);
  const read = async (id: string) => {
    const response = await request('/ledger', { household: id });
    assert.equal(response.status, 200);
    return response.body.items as { id: string; ref_id: string; ref_type: string; entry_date: string;
      book: string; type: string; amount_vnd: number }[];
  };
  const originals = await read(household);
  const otherOriginals = await read(other);
  assert.equal(originals.length, 3);
  assert.equal(otherOriginals.length, 3);

  assert.deepEqual(await service.reverseSale(household, sale.sale_id, 'Customer cancelled'), { duplicate: false });
  const afterCancellation = await read(household);
  assert.equal(afterCancellation.length, originals.length * 2);
  for (const original of originals) {
    assert.deepEqual(afterCancellation.find(row => row.id === original.id), original);
    const reversals = afterCancellation.filter(row => row.ref_type === 'SALE_REVERSAL' && row.ref_id === original.id);
    assert.equal(reversals.length, 1);
    const [reversal] = reversals;
    assert.deepEqual([reversal.entry_date, reversal.book, reversal.type, reversal.amount_vnd],
      [sale.entry_date, original.book, original.type, -original.amount_vnd]);
  }
  assert.deepEqual(await service.reverseSale(household, sale.sale_id, 'Customer cancelled'), { duplicate: true });
  assert.deepEqual(await read(household), afterCancellation);
  assert.deepEqual(await read(other), otherOriginals);

  await lockPeriod(other, sale.entry_date, sale.entry_date);
  await assert.rejects(() => service.reverseSale(other, sale.sale_id, 'Closed period'), {
    status: 409, response: { code: 'PERIOD_LOCKED', message: 'Tax period is locked' },
  });
  assert.deepEqual(await read(other), otherOriginals);
});

test('partial and full refund postings preserve original split-sale rows, update net totals, and stale tax snapshots', async () => {
  const household = 'refund-multiple';
  const ledger = app.get(LedgerService);
  const periods = app.get(TaxPeriodService);
  const periodId = randomUUID();
  await database.query("INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,$2,'refund-period','2026-11-01','2026-11-30')", [periodId, household]);
  const sale: SalePosting = { sale_id: 'split-sale', entry_date: '2026-11-10', amount_vnd: 1000,
    sector_code: 'SERVICE', sector_amounts: [{ sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 600 }, { sector_code: 'SERVICE', amount_vnd: 400 }],
    payments: [{ method: 'CASH', amount_vnd: 300 }, { method: 'QR_TRANSFER', amount_vnd: 700 }] };
  await ledger.recordSale(household, sale);
  const first: SaleRefundPosting = { refund_id: 'refund-one', sale_id: sale.sale_id, entry_date: '2026-11-20', amount_vnd: 200,
    sector_amounts: [{ sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 100 }, { sector_code: 'SERVICE', amount_vnd: 100 }],
    payments: [{ method: 'CASH', amount_vnd: 100 }, { method: 'QR_TRANSFER', amount_vnd: 100 }], reason: 'Partial return one' };
  await assert.rejects(() => ledger.refundSale('another-household', first), /Posted sale not found/);
  const originals = (await database.query('SELECT id,amount_vnd,book,type,ref_type,ref_id,category FROM ledger_entry WHERE household_id=$1 ORDER BY id', [household])).rows;
  const snapshot = await periods.prepareSnapshot(household, periodId);
  assert.deepEqual(await ledger.refundSale(household, first), { duplicate: false });
  assert.deepEqual(await ledger.refundSale(household, { ...first, sector_amounts: [...first.sector_amounts].reverse() }), { duplicate: true });
  await assert.rejects(() => ledger.refundSale(household, { ...first, reason: 'changed payload' }), /different input/);
  const second: SaleRefundPosting = { refund_id: 'refund-two', sale_id: sale.sale_id, entry_date: '2026-11-22', amount_vnd: 300,
    sector_amounts: [{ sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 100 }, { sector_code: 'SERVICE', amount_vnd: 200 }],
    payments: [{ method: 'CASH', amount_vnd: 50 }, { method: 'CARD', amount_vnd: 250 }], reason: 'Partial return two' };
  assert.deepEqual(await ledger.refundSale(household, second), { duplicate: false });
  assert.equal((await periods.readSnapshot(household, snapshot.id)).stale, true);
  const rows = (await database.query('SELECT id,amount_vnd,book,type,ref_type,ref_id,category FROM ledger_entry WHERE household_id=$1 ORDER BY id', [household])).rows;
  assert.equal(rows.filter(row => row.ref_type === 'SALE' || row.ref_type.startsWith('SALE_SECTOR:')).length, 2);
  assert.equal(rows.filter(row => row.ref_type === 'SALE_PAYMENT').length, 2);
  assert.equal(rows.filter(row => row.ref_type.startsWith('SALE_REFUND_SECTOR:')).length, 4);
  assert.equal(rows.filter(row => row.ref_type === 'SALE_REFUND_PAYMENT').length, 4);
  assert.equal(rows.filter(row => row.type === 'REVENUE').reduce((sum, row) => sum + Number(row.amount_vnd), 0), 500);
  assert.equal(rows.filter(row => row.type === 'CASH').reduce((sum, row) => sum + Number(row.amount_vnd), 0), 150);
  assert.equal(rows.filter(row => row.type === 'BANK').reduce((sum, row) => sum + Number(row.amount_vnd), 0), 350);
  await assert.rejects(() => ledger.refundSale(household, { ...second, refund_id: 'refund-over-sector', amount_vnd: 401,
    sector_amounts: [{ sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 401 }], payments: [{ method: 'CASH', amount_vnd: 401 }] }), /exceeds remaining/);
  assert.deepEqual((await database.query('SELECT id,amount_vnd,book,type,ref_type,ref_id,category FROM ledger_entry WHERE household_id=$1 ORDER BY id', [household])).rows, rows);

  assert.deepEqual(await ledger.reverseSale(household, sale.sale_id, 'Cancel remaining balance'), { duplicate: false });
  const afterCancel = (await database.query('SELECT id,amount_vnd,book,type,ref_type,ref_id,category FROM ledger_entry WHERE household_id=$1 ORDER BY id', [household])).rows;
  assert.deepEqual(afterCancel.filter(row => originals.some(original => original.id === row.id)), originals);
  assert.equal(afterCancel.filter(row => row.type === 'REVENUE').reduce((sum, row) => sum + Number(row.amount_vnd), 0), 0);
  assert.equal(afterCancel.filter(row => row.type === 'CASH').reduce((sum, row) => sum + Number(row.amount_vnd), 0), 0);
  assert.equal(afterCancel.filter(row => row.type === 'BANK').reduce((sum, row) => sum + Number(row.amount_vnd), 0), 0);
});

test('retrying cancellation after one original row was fully refunded does not duplicate remaining reversals', async () => {
  const household = 'refund-reversal-retry';
  const ledger = app.get(LedgerService);
  await ledger.recordSale(household, { sale_id: 'partially-returned-sale', entry_date: '2026-11-10', amount_vnd: 200,
    sector_code: 'GOODS_DISTRIBUTION',
    sector_amounts: [{ sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 100 }, { sector_code: 'SERVICE', amount_vnd: 100 }],
    payments: [{ method: 'CASH', amount_vnd: 100 }, { method: 'QR_TRANSFER', amount_vnd: 100 }] });
  const firstOriginal = (await database.query('SELECT book,category FROM ledger_entry WHERE household_id=$1 AND ref_id=$2 AND ref_type LIKE \'SALE%\' ORDER BY id LIMIT 1', [household, 'partially-returned-sale'])).rows[0];
  const sector = firstOriginal.book === 'REVENUE' ? firstOriginal.category : 'GOODS_DISTRIBUTION';
  const paymentMethod = firstOriginal.book === 'CASH' ? 'CASH' : 'QR_TRANSFER';
  await ledger.refundSale(household, { refund_id: 'refund-first-original', sale_id: 'partially-returned-sale', entry_date: '2026-11-12', amount_vnd: 100,
    sector_amounts: [{ sector_code: sector, amount_vnd: 100 }],
    payments: [{ method: paymentMethod, amount_vnd: 100 }], reason: 'Return fully covers first original row' });

  assert.deepEqual(await ledger.reverseSale(household, 'partially-returned-sale', 'Cancel remainder'), { duplicate: false });
  const firstReversalCount = (await database.query("SELECT COUNT(*)::int AS count FROM ledger_entry WHERE household_id=$1 AND ref_type='SALE_REVERSAL'", [household])).rows[0].count;
  assert.ok(firstReversalCount > 0);
  assert.deepEqual(await ledger.reverseSale(household, 'partially-returned-sale', 'Cancel remainder'), { duplicate: true });
  const retryReversalCount = (await database.query("SELECT COUNT(*)::int AS count FROM ledger_entry WHERE household_id=$1 AND ref_type='SALE_REVERSAL'", [household])).rows[0].count;
  assert.equal(retryReversalCount, firstReversalCount);
});

test('refund supports one-request full return, rejects payout over original method, and serializes concurrent refunds', async () => {
  const ledger = app.get(LedgerService);
  const fullHousehold = 'refund-full';
  await ledger.recordSale(fullHousehold, { sale_id: 'full-sale', entry_date: '2026-11-10', amount_vnd: 120,
    sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 50 }, { method: 'QR_TRANSFER', amount_vnd: 70 }] });
  const full: SaleRefundPosting = { refund_id: 'full-return', sale_id: 'full-sale', entry_date: '2026-11-11', amount_vnd: 120,
    sector_amounts: [{ sector_code: 'SERVICE', amount_vnd: 120 }],
    payments: [{ method: 'CASH', amount_vnd: 50 }, { method: 'QR_TRANSFER', amount_vnd: 70 }], reason: 'Full return' };
  assert.deepEqual(await ledger.refundSale(fullHousehold, full), { duplicate: false });
  assert.deepEqual(await ledger.refundSale(fullHousehold, full), { duplicate: true });
  assert.deepEqual(await ledger.reverseSale(fullHousehold, 'full-sale', 'cancel already fully refunded'), { duplicate: true });
  const fullTotals = await app.get(LedgerSummaryService).range(fullHousehold, { from: '2026-11-10', to: '2026-11-11' });
  assert.equal(fullTotals.revenue_vnd, 0);

  const raceHousehold = 'refund-race';
  await ledger.recordSale(raceHousehold, { sale_id: 'race-sale', entry_date: '2026-11-10', amount_vnd: 500,
    sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 250 }, { method: 'QR_TRANSFER', amount_vnd: 250 }] });
  const request = (refund_id: string): SaleRefundPosting => ({ refund_id, sale_id: 'race-sale', entry_date: '2026-11-12', amount_vnd: 300,
    sector_amounts: [{ sector_code: 'SERVICE', amount_vnd: 300 }],
    payments: [{ method: 'CASH', amount_vnd: 150 }, { method: 'QR_TRANSFER', amount_vnd: 150 }], reason: 'Concurrent return' });
  const outcomes = await Promise.allSettled([ledger.refundSale(raceHousehold, request('race-refund-a')),
    ledger.refundSale(raceHousehold, request('race-refund-b'))]);
  assert.equal(outcomes.filter(value => value.status === 'fulfilled').length, 1);
  assert.equal(outcomes.filter(value => value.status === 'rejected').length, 1);
  assert.equal((await app.get(LedgerSummaryService).range(raceHousehold, { from: '2026-11-10', to: '2026-11-12' })).revenue_vnd, 200);
  await assert.rejects(() => ledger.refundSale(raceHousehold, { ...request('payout-too-large'), amount_vnd: 200,
    sector_amounts: [{ sector_code: 'SERVICE', amount_vnd: 200 }], payments: [{ method: 'CASH', amount_vnd: 200 }] }), /exceeds remaining CASH payment amount/);
});

test('locked refund period and transaction failure leave refund and Ledger unchanged', async () => {
  const household = 'refund-locked-rollback';
  const ledger = app.get(LedgerService);
  const sale: SalePosting = { sale_id: 'refund-sale', entry_date: '2026-11-10', amount_vnd: 100,
    sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 100 }] };
  await ledger.recordSale(household, sale);
  const refund: SaleRefundPosting = { refund_id: 'locked-refund', sale_id: sale.sale_id, entry_date: '2026-11-20', amount_vnd: 25,
    sector_amounts: [{ sector_code: 'SERVICE', amount_vnd: 25 }], payments: [{ method: 'CASH', amount_vnd: 25 }], reason: 'Locked-period test' };
  await lockPeriod(household, '2026-11-01', '2026-11-30');
  await assert.rejects(() => ledger.refundSale(household, refund), { status: 409, response: { code: 'PERIOD_LOCKED', message: 'Tax period is locked' } });
  const before = (await database.query('SELECT id,amount_vnd,ref_type,ref_id FROM ledger_entry WHERE household_id=$1 ORDER BY id', [household])).rows;
  await assert.rejects(() => database.transaction(async client => {
    await ledger.refundSale(household, { ...refund, refund_id: 'rollback-refund', entry_date: '2026-12-01' }, client);
    throw new Error('refund caller rollback');
  }), /refund caller rollback/);
  assert.deepEqual((await database.query('SELECT refund_id FROM ledger_sale_refund WHERE household_id=$1', [household])).rows, []);
  assert.deepEqual((await database.query('SELECT id,amount_vnd,ref_type,ref_id FROM ledger_entry WHERE household_id=$1 ORDER BY id', [household])).rows, before);
});

test('Sales adapter can participate in caller transaction and roll back all ledger entries', async () => {
  const service = app.get(LedgerService);
  const input = { sale_id: 'transaction-sale', entry_date: '2026-10-31', amount_vnd: 100,
    sector_code: 'SERVICE', payments: [{ method: 'CASH' as const, amount_vnd: 100 }] };
  await assert.rejects(() => database.transaction(async client => {
    await service.recordSale('atomic-house', input, client);
    throw new Error('Simulated Sales persistence failure');
  }), /Simulated/);
  assert.deepEqual((await request('/ledger', { household: 'atomic-house' })).body.items, []);
  await database.transaction(async client => {
    await service.recordSale('atomic-house', input, client);
    await service.reverseSale('atomic-house', input.sale_id, 'Cancelled in same transaction', client);
  });
  const entries = (await request('/ledger', { household: 'atomic-house' })).body.items;
  assert.equal(entries.length, 4);
  assert.equal(entries.reduce((sum: number, row: any) => sum + row.amount_vnd, 0), 0);
});

test('replacement cannot unlink a bank entry in a confirmed period', async () => {
  const household = 'locked-match';
  const service: SalesLedgerPort = app.get(LedgerService);
  for (const day of ['2026-10-20', '2026-11-20']) await service.recordSale(household, {
    sale_id: `sale-${day}`, entry_date: day, amount_vnd: 100, sector_code: 'SERVICE',
    payments: [{ method: 'QR_TRANSFER', amount_vnd: 100 }],
  });
  await uploadCsv('txn_date,amount_vnd,description\n2026-11-20,100,paid', household);
  const entries = (await request('/ledger', { household })).body.items;
  const oldId = entries.find((r: any) => r.type === 'BANK' && r.entry_date === '2026-10-20').id;
  const newId = entries.find((r: any) => r.type === 'BANK' && r.entry_date === '2026-11-20').id;
  const line = (await request('/bank-statements/matches', { household })).body.items[0];
  assert.equal((await request(`/bank-statements/${line.id}/match`, { household, method: 'POST', key: randomUUID(),
    body: { action: 'CONFIRM', ledger_id: oldId } })).status, 200);
  await lockPeriod(household, '2026-10-01', '2026-10-31');
  for (const body of [{ action: 'CONFIRM', ledger_id: newId }, { action: 'UNMATCH' }]) {
    const rejected = await request(`/bank-statements/${line.id}/match`, { household, method: 'POST', key: randomUUID(), body });
    assert.equal(rejected.status, 409);
    assert.equal(rejected.body.error.code, 'PERIOD_LOCKED');
    assert.equal((await request('/bank-statements/matches', { household })).body.items[0].matched_ledger_id, oldId);
  }
  await assert.rejects(() => service.reverseSale(household, 'sale-2026-10-20', 'Cancelled'), /locked/);
  assert.equal((await request('/ledger', { household })).body.items.length, 4);
});

test('locked bank statement date rejects confirm and unmatch without changing the original match (TC-TAX-008)', async () => {
  const household = 'qa-locked-bank-date';
  const service: SalesLedgerPort = app.get(LedgerService);
  await service.recordSale(household, {
    sale_id: 'open-period-sale', entry_date: '2026-11-20', amount_vnd: 12345, sector_code: 'SERVICE',
    payments: [{ method: 'QR_TRANSFER', amount_vnd: 12345 }],
  });
  const ledgerBefore = (await request('/ledger', { household })).body.items;
  const bankId = ledgerBefore.find((row: any) => row.type === 'BANK').id;
  const csv = 'txn_date,amount_vnd,description\n2026-10-20,12345,first\n2026-10-21,12345,second';
  assert.equal((await uploadCsv(csv, household)).body.imported, 2);
  const [first, second] = (await request('/bank-statements/matches', { household })).body.items;
  const confirm = { action: 'CONFIRM', ledger_id: bankId };
  assert.equal((await request(`/bank-statements/${first.id}/match`, {
    method: 'POST', household, key: randomUUID(), body: confirm,
  })).body.status, 'MATCHED');
  await lockPeriod(household, '2026-10-20', '2026-10-21');
  const before = (await request('/bank-statements/matches', { household })).body.items;
  for (const [id, body] of [[first.id, { action: 'UNMATCH' }], [second.id, confirm]]) {
    const key = randomUUID();
    const denied = await request(`/bank-statements/${id}/match`, { method: 'POST', household, key, body });
    assert.equal(denied.status, 409);
    assert.equal(denied.body.error.code, 'PERIOD_LOCKED');
    assert.deepEqual((await database.query('SELECT key FROM ledger_idempotency WHERE household_id=$1 AND key=$2', [household, key])).rows, []);
  }
  assert.deepEqual((await request('/bank-statements/matches', { household })).body.items, before);
  assert.deepEqual((await request('/ledger', { household })).body.items, ledgerBefore);
});

test('Sales port validates input and serializes 10, 50 and 100 concurrent revenue retries', async () => {
  const service: SalesLedgerPort = app.get(LedgerService);
  const input: SalePosting = { sale_id: 'concurrent-sale', entry_date: '2026-10-31', amount_vnd: 100,
    sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 100 }] };
  for (const change of [{ payments: undefined }, { payments: null }, { payments: {} }, { payments: [null] },
    { payments: [], amount_vnd: 0 }, { sale_id: 123 }, { amount_vnd: 101 }]) {
    await assert.rejects(() => service.recordSale('sales-port', { ...input, ...change } as SalePosting),
      (error: any) => error.getStatus?.() === 422);
  }
  assert.deepEqual((await request('/ledger', { household: 'sales-port' })).body.items, []);
  for (const sector_code of ['GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER']) {
    const household = `industry-${sector_code.toLowerCase()}`;
    const posted = await service.recordSale(household, { ...input, sale_id: `industry-${sector_code}`, sector_code });
    assert.equal(posted.duplicate, false, sector_code);
    const rows = (await request('/ledger', { household })).body.items;
    assert.equal(rows.find((row: any) => row.type === 'REVENUE')?.category, sector_code, sector_code);
  }
  for (const requestCount of [10, 50, 100]) {
    const household = `sales-port-${requestCount}`;
    const sale = { ...input, sale_id: `concurrent-sale-${requestCount}` };
    const results = await Promise.all(Array.from({ length: requestCount }, () => service.recordSale(household, sale)));
    assert.equal(results.filter(result => !result.duplicate).length, 1);
    assert.equal((await request('/ledger', { household })).body.items.length, 2);
  }
  await assert.rejects(() => service.reverseSale('sales-port', input.sale_id, 123 as unknown as string),
    (error: any) => error.getStatus?.() === 422);
});

test('Sales posting preserves a multi-sector breakdown and reverses each sector row', async () => {
  const service = app.get(LedgerService);
  const posting: SalePosting = {
    sale_id: 'multi-sector-sale', entry_date: '2026-12-01', amount_vnd: 299,
    sector_code: 'GOODS_DISTRIBUTION',
    sector_amounts: [
      { sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 200 },
      { sector_code: 'SERVICE', amount_vnd: 99 },
    ],
    payments: [{ method: 'CASH', amount_vnd: 99 }, { method: 'QR_TRANSFER', amount_vnd: 100 }, { method: 'CARD', amount_vnd: 100 }],
  };
  const attempts = await Promise.all([service.recordSale('multi-sector', posting), service.recordSale('multi-sector', posting)]);
  assert.equal(attempts.filter(result => !result.duplicate).length, 1);
  assert.deepEqual(await service.recordSale('multi-sector', posting), { duplicate: true });
  const legacy = { ...posting, sector_amounts: undefined };
  await assert.rejects(() => service.recordSale('multi-sector', legacy), /different data/);
  await service.recordSale('legacy-first', legacy);
  await assert.rejects(() => service.recordSale('legacy-first', posting), /different data/);
  const revenue = (await database.query("SELECT category,amount_vnd::float8 FROM ledger_entry WHERE household_id=$1 AND ref_type LIKE 'SALE_SECTOR:%' ORDER BY category", ['multi-sector'])).rows;
  assert.deepEqual(revenue.map((row: any) => [row.category, row.amount_vnd]), [
    ['GOODS_DISTRIBUTION', 200], ['SERVICE', 99],
  ]);
  const period = randomUUID();
  await database.query("INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,'multi-sector','Dec','2026-12-01','2026-12-31')", [period]);
  const tax = app.get(TaxPeriodService);
  const snapshot = await tax.prepareSnapshot('multi-sector', period);
  assert.equal(snapshot.totals.revenue_vnd, 299);
  assert.equal((await tax.readSnapshot('multi-sector', snapshot.id)).stale, false);
  const reversals = await Promise.all([
    service.reverseSale('multi-sector', posting.sale_id, 'test reversal'),
    service.reverseSale('multi-sector', posting.sale_id, 'test reversal'),
  ]);
  assert.equal(reversals.filter(result => !result.duplicate).length, 1);
  assert.equal((await tax.readSnapshot('multi-sector', snapshot.id)).stale, true);
  assert.equal((await tax.prepareSnapshot('multi-sector', period)).totals.revenue_vnd, 0);
  const reversedPayments = await database.query(`SELECT o.type, o.amount_vnd::float8 AS original, r.amount_vnd::float8 AS reversed
    FROM ledger_entry o JOIN ledger_entry r ON r.household_id=o.household_id AND r.ref_type='SALE_REVERSAL' AND r.ref_id=o.id::text
    WHERE o.household_id=$1 AND o.ref_id=$2 AND o.type IN ('CASH','BANK') ORDER BY o.type, o.ref_type`, ['multi-sector', posting.sale_id]);
  assert.deepEqual(reversedPayments.rows, [
    { type: 'BANK', original: 100, reversed: -100 }, { type: 'BANK', original: 100, reversed: -100 },
    { type: 'CASH', original: 99, reversed: -99 },
  ]);
  const totals = await database.query(`SELECT COALESCE(sum(amount_vnd),0)::float8 AS total FROM ledger_entry
    WHERE household_id=$1 AND book='REVENUE' AND
      (id IN (SELECT id FROM ledger_entry WHERE household_id=$1 AND ref_id=$2 AND ref_type LIKE 'SALE_SECTOR:%')
       OR ref_id IN (SELECT id::text FROM ledger_entry WHERE household_id=$1 AND ref_id=$2 AND ref_type LIKE 'SALE_SECTOR:%'))`, ['multi-sector', posting.sale_id]);
  assert.equal(totals.rows[0].total, 0);
});

test('HTTP CSV rejects invalid rows and upload limits without partial import', async () => {
  const household = 'invalid-csv';
  const header = 'txn_date,amount_vnd,description\n';
  for (const csv of [header + '2026-10-30,10,ok\n2026-02-30,10,bad',
    header + '2026-10-30,9007199254740992,unsafe', header,
    header + '2026-10-30,1,x\n'.repeat(5001), header + 'x'.repeat(1024 * 1024)]) {
    const response = await uploadCsv(csv, household);
    assert.equal(response.status, 422);
    assert.equal(response.body.error.code, 'VALIDATION_FAILED');
  }
  assert.throws(() => parseBankCsv(header + 'x'.repeat(1024 * 1024)), /Invalid input/);
  assert.deepEqual((await request('/bank-statements/matches', { household })).body.items, []);
});

test('10, 50 and 100 concurrent confirmations with distinct keys produce one OCR posting', async () => {
  for (const requestCount of [10, 50, 100]) {
    const household = `concurrent-ocr-${requestCount}`;
    const created = await request('/expenses', { household, method: 'POST', key: randomUUID(), body: { ...expense, source: 'OCR' } });
    const results = await Promise.all(Array.from({ length: requestCount }, () => request(`/expenses/${created.body.id}/confirm`, {
      household, method: 'POST', key: randomUUID(),
    })));
    assert.ok(results.every(result => result.status === 200 && result.body.confirmed));
    assert.equal((await request('/ledger', { household })).body.items.length, 1);
  }
});

test('concurrent bank matches allow only one line per ledger entry', async () => {
  const household = 'race-bank';
  await app.get(LedgerService).recordSale(household, { sale_id: 'race', entry_date: '2026-10-31', amount_vnd: 10,
    sector_code: 'SERVICE', payments: [{ method: 'QR_TRANSFER', amount_vnd: 10 }] });
  await uploadCsv('txn_date,amount_vnd,description\n2026-10-31,10,a\n2026-10-31,10,b', household);
  const lines = (await request('/bank-statements/matches', { household })).body.items;
  const [{ id: ledgerId }] = (await request('/ledger?type=BANK', { household })).body.items;
  const results = await Promise.all(lines.map((line: any) => request(`/bank-statements/${line.id}/match`, {
    household, method: 'POST', key: randomUUID(), body: { action: 'CONFIRM', ledger_id: ledgerId },
  })));
  assert.deepEqual(results.map(result => result.status).sort(), [200,409]);
});

test('10, 50 and 100 concurrent bank matches cannot claim one ledger entry more than once', async () => {
  for (const requestCount of [10, 50, 100]) {
    const household = `race-bank-${requestCount}`;
    const day = '2026-10-31';
    const amount = 10_000 + requestCount;
    await app.get(LedgerService).recordSale(household, { sale_id: `sale-${requestCount}`, entry_date: day,
      amount_vnd: amount, sector_code: 'SERVICE', payments: [{ method: 'QR_TRANSFER', amount_vnd: amount }] });
    const rows = Array.from({ length: requestCount }, (_, index) => `${day},${amount},line-${index}`);
    assert.equal((await uploadCsv(`txn_date,amount_vnd,description\n${rows.join('\n')}`, household)).body.imported, requestCount);
    const lines = (await request('/bank-statements/matches?limit=200', { household })).body.items;
    assert.equal(lines.length, requestCount);
    const [{ id: ledgerId }] = (await request('/ledger?type=BANK', { household })).body.items;
    const results = await Promise.all(lines.map((line: any) => request(`/bank-statements/${line.id}/match`, {
      household, method: 'POST', key: randomUUID(), body: { action: 'CONFIRM', ledger_id: ledgerId },
    })));
    assert.equal(results.filter(result => result.status === 200).length, 1);
    assert.equal(results.filter(result => result.status === 409).length, requestCount - 1);
    assert.equal((await request('/bank-statements/matches?status=MATCHED&limit=200', { household })).body.items.length, 1);
  }
});

test('JWT rejects wrong issuer, audience, signing secret, missing expiry and household', async () => {
  for (const [claims, key, options] of [
    [{ household_id: 'house-a', role: 'OWNER' }, secret, { issuer: 'wrong', audience: 'taxbook-pos-api', expiresIn: 60 }],
    [{ household_id: 'house-a', role: 'OWNER' }, secret, { issuer: 'taxbook-pos', audience: 'wrong', expiresIn: 60 }],
    [{ household_id: 'house-a', role: 'OWNER' }, 'different-secret', { issuer: 'taxbook-pos', audience: 'taxbook-pos-api', expiresIn: 60 }],
    [{ household_id: 'house-a', role: 'OWNER' }, secret, { issuer: 'taxbook-pos', audience: 'taxbook-pos-api' }],
    [{ role: 'OWNER' }, secret, { issuer: 'taxbook-pos', audience: 'taxbook-pos-api', expiresIn: 60 }],
  ] as const) {
    assert.equal((await request('/ledger', { auth: sign(claims, key, options) })).status, 401);
  }
});

test('database errors return a sanitized envelope without exposing internal SQL', async () => {
  const query = mock.method(database, 'query', async () => { throw new Error('private-db-host SELECT private_data'); });
  const log = mock.method(console, 'error', () => {});
  try {
    const response = await request('/ledger');
    assert.equal(response.status, 500);
    assert.equal(response.body.error.message, 'Service unavailable');
    assert.ok(response.body.error.trace_id);
    assert.doesNotMatch(JSON.stringify(response.body), /private/);
  } finally { query.mock.restore(); log.mock.restore(); }
});

test('database write failure rolls back expense, posting and idempotency so retry succeeds', async () => {
  const household = 'failed-expense';
  const key = randomUUID();
  const originalTransaction = database.transaction.bind(database);
  const transaction = mock.method(database, 'transaction', async (work: (client: SqlClient) => Promise<any>) =>
    originalTransaction(client => work({ query: async (sql, values) => {
      if (sql.includes('INSERT INTO ledger_entry')) throw new Error('Simulated ledger write failure');
      return client.query(sql, values);
    } })));
  const log = mock.method(console, 'error', () => {});
  try {
    assert.equal((await request('/expenses', { household, key, method: 'POST', body: expense })).status, 500);
  } finally { transaction.mock.restore(); log.mock.restore(); }
  for (const table of ['expense', 'ledger_entry', 'ledger_idempotency']) {
    assert.equal((await database.query(`SELECT count(*)::int AS count FROM ${table} WHERE household_id=$1`, [household])).rows[0].count, 0);
  }
  assert.equal((await request('/expenses', { household, key, method: 'POST', body: expense })).status, 201);
  assert.equal((await request('/ledger', { household })).body.items.length, 1);
});

test('payment posting failure rolls back an otherwise valid expense and its idempotency key', async () => {
  const household = 'failed-expense-settlement';
  const key = randomUUID();
  const post = () => request('/expenses', { household, key, method: 'POST', body: { ...expense, payment_method: 'BANK_TRANSFER' } });
  const originalTransaction = database.transaction.bind(database);
  const transaction = mock.method(database, 'transaction', async (work: (client: SqlClient) => Promise<unknown>) =>
    originalTransaction(client => work({ query: async (sql, values) => {
      if (sql.includes('INSERT INTO ledger_entry') && sql.includes("'EXPENSE_PAYMENT'")) {
        // Fail in PostgreSQL after the expense entry has already been inserted.
        return client.query('SELECT 1 / 0');
      }
      return client.query(sql, values);
    } })));
  const log = mock.method(console, 'error', () => {});
  try { assert.equal((await post()).status, 500); }
  finally { transaction.mock.restore(); log.mock.restore(); }
  assert.deepEqual((await request('/ledger', { household })).body.items, []);
  for (const table of ['expense', 'ledger_idempotency']) {
    assert.equal((await database.query(`SELECT count(*)::int AS count FROM ${table} WHERE household_id=$1`, [household])).rows[0].count, 0);
  }
  const retried = await post();
  assert.equal(retried.status, 201);
  assert.equal(retried.body.payment_method, 'BANK_TRANSFER');
  assert.equal((await request('/ledger', { household })).body.items.length, 2);
});

test('failed rollback discards the connection and preserves the original database error', async () => {
  const original = new Error('original query failure');
  let discarded: boolean | undefined;
  const connect = mock.method(Pool.prototype, 'connect', async () => ({
    query: async (sql: string) => { if (sql === 'ROLLBACK') throw new Error('connection lost'); },
    release: (discard: boolean) => { discarded = discard; },
  }) as any);
  const db = new Database();
  try {
    await assert.rejects(() => db.transaction(async () => { throw original; }), error => error === original);
    assert.equal(discarded, true);
  } finally { connect.mock.restore(); await db.onModuleDestroy(); }
});

test('ledger summary counts only posted revenue/expenses, reversals and inclusive UTC date boundaries', async () => {
  const household = 'summary-house';
  const sales = app.get(LedgerService);
  const summary = app.get(LedgerSummaryService);
  for (const [day, amount] of [['2026-10-31',100],['2026-11-01',200],['2026-11-30',300],['2026-12-01',400]] as const) {
    await sales.recordSale(household, { sale_id: day, entry_date: day, amount_vnd: amount,
      sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: amount }] });
  }
  await sales.reverseSale(household, '2026-11-01', 'Cancelled');
  await sales.createExpense(household, randomUUID(), { ...expense, date: '2026-11-01', amount_vnd: 10 });
  const draft = await sales.createExpense(household, randomUUID(), { ...expense, date: '2026-11-30', amount_vnd: 20, source: 'OCR' });
  const range = { from: '2026-11-01', to: '2026-11-30' };
  assert.deepEqual(await summary.range(household, range), { revenue_vnd: 300, expense_vnd: 10, entry_count: 4 });
  await sales.confirmExpense(household, draft.id, randomUUID());
  assert.deepEqual(await summary.range(household, range), { revenue_vnd: 300, expense_vnd: 30, entry_count: 5 });
  assert.deepEqual(await summary.range('other-summary-house', range), { revenue_vnd: 0, expense_vnd: 0, entry_count: 0 });
  assert.deepEqual(await summary.range(household, { from: '2027-01-01', to: '2027-01-31' }), { revenue_vnd: 0, expense_vnd: 0, entry_count: 0 });
  const first = await summary.buckets(household, range, { by: 'DAY', limit: 1 });
  assert.deepEqual(first.items[0], { bucket: '2026-11-01', revenue_vnd: 0, expense_vnd: 10, entry_count: 3 });
  const second = await summary.buckets(household, range, { by: 'DAY', limit: 1, cursor: first.next_cursor! });
  assert.equal(second.items[0].bucket, '2026-11-30');
  assert.equal(second.next_cursor, null);
  await assert.rejects(() => summary.buckets('other-summary-house', range, { by: 'DAY', cursor: first.next_cursor! }));
  const months = await summary.buckets(household, { from: '2026-10-01', to: '2026-12-31' }, { by: 'MONTH' });
  assert.deepEqual(months.items.map(r => [r.bucket,r.revenue_vnd,r.expense_vnd]), [['2026-10',100,0],['2026-11',300,30],['2026-12',400,0]]);
  await assert.rejects(() => summary.range(household, { from: '2026-02-30', to: '2026-11-30' }));
  await assert.rejects(() => summary.range(household, { from: '2026-12-01', to: '2026-11-30' }));
  await assert.rejects(() => summary.buckets(household, range, { by: 'DAY', limit: 201 }));
});

test('aggregate overflow is rejected exactly instead of rounding VND', async () => {
  const sales = app.get(LedgerService);
  for (const id of ['a','b']) await sales.recordSale('overflow-summary', {
    sale_id: id, entry_date: '2026-11-01', amount_vnd: Number.MAX_SAFE_INTEGER,
    sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: Number.MAX_SAFE_INTEGER }],
  });
  await assert.rejects(() => app.get(LedgerSummaryService).range('overflow-summary', { from: '2026-11-01', to: '2026-11-01' }),
    (error: any) => error.getStatus?.() === 422);
  const periodId = randomUUID();
  await database.query("INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,'overflow-summary','Nov','2026-11-01','2026-11-30')",[periodId]);
  await assert.rejects(() => app.get(TaxPeriodService).prepareSnapshot('overflow-summary',periodId), (e: any) => e.getStatus?.() === 422);
  assert.equal((await database.query("SELECT id FROM tax_draft_snapshot WHERE household_id='overflow-summary'")).rows.length,0);
});

test('draft period snapshot is scoped, deterministic, non-official and refuses confirmed rebuild', async () => {
  const service = app.get(TaxPeriodService);
  const id = randomUUID();
  await database.query("INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,'summary-house','Nov','2026-11-01','2026-11-30')", [id]);
  const snapshot = await service.prepareSnapshot('summary-house', id);
  assert.equal(snapshot.status, 'DRAFT');
  assert.equal(snapshot.official, false);
  assert.equal(snapshot.tax_result, null);
  assert.equal(snapshot.param_version, null);
  assert.equal(snapshot.totals.revenue_vnd, 300);
  assert.equal(snapshot.totals.expense_vnd, 30);
  assert.equal(snapshot.digest, (await service.prepareSnapshot('summary-house', id)).digest);
  const config = JSON.parse(await readFile(resolve('../config/tax/tax-params.v0.json'), 'utf8'));
  const paramId = randomUUID();
  await database.query(`INSERT INTO tax_param_set (id,version,effective_from,status,payload)
    VALUES ($1,$2,$3,'DRAFT_UNVERIFIED',$4)`, [paramId, config.version, config.effective_from, JSON.stringify(config)]);
  await database.query('UPDATE tax_period SET param_set_id=$1 WHERE id=$2', [paramId,id]);
  const withParams = await service.prepareSnapshot('summary-house', id);
  assert.equal(withParams.param_version, config.version);
  assert.equal(withParams.param_status, 'DRAFT_UNVERIFIED');
  assert.equal(withParams.official, false);
  assert.equal(withParams.tax_result, null);
  await assert.rejects(() => service.prepareSnapshot('another-house', id), (e: any) => e.getStatus?.() === 404);
  await assert.rejects(() => service.prepareSnapshot('summary-house', 'invalid'), (e: any) => e.getStatus?.() === 422);
  // There is no approved tax policy; official HTTP calculate/confirm are explicitly blocked.
  for (const action of ['calculate','confirm']) {
    const response = await request(`/tax/periods/${id}/${action}`, { household: 'summary-house', method: 'POST' });
    assert.equal(response.status, 409);
    assert.equal(response.body.error.code, 'TAX_POLICY_UNAPPROVED');
  }
  await lockPeriod('summary-house', '2026-12-01', '2026-12-31');
  const confirmed = await database.query("SELECT id FROM tax_period WHERE household_id='summary-house' AND status='CONFIRMED'");
  await assert.rejects(() => service.prepareSnapshot('summary-house', confirmed.rows[0].id), (e: any) =>
    e.getStatus?.() === 409 && e.getResponse?.().code === 'PERIOD_LOCKED');
  assert.equal((await service.list('summary-house')).items.length, 2);
});

test('period snapshot shares household lock with concurrent posting and releases it on failure', async () => {
  const household = 'snapshot-race'; const id = randomUUID();
  await database.query("INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,$2,'Nov','2026-11-01','2026-11-30')", [id, household]);
  const periods = app.get(TaxPeriodService); const summary = app.get(LedgerSummaryService);
  const originalRange = summary.range.bind(summary);
  let entered!: () => void; let resume!: () => void;
  const held = new Promise<void>(resolve => { entered = resolve; });
  const release = new Promise<void>(resolve => { resume = resolve; });
  const hook = mock.method(summary, 'range', async (...args: Parameters<LedgerSummaryService['range']>) => {
    entered(); await release; return originalRange(...args);
  });
  const sale: SalePosting = { sale_id: 'race', entry_date: '2026-11-15', amount_vnd: 100,
    sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 100 }] };
  try {
    const snapshot = periods.prepareSnapshot(household, id); await held;
    const writing = app.get(LedgerService).recordSale(household, sale);
    resume();
    assert.equal((await snapshot).totals.revenue_vnd, 0);
    await writing;
  } finally { resume(); hook.mock.restore(); }
  const failure = mock.method(summary, 'range', async () => { throw new Error('SQL summary failure'); });
  try { await assert.rejects(() => periods.prepareSnapshot(household, id), /SQL summary failure/); }
  finally { failure.mock.restore(); }
  assert.equal((await periods.prepareSnapshot(household, id)).totals.revenue_vnd, 100);
  assert.deepEqual(await app.get(LedgerService).recordSale(household, sale), { duplicate: true });
});

test('fake Sales caller commits ledger on shared client and rolls back when caller fails', async () => {
  const ledger: SalesLedgerPort = app.get(LedgerService);
  const fakeSale = (fail: boolean) => database.transaction(async client => {
    // Test-only marker, not a proposed Sales schema. It exists only in this transaction.
    await client.query('CREATE TEMP TABLE fake_sales_marker (value text) ON COMMIT DROP');
    await client.query("INSERT INTO fake_sales_marker VALUES ('accepted')");
    await ledger.recordSale('fake-sales-summary', { sale_id: fail ? 'failed' : 'accepted',
      entry_date: '2026-11-01', amount_vnd: 100, sector_code: 'SERVICE',
      payments: [{ method: 'CASH', amount_vnd: 100 }] }, client);
    assert.equal((await client.query('SELECT value FROM fake_sales_marker')).rows[0].value, 'accepted');
    if (fail) throw new Error('fake Sales failed after ledger write');
  });
  await assert.rejects(() => fakeSale(true), /fake Sales failed/);
  const summary = app.get(LedgerSummaryService);
  const range = { from: '2026-11-01', to: '2026-11-30' };
  assert.equal((await summary.range('fake-sales-summary', range)).revenue_vnd, 0);
  await fakeSale(false);
  assert.equal((await summary.range('fake-sales-summary', range)).revenue_vnd, 100);
});

test('draft snapshot persists and is readable from a new service/connection without cross-household access', async () => {
  const household = 'persistent-snapshot'; const id = randomUUID();
  await database.query("INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,$2,'Nov','2026-11-01','2026-11-30')", [id,household]);
  const service = app.get(TaxPeriodService);
  const snapshots = await Promise.all([service.prepareSnapshot(household,id), service.prepareSnapshot(household,id)]);
  assert.equal(snapshots[0].id, snapshots[1].id);
  assert.equal((await database.query('SELECT id FROM tax_draft_snapshot WHERE household_id=$1', [household])).rows.length, 1);
  const freshDb = process.env.TEST_DATABASE_URL ? new Database() : database;
  try {
    const restarted = new TaxPeriodService(freshDb, new LedgerSummaryService(freshDb));
    const loaded = await restarted.readSnapshot(household, snapshots[0].id);
    assert.equal(loaded.digest, snapshots[0].digest);
    assert.equal(loaded.stale, false);
    assert.equal(loaded.official, false);
    assert.equal(loaded.tax_result, null);
    await assert.rejects(() => restarted.readSnapshot('another-house', loaded.id), (e: any) => e.getStatus?.() === 404);
    await assert.rejects(() => restarted.readSnapshot(household, 'invalid'), (e: any) => e.getStatus?.() === 422);
  } finally { if (freshDb !== database) await freshDb.onModuleDestroy(); }
});

test('sandbox tax confirmation API checks freshness, stores one demo result and freezes Ledger writes for that date range', async () => {
  const previous = process.env.TAX_DEMO_ENABLED; const previousUrl = process.env.DATABASE_URL;
  process.env.TAX_DEMO_ENABLED = 'true';
  process.env.DATABASE_URL = 'postgresql://127.0.0.1/taxbook_sales_test';
  try {
    const household = 'api-tax-demo-confirm'; const periodId = randomUUID(); const parameterId = randomUUID();
    const parameter = {
      version: `fixture-${parameterId}`, status: 'DRAFT_UNVERIFIED', effective_from: '2026-01-01', threshold_vnd: 0,
      vat_base: 'FULL_REVENUE', pit_methods: ['RATIO_REVENUE'], filing_period: 'TO_BE_CONFIRMED',
      rates: { GOODS_DISTRIBUTION: { vat: 0.01, pit_revenue: 0.005 }, SERVICE: { vat: 0.05, pit_revenue: 0.02 },
        PRODUCTION_TRANSPORT: { vat: 0.03, pit_revenue: 0.015 }, OTHER: { vat: 0.02, pit_revenue: 0.01 } },
      legal_basis: ['UNAPPROVED_TEST_FIXTURE'],
    };
    await database.query(`INSERT INTO tax_param_set(id,version,effective_from,status,payload)
      VALUES ($1,$2,$3,'DRAFT_UNVERIFIED',$4::jsonb)`, [parameterId,parameter.version,parameter.effective_from,JSON.stringify(parameter)]);
    await database.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,param_set_id)
      VALUES ($1,$2,'demo','2026-12-01','2026-12-31',$3)`, [periodId,household,parameterId]);
    const postedId = randomUUID();
    await database.query(`INSERT INTO ledger_entry(id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
      VALUES ($1,$2,'CASH','2026-12-10','REVENUE',100,'SALE','pre-confirm')`, [postedId,household]);
    const snapshot = await request(`/tax/demo/periods/${periodId}/snapshot`, { method: 'POST', household, role: 'ADMIN', body: {} });
    assert.equal(snapshot.status, 200);
    const key = randomUUID();
    const body = { period_id: periodId, snapshot_id: snapshot.body.id, parameter_id: parameterId,
      bases: [{ sector_code: 'SERVICE', vat_base_vnd: 100_000, pit_base_vnd: 100_000 }] };
    const confirmed = await request('/tax/demo/confirm', { method: 'POST', household, role: 'ADMIN', key, body });
    assert.equal(confirmed.status, 201);
    assert.equal(confirmed.body.status, 'DEMO_CONFIRMED');
    assert.equal(confirmed.body.official, false);
    assert.equal((await request('/tax/demo/confirm', { method: 'POST', household, role: 'ADMIN', key, body })).body.id, confirmed.body.id);
    const pdfResponse = await fetch(`${base}/tax/demo/periods/${periodId}/return-draft`, { headers: { authorization: `Bearer ${token(household, 'ADMIN')}` } });
    const pdf = Buffer.from(await pdfResponse.arrayBuffer());
    assert.equal(pdfResponse.status, 200); assert.match(pdfResponse.headers.get('content-type') ?? '', /application\/pdf/);
    assert.equal(pdf.subarray(0,5).toString(), '%PDF-');
    const xlsxResponse = await fetch(`${base}/tax/demo/periods/${periodId}/return-draft?format=xlsx`, { headers: { authorization: `Bearer ${token(household, 'ADMIN')}` } });
    const xlsx = Buffer.from(await xlsxResponse.arrayBuffer());
    assert.equal(xlsxResponse.status, 200); assert.match(xlsxResponse.headers.get('content-type') ?? '', /spreadsheetml/);
    assert.equal(xlsx.subarray(0,2).toString(), 'PK');
    const sheet = Buffer.from(unzipSync(new Uint8Array(xlsx))['xl/worksheets/sheet1.xml']).toString();
    assert.match(sheet, /BẢN NHÁP \/ DRAFT/);
    assert.equal((await fetch(`${base}/tax/demo/periods/${periodId}/return-draft`, { headers: { authorization: `Bearer ${token('another-house', 'ADMIN')}` } })).status, 404);
    assert.equal((await fetch(`${base}/tax/demo/periods/${periodId}/return-draft`, { headers: { authorization: `Bearer ${token(household, 'OWNER')}` } })).status, 200);
    const alerts = await request('/tax/demo/threshold-alerts', { method: 'POST', household, role: 'ADMIN',
      body: { parameter_id: parameterId, tax_year: 2026, threshold_vnd: 100, threshold_ratios_percent: [80, 100] } });
    assert.equal(alerts.status, 201); assert.equal(alerts.body.items.length, 2);
    const alertsReplay = await request('/tax/demo/threshold-alerts', { method: 'POST', household, role: 'ADMIN',
      body: { parameter_id: parameterId, tax_year: 2026, threshold_vnd: 100, threshold_ratios_percent: [80, 100] } });
    assert.equal(alertsReplay.body.items.length, 2); assert.equal(alertsReplay.body.items.every((item: any) => item.created_now === false), true);
    const reminderInput = { parameter_id: parameterId, filing_period: 'MONTH', period_label: '2026-12',
      due_on: '2027-01-20', days_before: 5, timezone: 'Asia/Ho_Chi_Minh' };
    const reminder = await request('/tax/demo/reminders', { method: 'POST', household, role: 'ADMIN', body: reminderInput });
    assert.equal(reminder.status, 201); assert.equal(reminder.body.remind_on, '2027-01-15'); assert.equal(reminder.body.delivered, false);
    const reminderReplay = await request('/tax/demo/reminders', { method: 'POST', household, role: 'ADMIN', body: reminderInput });
    assert.equal(reminderReplay.body.id, reminder.body.id); assert.equal(reminderReplay.body.created_now, false);
    const batch = await request('/tax/demo/reminders/schedule', { method: 'POST', household, role: 'ADMIN', body: {
      parameter_id: parameterId, filing_period: 'YEAR', period_label: '2026', due_on: '2027-01-31',
      days_before_list: [7, 3, 1], timezone: 'Asia/Ho_Chi_Minh', holidays: ['2027-01-24'],
      holiday_adjustment: 'NEXT_CONFIGURED_BUSINESS_DAY',
    } });
    assert.equal(batch.status, 201); assert.equal(batch.body.items.length, 3);
    const completed = await request(`/tax/demo/reminders/${batch.body.items[0].id}/complete`, { method: 'POST', household, role: 'ADMIN' });
    assert.equal(completed.body.status, 'COMPLETED'); assert.equal(completed.body.delivered, false);
    assert.equal((await request('/tax/demo/reminders', { household, role: 'ADMIN' })).body.items.length, 4);
    assert.equal((await request('/tax/demo/reminders', { household: 'another-house', role: 'ADMIN' })).body.items.length, 0);
    const entry: SalePosting = { sale_id: 'after-demo-confirm', entry_date: '2026-12-20', amount_vnd: 100,
      sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 100 }] };
    const locked = (error: any) => error.getStatus?.() === 409 && error.getResponse?.().code === 'PERIOD_LOCKED';
    await assert.rejects(() => app.get(LedgerService).recordSale(household, entry), locked);
    await assert.rejects(() => app.get(LedgerService).createExpense(household, randomUUID(),
      { ...expense, date: '2026-12-20' }), locked);
    await assert.rejects(() => database.query("UPDATE ledger_entry SET note='edit' WHERE id=$1", [postedId]), /Demo-confirmed period is locked/);
    await assert.rejects(() => database.query('DELETE FROM ledger_entry WHERE id=$1', [postedId]), /Demo-confirmed period is locked/);
  } finally {
    if (previous === undefined) delete process.env.TAX_DEMO_ENABLED; else process.env.TAX_DEMO_ENABLED = previous;
    if (previousUrl === undefined) delete process.env.DATABASE_URL; else process.env.DATABASE_URL = previousUrl;
  }
});

test('snapshot revision detects equal-total ledger edits and rollback does not advance revision', async () => {
  const household = 'snapshot-revision'; const id = randomUUID();
  await database.query("INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,$2,'Nov','2026-11-01','2026-11-30')", [id,household]);
  const ledger = app.get(LedgerService); const service = app.get(TaxPeriodService);
  const sale: SalePosting = { sale_id: 's', entry_date: '2026-11-01', amount_vnd: 100,
    sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 100 }] };
  await ledger.recordSale(household, sale);
  const original = await service.prepareSnapshot(household,id);
  await assert.rejects(() => database.transaction(async client => {
    await client.query("UPDATE ledger_entry SET note='rolled-back note' WHERE household_id=$1", [household]);
    throw new Error('rollback revision');
  }), /rollback revision/);
  assert.equal((await service.readSnapshot(household,original.id)).stale, false);
  await database.query("UPDATE ledger_entry SET note='maintenance note' WHERE household_id=$1 AND type='CASH'", [household]);
  assert.equal((await service.readSnapshot(household,original.id)).stale, true);
  const changed = await service.prepareSnapshot(household,id);
  assert.deepEqual(changed.totals, original.totals);
  assert.notEqual(changed.source_revision, original.source_revision);
  assert.notEqual(changed.id, original.id);
  const ocr = await ledger.createExpense(household,randomUUID(), { ...expense, date: '2026-11-30', amount_vnd: 20, source: 'OCR' });
  assert.equal((await service.readSnapshot(household,changed.id)).stale, false);
  await ledger.confirmExpense(household,ocr.id,randomUUID());
  await ledger.reverseSale(household,sale.sale_id,'Cancelled');
  const latest = await service.prepareSnapshot(household,id);
  assert.equal(latest.totals.revenue_vnd, 0);
  assert.equal(latest.totals.expense_vnd, 20);
  assert.equal((await service.readSnapshot(household,changed.id)).stale, true);
});

test('snapshot insertion failure rolls back and confirmed period cannot create persistent snapshot', async () => {
  const household = 'snapshot-write-failure'; const id = randomUUID();
  await database.query("INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,$2,'Nov','2026-11-01','2026-11-30')", [id,household]);
  const service = app.get(TaxPeriodService);
  const originalTransaction = database.transaction.bind(database);
  const failure = mock.method(database,'transaction',async (work: (client: SqlClient) => Promise<any>) =>
    originalTransaction(client => work({ query: async <T extends QueryResultRow>(sql: string,values?: unknown[]) => {
      const result = await client.query<T>(sql,values);
      if (sql.includes('INSERT INTO tax_draft_snapshot')) throw new Error('Failure after snapshot insert');
      return result;
    } })));
  try { await assert.rejects(() => service.prepareSnapshot(household,id), /Failure after snapshot insert/); }
  finally { failure.mock.restore(); }
  assert.equal((await database.query('SELECT id FROM tax_draft_snapshot WHERE household_id=$1',[household])).rows.length,0);
  const saved = await service.prepareSnapshot(household,id);
  await lockPeriod(household,'2026-12-01','2026-12-31');
  const confirmed = (await database.query("SELECT id FROM tax_period WHERE household_id=$1 AND status='CONFIRMED'",[household])).rows[0].id;
  await assert.rejects(() => service.prepareSnapshot(household,confirmed), (e: any) => e.getStatus?.() === 409);
  await assert.rejects(() => database.query('UPDATE tax_draft_snapshot SET period_id=$1 WHERE id=$2',[confirmed,saved.id]));
  assert.equal((await service.readSnapshot(household,saved.id)).stale,false);
  await assert.rejects(() => database.query('UPDATE tax_draft_snapshot SET official=true WHERE id=$1',[saved.id]));
  await assert.rejects(() => database.query("UPDATE tax_draft_snapshot SET tax_result='{}' WHERE id=$1",[saved.id]));
  await assert.rejects(() => database.query('UPDATE tax_draft_snapshot SET household_id=$1 WHERE id=$2',['wrong-house',saved.id]));
});

test('forward snapshot migration preserves existing rows and works in a clean isolated schema', async () => {
  const stop = new Error('rollback isolated migration test');
  await assert.rejects(() => database.transaction(async client => {
    await client.query('CREATE SCHEMA snapshot_upgrade_test');
    await client.query('SET LOCAL search_path TO snapshot_upgrade_test');
    for (const module of ['ledger','tax']) await client.query(await readFile(resolve('src/modules',module,'schema.sql'),'utf8'));
    await client.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
      VALUES ($1,'old-house','REVENUE','2026-11-01','REVENUE',100,'SALE','old')`, [randomUUID()]);
    await client.query(await readFile(resolve('migrations/proposals/tax-draft-snapshot.sql'),'utf8'));
    await client.query(await readFile(resolve('migrations/proposals/snapshot-list-index.sql'),'utf8'));
    assert.equal((await client.query('SELECT amount_vnd::text AS amount FROM ledger_entry')).rows[0].amount,'100');
    await client.query("UPDATE ledger_entry SET note='changed'");
    assert.equal((await client.query('SELECT ledger_revision::text AS revision FROM ledger_household_lock')).rows[0].revision,'1');
    assert.equal((await client.query('SELECT count(*)::int AS count FROM tax_draft_snapshot')).rows[0].count,0);
    throw stop;
  }), error => error === stop);
});

test('snapshot keyset pages preserve microseconds/tied timestamps and bulk freshness uses one query', async () => {
  const service = app.get(TaxPeriodService); const household = 'page-snapshots'; const period = randomUUID();
  await database.query("INSERT INTO tax_period(id,household_id,label,start_date,end_date) VALUES ($1,$2,'Nov','2026-11-01','2026-11-30')",[period,household]);
  await service.prepareSnapshot(household,period);
  const ids = Array.from({length:1000},()=>randomUUID());
  await database.query(`INSERT INTO tax_draft_snapshot(id,household_id,period_id,start_date,end_date,revenue_vnd,expense_vnd,
    entry_count,schema_version,source_revision,digest,created_at)
    SELECT id,$2,$3,'2026-11-01','2026-11-30',0,0,0,1,0,repeat(lpad(n::text,32,'0'),2),
    '2026-11-01T00:00:00.123000Z'::timestamptz + (n/3)*interval '1 microsecond'
    FROM unnest($1::uuid[]) WITH ORDINALITY AS ids(id,n)`,[ids,household,period]);
  const expected = (await database.query('SELECT id FROM tax_draft_snapshot WHERE household_id=$1 ORDER BY created_at,id',[household])).rows.map(r=>r.id);
  const seen: string[]=[]; let cursor: string | undefined;
  do {
    const page = await service.listSnapshots(household,{limit:17,cursor});
    assert.ok(page.items.length<=17); seen.push(...page.items.map(r=>r.id));
    cursor=page.next_cursor ?? undefined;
  } while(cursor);
  assert.deepEqual(seen,expected); assert.equal(new Set(seen).size,1001);
  const filtered = await service.listSnapshots(household,{period_id:period,limit:200});
  assert.equal(filtered.items.length,200);
  await assert.rejects(()=>service.listSnapshots('other-house',{cursor:filtered.next_cursor!}));
  await assert.rejects(()=>service.listSnapshots(household,{period_id:randomUUID(),cursor:filtered.next_cursor!}));
  await assert.rejects(()=>service.listSnapshots(household,{limit:201}));
  const query = mock.method(database,'query');
  try {
    const result = await service.snapshotFreshness(household,ids.slice(0,200));
    assert.equal(result.items.length,200); assert.ok(result.items.every(r=>!r.stale));
    assert.equal(query.mock.callCount(),1);
  } finally { query.mock.restore(); }
  assert.deepEqual((await service.snapshotFreshness('other-house',ids.slice(0,10))).items,[]);
  assert.deepEqual((await service.listSnapshots('other-house')).items,[]);
  await assert.rejects(()=>service.snapshotFreshness(household,ids.slice(0,201)));
  assert.equal((await service.snapshotFreshness(household,[ids[0],ids[0]])).items.length,1);
});

test('bulk freshness identifies out-of-period ledger edits and period/param context changes', async () => {
  const service = app.get(TaxPeriodService); const household='bulk-context'; const id=randomUUID();
  await database.query("INSERT INTO tax_period(id,household_id,label,start_date,end_date) VALUES ($1,$2,'Nov','2026-11-01','2026-11-30')",[id,household]);
  const saved=await service.prepareSnapshot(household,id);
  await app.get(LedgerService).recordSale(household,{sale_id:'outside',entry_date:'2026-12-01',amount_vnd:100,
    sector_code:'SERVICE',payments:[{method:'CASH',amount_vnd:100}]});
  const stale=(await service.snapshotFreshness(household,[saved.id])).items[0];
  assert.deepEqual(stale.stale_reasons,['LEDGER_REVISION_CHANGED']);
  const current=await service.prepareSnapshot(household,id);
  const param=randomUUID();
  await database.query("INSERT INTO tax_param_set(id,version,effective_from,status,payload) VALUES ($1,$2,'2026-01-01','DRAFT_UNVERIFIED','{}')",[param,param]);
  await database.query("UPDATE tax_period SET end_date='2026-11-29',param_set_id=$1 WHERE id=$2",[param,id]);
  const changed=(await service.snapshotFreshness(household,[current.id])).items[0];
  assert.deepEqual(changed.stale_reasons,['PERIOD_RANGE_CHANGED','PARAM_CONTEXT_CHANGED']);
  assert.deepEqual((await service.readSnapshot(household,current.id)).stale_reasons,changed.stale_reasons);
});

test('independent PostgreSQL connections create snapshots across households without lost updates', {skip: !process.env.TEST_DATABASE_URL}, async () => {
  const a=new Database(); const b=new Database();
  try {
    const pids=await Promise.all([a.query('SELECT pg_backend_pid() AS id'),b.query('SELECT pg_backend_pid() AS id')]);
    assert.notEqual(pids[0].rows[0].id,pids[1].rows[0].id);
    const services=[new TaxPeriodService(a,new LedgerSummaryService(a)),new TaxPeriodService(b,new LedgerSummaryService(b))];
    const periods=[randomUUID(),randomUUID(),randomUUID()];
    for (const [n,id] of periods.entries()) await database.query("INSERT INTO tax_period(id,household_id,label,start_date,end_date) VALUES ($1,$2,$3,'2026-11-01','2026-11-30')",
      [id,n===2?'parallel-b':'parallel-a',id]);
    for (const requestCount of [10, 50, 100]) {
      const rows=await Promise.all(Array.from({length:requestCount},(_,n)=>services[n%2].prepareSnapshot(n%3===2?'parallel-b':'parallel-a',periods[n%3])));
      assert.equal(new Set(rows.map(r=>r.id)).size,3);
    }
    const ledger=new LedgerService(a);
    const writing=ledger.recordSale('parallel-a',{sale_id:'parallel',entry_date:'2026-11-10',amount_vnd:100,sector_code:'SERVICE',payments:[{method:'CASH',amount_vnd:100}]});
    const writingB=new LedgerService(b).recordSale('parallel-a',{sale_id:'parallel-b',entry_date:'2026-11-10',amount_vnd:200,sector_code:'SERVICE',payments:[{method:'CASH',amount_vnd:200}]});
    const snapshot=services[1].prepareSnapshot('parallel-a',periods[0]);
    await Promise.all([writing,writingB,snapshot]);
    const final=await services[1].prepareSnapshot('parallel-a',periods[0]);
    assert.equal(final.totals.revenue_vnd,300); assert.equal(final.source_revision,'4');
    assert.equal((await services[0].readSnapshot('parallel-a',final.id)).stale,false);
    assert.equal((await services[1].listSnapshots('parallel-b')).items.length,1);
  } finally { await Promise.all([a.onModuleDestroy(),b.onModuleDestroy()]); }
});
