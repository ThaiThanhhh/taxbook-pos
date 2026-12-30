import 'reflect-metadata';
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { PGlite } from '@electric-sql/pglite';
import { sign } from 'jsonwebtoken';
import { ExecutionContext, INestApplication } from '@nestjs/common';
import { QueryResult, QueryResultRow } from 'pg';
import { Database } from '../../common/database';
import { createApp } from '../../app';
import { allocateDiscount } from './reports.service';
import { ReportsDemoGuard } from './reports-demo.guard';

class ReportsTestDatabase extends Database {
  readonly engine = new PGlite();

  override async query<T extends QueryResultRow = QueryResultRow>(
    sql: string,
    values?: unknown[],
  ): Promise<QueryResult<T>> {
    if (sql.includes('current_database()')) {
      return {
        rows: [{ db: 'taxbook_sales_test' }] as unknown as T[],
        command: 'SELECT',
        rowCount: 1,
        oid: 0,
        fields: [],
      };
    }
    const result = await this.engine.query<T>(sql, values);
    return {
      rows: result.rows,
      command: result.affectedRows ? 'INSERT' : 'SELECT',
      rowCount: result.affectedRows ?? null,
      oid: 0,
      fields: [],
    };
  }

  override async onModuleDestroy() {
    await this.engine.close();
    await super.onModuleDestroy();
  }
}

const database = new ReportsTestDatabase();
let app: INestApplication;
let base: string;
const secret = 'reports-demo-test-only-not-a-real-secret-12345';

function token(household = 'report-house-a') {
  return sign(
    { household_id: household, role: 'OWNER' },
    secret,
    {
      algorithm: 'HS256',
      issuer: 'taxbook-pos',
      audience: 'taxbook-pos-api',
      expiresIn: '5m',
    },
  );
}

async function get(path: string, household = 'report-house-a') {
  const response = await fetch(base + path, {
    headers: { authorization: 'Bearer ' + token(household) },
  });
  return { status: response.status, body: (await response.json()) as any };
}

before(async () => {
  process.env.JWT_SECRET = secret;
  process.env.JWT_ISSUER = 'taxbook-pos';
  process.env.JWT_AUDIENCE = 'taxbook-pos-api';
  process.env.DATABASE_URL =
    'postgresql://reports:reports@127.0.0.1:5432/taxbook_sales_test';
  process.env.REPORTS_MODE = 'DEMO';
  process.env.NODE_ENV = 'test';
  await database.engine.exec(
    "CREATE TABLE ledger_entry (id uuid PRIMARY KEY, household_id text NOT NULL, entry_date date NOT NULL, type text NOT NULL, amount_vnd bigint NOT NULL, ref_type text, ref_id text, category text);" +
      "CREATE TABLE ledger_sale_refund (household_id text, refund_id text, payments jsonb);" +
      "CREATE TABLE sales (id text PRIMARY KEY, household_id text NOT NULL, status text NOT NULL, client_created_at timestamptz NOT NULL, discount_vnd bigint NOT NULL);" +
      "CREATE TABLE payments (sale_id text, method text, amount_vnd bigint);" +
      "CREATE TABLE sale_items (id text PRIMARY KEY, sale_id text NOT NULL, line_no integer NOT NULL, product_id text NOT NULL, qty integer NOT NULL, line_total_vnd bigint NOT NULL);" +
      "CREATE TABLE products (id text NOT NULL, household_id text NOT NULL, name text NOT NULL, PRIMARY KEY (household_id,id));",
  );
  app = await createApp(database);
  await app.listen(0, '127.0.0.1');
  base = (await app.getUrl()) + '/api/v1';
});

after(async () => {
  if (app) await app.close();
  else await database.onModuleDestroy();
});

test('discount allocation conserves generated sale discounts and caps each line', () => {
  for (let lineCount = 1; lineCount <= 40; lineCount++) {
    const lines = Array.from({ length: lineCount }, (_, index) => ({
      line_no: index + 1,
      gross_vnd: BigInt((index + 3) * 137),
    }));
    const gross = lines.reduce((sum, line) => sum + line.gross_vnd, 0n);
    const discount = gross / 3n;
    const allocated = allocateDiscount(lines, discount);
    assert.equal(allocated.reduce((sum, value) => sum + value, 0n), discount);
    assert.ok(
      allocated.every(
        (value, index) => value >= 0n && value <= lines[index].gross_vnd,
      ),
    );
  }
});

test('daily profit and cashflow use only authorized household Ledger rows', async () => {
  await database.engine.exec(
    'INSERT INTO ledger_entry (id,household_id,entry_date,type,amount_vnd) VALUES ' +
      "('00000000-0000-4000-8000-000000000001','report-house-a','2026-12-20','REVENUE',1000)," +
      "('00000000-0000-4000-8000-000000000006','report-house-a','2026-12-20','REVENUE',-200)," +
      "('00000000-0000-4000-8000-000000000002','report-house-a','2026-12-20','EXPENSE',300)," +
      "('00000000-0000-4000-8000-000000000007','report-house-a','2026-12-20','EXPENSE',-50)," +
      "('00000000-0000-4000-8000-000000000003','report-house-a','2026-12-20','CASH',1000)," +
      "('00000000-0000-4000-8000-000000000004','report-house-a','2026-12-20','BANK',-100)," +
      "('00000000-0000-4000-8000-000000000005','report-house-b','2026-12-20','REVENUE',900000)," +
      "('00000000-0000-4000-8000-000000000008','report-house-a','2026-12-20','CASH',-100);",
  );
  const profit = await get('/reports/daily-profit?date=2026-12-20');
  assert.equal(profit.status, 200);
  assert.deepEqual(profit.body, {
    date: '2026-12-20',
    revenue_vnd: 800,
    expense_vnd: 250,
    profit_vnd: 550,
  });

  const cashflow = await get('/reports/cashflow?from=2026-12-20&to=2026-12-20');
  assert.deepEqual(cashflow.body.items, [
    { date: '2026-12-20', inflow_vnd: 1000, outflow_vnd: 200, cash_inflow_vnd: 1000, cash_outflow_vnd: 100, bank_inflow_vnd: 0, bank_outflow_vnd: 0, other_inflow_vnd: 0, other_outflow_vnd: 100 },
  ]);
  const otherHouse = await get(
    '/reports/daily-profit?date=2026-12-20',
    'report-house-b',
  );
  assert.equal(otherHouse.body.revenue_vnd, 900000);
  assert.deepEqual(
    (
      await get(
        '/reports/cashflow?from=2026-12-20&to=2026-12-20',
        'report-house-b',
      )
    ).body,
    { items: [] },
  );
});

test('top products applies demo discount allocation and Ho Chi Minh date boundary', async () => {
  await database.engine.exec(
    "INSERT INTO products VALUES " +
      "('rice','report-house-a','Rice'),('tea','report-house-a','Tea'),('rice','report-house-b','Other Rice');" +
      "INSERT INTO sales VALUES " +
      "('sale-a','report-house-a','SYNCED','2026-12-01T17:30:00Z',30)," +
      "('sale-cancel','report-house-a','CANCELED','2026-12-01T17:45:00Z',0)," +
      "('sale-b','report-house-b','SYNCED','2026-12-01T17:30:00Z',0);" +
      "INSERT INTO sale_items VALUES " +
      "('item-a1','sale-a',1,'rice',1,100),('item-a2','sale-a',2,'tea',2,100)," +
      "('item-c1','sale-cancel',1,'rice',10,1000),('item-b1','sale-b',1,'rice',8,800);",
  );
  const result = await get(
    '/reports/top-products?from=2026-12-02&to=2026-12-02&limit=10',
  );
  assert.equal(result.status, 200);
  assert.deepEqual(result.body.items, [
    { product_id: 'rice', name: 'Rice', qty: 1, revenue_vnd: 85 },
    { product_id: 'tea', name: 'Tea', qty: 2, revenue_vnd: 85 },
  ]);
});

test('reports require explicit local DEMO mode and reject invalid dates', async () => {
  const guard = app.get(ReportsDemoGuard);
  const context = {} as ExecutionContext;
  process.env.REPORTS_MODE = 'OFF';
  await assert.rejects(
    () => guard.canActivate(context),
    (error: any) => error.getStatus?.() === 503,
  );
  process.env.REPORTS_MODE = 'DEMO';
  assert.equal((await get('/reports/daily-profit?date=2026-02-30')).status, 422);
  assert.equal(
    (await get('/reports/top-products?from=2026-12-21&to=2026-12-20')).status,
    422,
  );
  assert.equal(
    (await get('/reports/top-products?from=2026-12-20&to=2026-12-21&limit=51')).status,
    422,
  );
  assert.deepEqual((await get('/reports/daily-profit?date=2026-12-21')).body, {
    date: '2026-12-21',
    revenue_vnd: 0,
    expense_vnd: 0,
    profit_vnd: 0,
  });
  process.env.NODE_ENV = 'production';
  await assert.rejects(
    () => guard.canActivate(context),
    (error: any) => error.getStatus?.() === 503,
  );
});
