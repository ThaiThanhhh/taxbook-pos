import { randomUUID } from 'node:crypto';
import { jest } from '@jest/globals';
import { readFile } from 'node:fs/promises';
import type { INestApplication } from '@nestjs/common';
import { sign } from 'jsonwebtoken';
import { createApp } from '../../app';
import { Database } from '../../common/database';
import { LedgerService } from '../ledger/ledger.service';
import { SalesOfflineRoutingService } from '../sales/sales-offline-routing.service';
import { TaxDemoService } from './tax-demo';

const postgres = process.env.DATABASE_URL ? describe : describe.skip;

postgres('BA Ledger-backed tax and reminders on PostgreSQL', () => {
  const household = 'ba-review-' + randomUUID();
  const parameterId = randomUUID();
  const periodId = randomUUID();
  const secret = randomUUID();
  const version = '2026.2-draft-ba-review-' + randomUUID();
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

  let salesHousehold: string | undefined;

  afterEach(async () => {
    process.env.TAX_DEMO_READ_VERSION = version;
    if (salesHousehold) {
      // A later worker integration test must not claim invoices created by this fixture.
      await db.query('DELETE FROM invoice_outbox WHERE household_id=$1', [salesHousehold]);
      salesHousehold = undefined;
    }
  });

  afterAll(async () => { if (app) await app.close(); else await db?.onModuleDestroy(); });

  async function call(path: string, role: string | null, home = household, body?: object, key = randomUUID()) {
    const token = role && sign({ household_id: home, role }, role === 'BAD' ? 'other-key' : secret, {
      algorithm: 'HS256', issuer: 'taxbook-pos', audience: 'taxbook-pos-api', expiresIn: role === 'EXPIRED' ? -5 : '5m',
      subject: `qa-${role}-${home}`,
    });
    const response = await fetch(base + path, { method: body ? 'POST' : 'GET', headers: {
      ...(token ? { authorization: 'Bearer ' + token } : {}),
      ...(body ? { 'content-type': 'application/json', 'idempotency-key': key } : {}),
    }, body: body ? JSON.stringify(body) : undefined });
    const mime = response.headers.get('content-type') ?? '';
    return { status: response.status, body: mime.includes('application/json') ? await response.json() : Buffer.from(await response.arrayBuffer()) };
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
    const raw = await call('/tax/demo/reminders', 'OWNER');
    expect(raw.status).toBe(200);
    expect(raw.body.items).toHaveLength(3);
    expect(raw.body.items.every((item: { official: boolean; delivered: boolean }) =>
      item.official === false && item.delivered === false)).toBe(true);
    expect((await call('/tax/demo/reminders', 'OWNER', 'other-ba-household')).body).toEqual({ items: [] });
    expect((await call('/tax/demo/reminders', null)).status).toBe(401);
    expect((await call('/tax/demo/reminders', 'STAFF')).status).toBe(403);
    expect((await call('/tax/demo/reminders/schedule', 'OWNER', household, {
      parameter_id: parameterId, filing_period: 'QUARTER', period_label: '2026-Q4',
      due_on: '2027-02-01', timezone: 'Asia/Ho_Chi_Minh', days_before_list: [7, 3, 1],
    })).status).toBe(403);
  });

  const method = { pit_method: 'RATIO' };
  async function quarter(home: string, number: number) {
    const start = `2026-${String(number * 3 - 2).padStart(2, '0')}-01`;
    const end = new Date(Date.UTC(2026, number * 3, 0)).toISOString().slice(0, 10);
    const result = await call('/tax/periods', 'ACCOUNTANT', home, { label: `2026-Q${number}`, start_date: start, end_date: end });
    expect(result.status).toBe(201);
    return result.body.id as string;
  }
  const route = (id: string, op: 'calculate' | 'confirm') => `/tax/demo/periods/${id}/${op}`;

  async function publishCurrent(home: string, useDefault = false) {
    const fixture = JSON.parse(await readFile('../config/tax/fixtures/tax-params.2026.3-draft.fixture.json', 'utf8'));
    const publishedVersion = useDefault ? fixture.version : fixture.version + '-test-' + randomUUID();
    const saved = await call('/admin/tax-param-sets', 'ADMIN', home, { ...fixture, version: publishedVersion });
    if (!useDefault || saved.status !== 409) {
      expect(saved).toMatchObject({
        status: 201, body: { version: publishedVersion, status: 'DRAFT_UNVERIFIED', approved_by: null, official: false },
      });
    }
    if (useDefault) delete process.env.TAX_DEMO_READ_VERSION;
    else process.env.TAX_DEMO_READ_VERSION = publishedVersion;
    return publishedVersion as string;
  }

  test.each([
    { policy: '2026.2-draft', q3Vat: 24_000_000, q3Pit: 1_750_000, q4Pit: 3_500_000 },
    { policy: '2026.3-draft', q3Vat: 8_000_000, q3Pit: 1_000_000, q4Pit: 2_000_000 },
  ])('TV-16/17 ($policy) posts Sales through HTTP and freezes Q3', async ({ policy, q3Vat, q3Pit, q4Pit }) => {
    const home = 'tv17-' + randomUUID();
    salesHousehold = home;
    const current = policy === '2026.3-draft';
    const published = current ? await publishCurrent(home, true) : version;
    if (current) {
      expect(await call('/tax/params?as_of=2026-10-15', 'OWNER', home)).toMatchObject({
        status: 200, body: { version: published, status: 'DRAFT_UNVERIFIED', official: false },
      });
    }
    const q3 = await quarter(home, 3);
    const q4 = await quarter(home, 4);
    if (current) {
      expect(await call('/tax/periods/' + q3 + '/confirm', 'OWNER', home, method)).toMatchObject({
        status: 409, body: { error: { code: 'TAX_POLICY_UNAPPROVED' } },
      });
    }
    await db.query(`INSERT INTO sales_accounting_config (household_id,sector_code,time_zone)
      VALUES ($1,'GOODS_DISTRIBUTION','Asia/Ho_Chi_Minh')`, [home]);
    process.env.SALES_POSTING_V2 = 'true';
    const fields = [{ sector_code: 'GOODS_DISTRIBUTION', price_vnd: 300_000_000 },
      { sector_code: 'SERVICE', price_vnd: 100_000_000 }];
    const products = await Promise.all(fields.map(async field => {
      const response = await call('/products', 'OWNER', home, { ...field, name: field.sector_code, unit: 'item' });
      expect(response.status).toBe(201);
      return { ...field, id: response.body.id };
    }));
    const post = async (month: string) => {
      const routing = app.get(SalesOfflineRoutingService);
      const decide = routing.decide.bind(routing);
      // Advance the receipt clock between quarters while keeping real HTTP,
      // posting, time assessment and PostgreSQL transactions.
      const clock = jest.spyOn(routing, 'decide').mockImplementation((h, d, sale) =>
        decide(h, d, sale, new Date(`2026-${month}-15T04:01:00Z`)));
      try {
        const response = await call('/sync/sales', 'OWNER', home, { device_id: randomUUID(), sales: [{
        posting_version: 2, client_op_id: randomUUID(), local_seq: 1, client_created_at: `2026-${month}-15T04:00:00Z`,
        items: products.map(product => ({ product_id: product.id, product_version: 1, qty: 1, unit_price_vnd: product.price_vnd })),
        payments: [{ method: 'CASH', amount_vnd: 400_000_000 }],
      }] });
        expect(response).toMatchObject({ status: 200, body: { results: [expect.objectContaining({ status: 'SYNCED' })] } });
      } finally {
        clock.mockRestore();
      }
    };
    await post('01'); await post('04'); await post('07');
    if (current) {
      for (const [number, ytd] of [[1, 400_000_000], [2, 800_000_000]]) {
        const id = await quarter(home, number);
        expect(await call(route(id, 'calculate'), 'OWNER', home, method)).toMatchObject({
          status: 200, body: { calculation: { revenue_ytd_vnd: ytd, vat_period_vnd: 0, vat_ytd_vnd: 0, pit_due_vnd: 0 } },
        });
      }
      const month = await call('/tax/periods', 'OWNER', home, { label: '2026-09', start_date: '2026-09-01', end_date: '2026-09-30' });
      expect(await call(route(month.body.id, 'calculate'), 'OWNER', home, method)).toMatchObject({
        status: 409, body: { error: { code: 'PARAMETER_MISMATCH', details: [{ period_label: '2026-Q3' }] } },
      });
    }
    const preview3 = await call(route(q3, 'calculate'), 'ACCOUNTANT', home, method);
    expect(preview3).toMatchObject({ status: 200, body: { official: false, calculation: {
      vat_due_vnd: q3Vat, pit_due_vnd: q3Pit,
      activity_lines: expect.arrayContaining([
        expect.objectContaining({ industry_group: 'GOODS_DISTRIBUTION', revenue_ytd_vnd: 900_000_000 }),
        expect.objectContaining({ industry_group: 'SERVICE', revenue_ytd_vnd: 300_000_000 }),
      ]),
    } } });
    expect(await call(route(q4, 'calculate'), 'OWNER', home, method)).toMatchObject({ status: 409,
      body: { error: { code: 'TAX_INPUT_UNAVAILABLE', details: [{ period_label: '2026-Q3' }] } } });
    for (const role of [null, 'BAD', 'EXPIRED', 'STAFF']) {
      expect((await call(route(q3, 'confirm'), role, home, method)).status).toBe(role === 'STAFF' ? 403 : 401);
    }
    expect((await call(route(q3, 'confirm'), 'ACCOUNTANT', 'other-' + home, method)).status).toBe(404);
    const draft = await call(`/tax/periods/${q3}/return-draft?format=pdf&pit_method=RATIO`, 'ACCOUNTANT', home);
    expect(draft.status).toBe(200);
    expect(draft.body.subarray(0, 4).toString()).toBe('%PDF');
    const closeKey = randomUUID();
    expect(await call(route(q3, 'confirm'), 'ACCOUNTANT', home, { ...method, source_revision: '0' })).toMatchObject({
      status: 409, body: { error: { code: 'SNAPSHOT_STALE' } },
    });
    const closeBody = { ...method, source_revision: preview3.body.source_revision };
    const [close, replay] = await Promise.all(['ACCOUNTANT','ACCOUNTANT'].map(role => call(route(q3, 'confirm'), role, home, closeBody, closeKey)));
    expect(close).toMatchObject({ status: 200, body: { status: 'DEMO_CONFIRMED', confirmed_by: `qa-ACCOUNTANT-${home}`, official: false } });
    expect(replay).toEqual(close);
    await post('10');
    expect(await call(route(q3, 'confirm'), 'ACCOUNTANT', home, closeBody, closeKey)).toEqual(close);
    const frozen = await call(`/tax/periods/${q3}`, 'OWNER', home);
    expect(frozen).toMatchObject({ status: 200, body: { confirmation_status: 'DEMO_CONFIRMED', official: false,
      ytd_revenue_vnd: 1_200_000_000, vat_vnd: q3Vat, pit_vnd: q3Pit } });
    expect((await call(route(q3, 'calculate'), 'OWNER', home, method)).status).toBe(409);
    const preview4 = await call(route(q4, 'calculate'), 'OWNER', home, method);
    expect(preview4).toMatchObject({ status: 200, body: { calculation: {
      previously_declared_vat_vnd: q3Vat, previously_declared_pit_vnd: q3Pit, vat_due_vnd: 8_000_000, pit_due_vnd: q4Pit,
    } } });
    if (current) {
      expect(preview4.body.calculation).toMatchObject({ vat_period_vnd: 8_000_000, vat_ytd_vnd: 16_000_000,
        activity_lines: expect.arrayContaining([expect.objectContaining({
          industry_group: 'SERVICE', vat_period_vnd: 5_000_000, vat_ytd_vnd: null,
        })]),
      });
      const ledger = app.get(LedgerService);
      const cancelled = 'cancel-' + randomUUID();
      await ledger.recordSale(home, { sale_id: cancelled, entry_date: '2026-10-20', amount_vnd: 100_000_000,
        sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 100_000_000 }] });
      await ledger.reverseSale(home, cancelled, 'Sandbox cancellation regression');
      expect(await call(route(q4, 'calculate'), 'OWNER', home, method)).toMatchObject({ status: 200, body: { calculation: {
        revenue_ytd_vnd: 1_600_000_000, vat_period_vnd: 8_000_000, vat_ytd_vnd: 16_000_000, pit_due_vnd: 2_000_000,
      } } });
      expect(await call(route(q3, 'confirm'), 'ACCOUNTANT', home, closeBody, closeKey)).toEqual(close);
    }
    const csv = await call(`/tax/periods/${q3}/return-draft?format=csv`, 'OWNER', home);
    expect(csv.status).toBe(200);
    expect(csv.body.toString('utf8')).toContain(current ? 'tax/tax-params.2026.3-draft.json' : 'tax/tax-params.v1.json');
    const xlsx = await call(`/tax/periods/${q3}/return-draft?format=xlsx`, 'OWNER', home);
    expect(xlsx.status).toBe(200);
    expect(xlsx.body.subarray(0, 2).toString()).toBe('PK');
    expect((await call(`/tax/periods/${q3}/return-draft`, 'ACCOUNTANT', 'other-' + home)).status).toBe(404);
  });

  test.each([
    { ceiling: 3_000_000_000, first: 2_900_000_000, next: 200_000_000, firstMethod: 'RATIO', expected: 'RATIO' },
    { ceiling: 50_000_000_000, first: 48_000_000_000, next: 3_000_000_000, firstMethod: 'INCOME', expected: 'INCOME' },
  ])('2026.3 retains PIT method and switches cadence at the applicable boundary ($ceiling)', async ({ ceiling, first, next, firstMethod, expected }) => {
    const home = 'cadence-' + randomUUID();
    await publishCurrent(home);
    const post = async (day: string, amount: number) => app.get(LedgerService).recordSale(home, {
      sale_id: randomUUID(), entry_date: day, amount_vnd: amount, sector_code: 'GOODS_DISTRIBUTION',
      payments: [{ method: 'CASH', amount_vnd: amount }],
    });
    const body = { pit_method: firstMethod };
    const q1 = await quarter(home, 1);
    const q2 = await quarter(home, 2);
    await post('2026-03-15', first);
    expect(await call(route(q1, 'confirm'), 'OWNER', home, body)).toMatchObject({ status: 200 });
    await post('2026-05-15', next);
    const second = await call(route(q2, 'confirm'), 'OWNER', home, body);
    expect(second).toMatchObject({ status: 200, body: { calculation: { pit_method: expected,
      bracket_code: ceiling === 3_000_000_000 ? 'B2' : 'B3', vat_period_vnd: next / 100,
    } } });
    await post('2026-07-15', 100_000_000);
    const july = await call('/tax/periods', 'OWNER', home, { label: '2026-07', start_date: '2026-07-01', end_date: '2026-07-31' });
    const q3 = await quarter(home, 3);
    expect((await call(route(july.body.id, 'calculate'), 'OWNER', home, body)).status).toBe(ceiling === 50_000_000_000 ? 200 : 409);
    expect((await call(route(q3, 'calculate'), 'OWNER', home, body)).status).toBe(ceiling === 50_000_000_000 ? 409 : 200);
    if (ceiling === 3_000_000_000) {
      expect(await call(route(q3, 'calculate'), 'OWNER', home, { pit_method: 'INCOME' })).toMatchObject({
        status: 409, body: { error: { code: 'PARAMETER_MISMATCH' } },
      });
    }
  });

  test('2026.3 annual income settlement subtracts PIT declared and exports without duplicating VAT', async () => {
    const home = 'annual-settlement-' + randomUUID();
    await publishCurrent(home);
    const years = await call('/tax/periods', 'OWNER', home, { label: '2026', start_date: '2026-01-01', end_date: '2026-12-31' });
    expect(years.status).toBe(201);
    const income = { pit_method: 'INCOME' };
    await app.get(LedgerService).recordSale(home, { sale_id: randomUUID(), entry_date: '2026-11-12', amount_vnd: 3_100_000_000,
      sector_code: 'GOODS_DISTRIBUTION', payments: [{ method: 'CASH', amount_vnd: 3_100_000_000 }] });
    expect(await call(route(years.body.id, 'calculate'), 'OWNER', home, income)).toMatchObject({
      status: 409, body: { error: { code: 'TAX_INPUT_UNAVAILABLE', details: [{ period_label: '2026-Q4' }] } },
    });
    const q4 = await quarter(home, 4);
    expect((await call(route(q4, 'confirm'), 'OWNER', home, income)).status).toBe(200);
    expect(await call(route(years.body.id, 'calculate'), 'OWNER', home, income)).toMatchObject({
      status: 200, body: { official: false, calculation: {
        annual_pit_settlement: true, vat_period_vnd: 0, vat_ytd_vnd: 31_000_000, pit_due_vnd: 0,
      } },
    });
    const csv = await call(`/tax/periods/${years.body.id}/return-draft?format=csv&pit_method=INCOME`, 'OWNER', home);
    expect(csv.status).toBe(200);
    expect(csv.body.toString('utf8')).toContain('02/CNKD-TNCN-QTT');
    expect((await call(route(years.body.id, 'confirm'), 'OWNER', home, income)).status).toBe(409);
    const nextQ1 = await call('/tax/periods', 'OWNER', home, { label: '2027-Q1', start_date: '2027-01-01', end_date: '2027-03-31' });
    await app.get(LedgerService).recordSale(home, { sale_id: randomUUID(), entry_date: '2027-02-12', amount_vnd: 2_000_000_000,
      sector_code: 'GOODS_DISTRIBUTION', payments: [{ method: 'CASH', amount_vnd: 2_000_000_000 }] });
    expect(await call(route(nextQ1.body.id, 'calculate'), 'OWNER', home, income)).toMatchObject({
      status: 200, body: { calculation: {
        revenue_ytd_vnd: 2_000_000_000, previously_declared_pit_vnd: 0, pit_due_vnd: 340_000_000, pit_method: 'INCOME',
      } },
    });
    expect((await call(route(nextQ1.body.id, 'calculate'), 'OWNER', home, method)).status).toBe(422);
  });

  test('2026.3 keeps elected income PIT during the second consecutive year', async () => {
    const home = 'income-choice-' + randomUUID();
    await publishCurrent(home);
    const income = { pit_method: 'INCOME' };
    const q4 = await quarter(home, 4);
    const post = (day: string) => app.get(LedgerService).recordSale(home, { sale_id: randomUUID(),
      entry_date: day, amount_vnd: 1_200_000_000, sector_code: 'SERVICE',
      payments: [{ method: 'CASH', amount_vnd: 1_200_000_000 }] });
    await post('2026-12-10');
    expect((await call(route(q4, 'confirm'), 'OWNER', home, income)).status).toBe(200);
    const next = await call('/tax/periods', 'OWNER', home, { label: '2027-Q1', start_date: '2027-01-01', end_date: '2027-03-31' });
    await post('2027-03-10');
    expect((await call(route(next.body.id, 'calculate'), 'OWNER', home, method)).status).toBe(422);
    expect(await call(route(next.body.id, 'calculate'), 'OWNER', home, income)).toMatchObject({
      status: 200, body: { calculation: { pit_method: 'INCOME', pit_due_vnd: 180_000_000 } },
    });
  });

  test('2026.3 switches to January monthly filing after a December quarter crosses 50 billion', async () => {
    const home = 'yearly-cadence-' + randomUUID();
    await publishCurrent(home);
    const post = (day: string, amount: number) => app.get(LedgerService).recordSale(home, {
      sale_id: randomUUID(), entry_date: day, amount_vnd: amount, sector_code: 'GOODS_DISTRIBUTION',
      payments: [{ method: 'CASH', amount_vnd: amount }],
    });
    const income = { pit_method: 'INCOME' };
    const q4 = await quarter(home, 4);
    await post('2026-12-12', 50_000_000_001);
    expect((await call(route(q4, 'confirm'), 'OWNER', home, income)).status).toBe(200);
    await post('2027-01-12', 8_000_000_000);
    const january = await call('/tax/periods', 'OWNER', home, { label: '2027-01', start_date: '2027-01-01', end_date: '2027-01-31' });
    expect(await call(route(january.body.id, 'calculate'), 'OWNER', home, income)).toMatchObject({
      status: 200, body: { calculation: { vat_period_vnd: 80_000_000 } },
    });
  });

  test('2026.3 rejects a Ledger RENTAL_AGENT sale without an activity code', async () => {
    const home = 'rental-scope-' + randomUUID();
    await publishCurrent(home, true);
    const id = await quarter(home, 4);
    await app.get(LedgerService).recordSale(home, {
      sale_id: randomUUID(), entry_date: '2026-10-15', amount_vnd: 1_500_000_000,
      sector_code: 'RENTAL_AGENT', payments: [{ method: 'CASH', amount_vnd: 1_500_000_000 }],
    });

    for (const action of ['calculate', 'confirm'] as const) {
      expect(await call(route(id, action), 'OWNER', home, method)).toMatchObject({
        status: 422,
        body: { error: { code: 'VALIDATION_FAILED', message: expect.any(String),
          details: [{ field: 'pit_method', reason: expect.stringContaining('RENTAL_AGENT requires an activity code') }],
          trace_id: expect.any(String) } },
      });
    }
  });

  test('imports historical declarations once, secures overlap and retains negative tax due', async () => {
    const home = 'history-' + randomUUID();
    const id = await quarter(home, 4);
    const url = '/tax/demo/prior-declarations';
    const input = { tax_year: 2026, period_number: 3, filing_period: 'QUARTER',
      revenue_by_sector: { GOODS_DISTRIBUTION: 1_200_000_000 }, eligible_expense_vnd: 0,
      vat_declared_vnd: 25_000_000, pit_declared_vnd: 2_000_000, declaration_reference: 'sandbox-fixture' };
    const key = randomUUID();
    const [saved, repeated] = await Promise.all(['OWNER','OWNER'].map(role => call(url, role, home, input, key)));
    expect(saved).toMatchObject({ status: 201, body: { period_label: '2026-Q3', official: false } });
    expect(repeated).toEqual(saved);
    expect((await call(url, 'OWNER', home, input)).status).toBe(409);
    expect(await call(url, 'OWNER', home, { ...input, filing_period: 'MONTH', period_number: 8 })).toMatchObject({
      status: 409, body: { error: { code: 'TAX_PERIOD_OVERLAP', message: expect.any(String), trace_id: expect.any(String) } },
    });
    expect((await call(url, 'ACCOUNTANT', home, { ...input, period_number: 2, pit_declared_vnd: undefined })).status).toBe(422);
    const other = 'other-' + home;
    expect((await call(url, 'ACCOUNTANT', other, { ...input, vat_declared_vnd: 0, pit_declared_vnd: 0 })).status).toBe(201);
    expect(await call(route(id, 'calculate'), 'OWNER', home, method)).toMatchObject({ status: 200, body: { calculation: {
      revenue_ytd_vnd: 1_200_000_000, previously_declared_vat_vnd: 25_000_000, vat_due_vnd: -13_000_000, pit_due_vnd: -1_000_000,
    } } });
    expect((await call(`/tax/periods/${id}`, 'OWNER', home)).body).toMatchObject({ ytd_revenue_vnd: 1_200_000_000 });
    expect((await call(route(id, 'calculate'), 'OWNER', other, method)).status).toBe(404);
  });

  test('M-52 and OCR retain supporting evidence and INCOME previews and confirms excluded expenses', async () => {
    const home = 'expense-' + randomUUID();
    const id = await quarter(home, 4);
    const income = { pit_method: 'INCOME' };
    const expense = { date: '2026-10-15', amount_vnd: 6_000_000, category: 'QA' };
    const details = { business_related: true, document_type: 'INVOICE', document_number: 'QA-001', expense_kind: 'ORDINARY' };
    await app.get(LedgerService).recordSale(home, { sale_id: randomUUID(), entry_date: expense.date, amount_vnd: 1_200_000_000,
      sector_code: 'SERVICE', payments: [{ method: 'CASH', amount_vnd: 1_200_000_000 }] });
    expect(await call(route(id, 'calculate'), 'OWNER', home, income)).toMatchObject({ status: 200,
      body: { expense_review: { warnings: ['NO_RECORDED_EXPENSES'] } } });
    expect((await call('/expenses', 'ACCOUNTANT', home, { ...expense, payment_method: 'BANK_TRANSFER', tax_details: details })).status).toBe(201);
    expect((await call('/expenses', 'OWNER', home, { ...expense, payment_method: 'CASH', tax_details: details })).status).toBe(201);
    expect((await call('/expenses', 'OWNER', home, expense)).status).toBe(201);
    for (const tax_details of [{ ...details, business_related: false }, { ...details, document_type: 'NONE' },
      ...['OWNER_MEMBER_SALARY','FINE','PERSONAL'].map(expense_kind => ({ ...details, expense_kind }))]) {
      expect((await call('/expenses', 'OWNER', home, { ...expense, amount_vnd: 100, payment_method: 'BANK_TRANSFER', tax_details })).status).toBe(201);
    }
    const ocr = await call('/expenses', 'OWNER', home, { ...expense, source: 'OCR', image_url: 'sandbox-proof.png' });
    const ocrPath = `/expenses/${ocr.body.id}/confirm`;
    const ocrBody = { payment_method: 'BANK_TRANSFER', tax_details: details };
    const ocrKey = randomUUID();
    expect(await call(ocrPath, 'ACCOUNTANT', home, { ...ocrBody, payment_method: 'CARD' }, ocrKey)).toMatchObject({
      status: 422, body: { error: { code: 'VALIDATION_FAILED', trace_id: expect.any(String) } },
    });
    const confirmation = await call(ocrPath, 'ACCOUNTANT', home, ocrBody, ocrKey);
    expect(confirmation).toMatchObject({ status: 200, body: { confirmed: true, tax_declared_by: `qa-ACCOUNTANT-${home}` } });
    expect(await call(ocrPath, 'ACCOUNTANT', home, ocrBody, ocrKey)).toEqual(confirmation);
    expect(await call(ocrPath, 'ACCOUNTANT', home, { ...ocrBody, payment_method: 'CASH' }, ocrKey)).toMatchObject({
      status: 409, body: { error: { code: 'CONFLICT', trace_id: expect.any(String) } },
    });
    expect(await call(route(id, 'calculate'), 'OWNER', home, income)).toMatchObject({ status: 200, body: {
      calculation: { eligible_expense_ytd_vnd: 12_000_000 },
      expense_review: { needs_information_count: 1, excluded_expense_total_vnd: 12_000_500, excluded_expenses: expect.arrayContaining(
        ['CASH_AT_OR_ABOVE_NON_CASH_THRESHOLD','NEEDS_INFORMATION','NOT_BUSINESS_RELATED','MISSING_DOCUMENTATION',
          'OWNER_MEMBER_SALARY','FINE','PERSONAL'].map(reason => expect.objectContaining({ reason }))) },
    } });
    expect(await call(route(id, 'confirm'), 'OWNER', home, income)).toMatchObject({ status: 409,
      body: { error: { code: 'TAX_EXPENSE_REVIEW_REQUIRED' } } });
    expect((await db.query('SELECT id FROM tax_demo_confirmation WHERE household_id=$1', [home])).rows).toEqual([]);
    const key = randomUUID();
    await db.query(`ALTER TABLE tax_period_audit ADD CONSTRAINT ba_round2_test_reject_confirm
      CHECK (household_id <> '${home}' OR action <> 'DEMO_TAX_CONFIRMED')`);
    try {
      expect((await call(route(id, 'confirm'), 'OWNER', home, { ...income, accept_excluded_expenses: true }, key)).status).toBe(500);
      expect((await db.query('SELECT id FROM tax_demo_confirmation WHERE household_id=$1', [home])).rows).toEqual([]);
      expect((await db.query('SELECT id FROM tax_draft_snapshot WHERE household_id=$1', [home])).rows).toEqual([]);
    } finally {
      await db.query('ALTER TABLE tax_period_audit DROP CONSTRAINT ba_round2_test_reject_confirm');
    }
    const accepted = await call(route(id, 'confirm'), 'OWNER', home, { ...income, accept_excluded_expenses: true }, key);
    expect(accepted).toMatchObject({ status: 200, body: { official: false, calculation: { eligible_expense_ytd_vnd: 12_000_000 } } });
    const audit = await call(`/tax/periods/${id}/audit`, 'ACCOUNTANT', home);
    expect(audit.body.items).toEqual(expect.arrayContaining([expect.objectContaining({ action: 'DEMO_TAX_CONFIRMED',
      details: expect.objectContaining({ accepted_expense_exclusions: true, needs_information_count: 1 }) })]));
  });
});
