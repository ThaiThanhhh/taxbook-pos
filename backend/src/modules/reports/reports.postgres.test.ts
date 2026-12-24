import 'reflect-metadata';
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { sign } from 'jsonwebtoken';
import { INestApplication } from '@nestjs/common';
import { Database } from '../../common/database';
import { createApp } from '../../app';

const url = new URL(process.env.DATABASE_URL ?? 'http://invalid.invalid');
const sandbox =
  ['postgres:', 'postgresql:'].includes(url.protocol) &&
  ['localhost', '127.0.0.1'].includes(url.hostname) &&
  url.pathname === '/taxbook_sales_test';
const skip = !sandbox;
const database = new Database();
let app: INestApplication;
let base: string;
let household = '';
let saleId = '';
let canceledSaleId = '';
let productId = '';
const secret = 'reports-postgres-test-only-not-a-real-secret-12345';

function token(forHousehold = household) {
  return sign(
    { household_id: forHousehold, role: 'OWNER' },
    secret,
    {
      algorithm: 'HS256',
      issuer: 'taxbook-pos',
      audience: 'taxbook-pos-api',
      expiresIn: '5m',
    },
  );
}

async function get(path: string, forHousehold = household) {
  const response = await fetch(base + path, {
    headers: { authorization: 'Bearer ' + token(forHousehold) },
  });
  return { status: response.status, body: (await response.json()) as any };
}

before(async () => {
  if (skip) return;
  const current = await database.query<{ db: string }>(
    'SELECT current_database() AS db',
  );
  if (current.rows[0]?.db !== 'taxbook_sales_test') {
    throw new Error('Reports integration test requires taxbook_sales_test');
  }
  process.env.JWT_SECRET = secret;
  process.env.JWT_ISSUER = 'taxbook-pos';
  process.env.JWT_AUDIENCE = 'taxbook-pos-api';
  process.env.REPORTS_MODE = 'DEMO';
  process.env.NODE_ENV = 'test';

  household = 'reports-pg-' + randomUUID();
  saleId = 'reports-sale-' + randomUUID();
  canceledSaleId = 'reports-canceled-sale-' + randomUUID();
  productId = 'reports-product-' + randomUUID();
  const clientOp = randomUUID();
  const canceledClientOp = randomUUID();
  const deviceId = 'reports-device-' + randomUUID();
  const localSeq = Math.floor(Math.random() * 2_000_000_000) + 1;

  await database.query(
    'INSERT INTO products (id,household_id,name,unit,price_vnd,sector_code) ' +
      "VALUES ($1,$2,'Demo Rice','item',100,'GOODS_DISTRIBUTION')",
    [productId, household],
  );
  await database.query(
    'INSERT INTO sales (id,household_id,client_op_id,device_id,local_seq,total_vnd,discount_vnd,status,client_created_at) ' +
      "VALUES ($1,$2,$3,$4,$5,170,30,'SYNCED','2026-12-01T17:30:00Z')",
    [saleId, household, clientOp, deviceId, localSeq],
  );
  await database.query(
    'INSERT INTO sales (id,household_id,client_op_id,device_id,local_seq,total_vnd,discount_vnd,status,client_created_at) ' +
      "VALUES ($1,$2,$3,$4,$5,5000,0,'CANCELED','2026-12-01T17:40:00Z')",
    [canceledSaleId, household, canceledClientOp, deviceId, localSeq + 1],
  );
  await database.query(
    'INSERT INTO sale_items (id,sale_id,line_no,product_id,qty,unit_price_vnd) ' +
      'VALUES ($1,$2,1,$3,2,100),($4,$5,1,$3,50,100)',
    [
      'reports-item-' + randomUUID(),
      saleId,
      productId,
      'reports-canceled-item-' + randomUUID(),
      canceledSaleId,
    ],
  );
  await database.query(
    'INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id) ' +
      "VALUES ($1,$2,'REVENUE','2026-12-20','REVENUE',1000,'REPORT_TEST',$3)," +
      "($4,$2,'EXPENSE','2026-12-20','EXPENSE',300,'REPORT_TEST',$3)," +
      "($5,$2,'CASH','2026-12-20','CASH',1000,'REPORT_TEST',$3)," +
      "($6,$2,'BANK','2026-12-20','BANK',-100,'REPORT_TEST',$3)," +
      "($7,$2,'REVENUE','2026-12-20','REVENUE',-200,'REPORT_REVERSAL',$3)," +
      "($8,$2,'EXPENSE','2026-12-20','EXPENSE',-50,'REPORT_REVERSAL',$3)",
    [
      randomUUID(),
      household,
      saleId,
      randomUUID(),
      randomUUID(),
      randomUUID(),
      randomUUID(),
      randomUUID(),
    ],
  );

  app = await createApp(database);
  await app.listen(0, '127.0.0.1');
  base = (await app.getUrl()) + '/api/v1';
});

after(async () => {
  if (!skip && household) {
    await database.query('DELETE FROM sale_items WHERE sale_id = ANY($1::text[])', [
      [saleId, canceledSaleId],
    ]);
    await database.query('DELETE FROM sales WHERE id=$1 AND household_id=$2', [
      canceledSaleId,
      household,
    ]);
    await database.query('DELETE FROM sales WHERE id=$1 AND household_id=$2', [
      saleId,
      household,
    ]);
    await database.query(
      'DELETE FROM products WHERE id=$1 AND household_id=$2',
      [productId, household],
    );
    await database.query('DELETE FROM ledger_entry WHERE household_id=$1', [
      household,
    ]);
    await database.query(
      'DELETE FROM ledger_household_lock WHERE household_id=$1',
      [household],
    );
  }
  if (app) await app.close();
  else await database.onModuleDestroy();
});

test(
  'real PostgreSQL Reports API isolates household data and applies the demo rules',
  { skip },
  async () => {
    const profit = await get('/reports/daily-profit?date=2026-12-20');
    assert.equal(profit.status, 200);
    assert.deepEqual(profit.body, {
      date: '2026-12-20',
      revenue_vnd: 800,
      expense_vnd: 250,
      profit_vnd: 550,
    });
    const otherHouse = await get(
      '/reports/daily-profit?date=2026-12-20',
      household + '-other',
    );
    assert.deepEqual(otherHouse.body, {
      date: '2026-12-20',
      revenue_vnd: 0,
      expense_vnd: 0,
      profit_vnd: 0,
    });

    const products = await get(
      '/reports/top-products?from=2026-12-02&to=2026-12-02&limit=10',
    );
    assert.equal(products.status, 200);
    assert.deepEqual(products.body.items, [
      {
        product_id: productId,
        name: 'Demo Rice',
        qty: 2,
        revenue_vnd: 170,
      },
    ]);

    const cashflow = await get(
      '/reports/cashflow?from=2026-12-20&to=2026-12-20',
    );
    assert.deepEqual(cashflow.body.items, [
      { date: '2026-12-20', inflow_vnd: 1000, outflow_vnd: 350 },
    ]);
  },
);
