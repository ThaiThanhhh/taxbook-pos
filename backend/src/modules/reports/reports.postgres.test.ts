import 'reflect-metadata';
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { sign } from 'jsonwebtoken';
import { INestApplication } from '@nestjs/common';
import { Database } from '../../common/database';
import { createApp } from '../../app';
import { LedgerService } from '../ledger/ledger.service';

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
    await database.query('DELETE FROM expense WHERE household_id=$1', [household]);
    await database.query('DELETE FROM ledger_idempotency WHERE household_id=$1', [household]);
    await database.query(
      'DELETE FROM ledger_sale_refund WHERE household_id=$1',
      [household],
    );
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
      { date: '2026-12-20', inflow_vnd: 1000, outflow_vnd: 100, cash_inflow_vnd: 1000, cash_outflow_vnd: 0, bank_inflow_vnd: 0, bank_outflow_vnd: 0, other_inflow_vnd: 0, other_outflow_vnd: 100 },
    ]);
  },
);

test('manual expense payments reach Cashflow once while Daily Profit reads only expense entries', { skip }, async () => {
  const day = '2026-12-28';
  const returnedOn = '2026-12-29';
  const create = async (amount: number, key: string, payment_method?: 'CASH' | 'BANK_TRANSFER') => {
    const response = await fetch(`${base}/expenses`, { method: 'POST', headers: {
      authorization: `Bearer ${token()}`, 'content-type': 'application/json', 'Idempotency-Key': key,
    }, body: JSON.stringify({ date: day, amount_vnd: amount, category: 'supplies', payment_method }) });
    return { status: response.status, body: await response.json() as any };
  };
  const cashKey = randomUUID();
  const cash = await create(100, cashKey, 'CASH');
  const transfer = await create(200, randomUUID(), 'BANK_TRANSFER');
  const unsettled = await create(300, randomUUID());
  assert.deepEqual([cash.status, transfer.status, unsettled.status], [201, 201, 201]);
  assert.equal(cash.body.payment_method, 'CASH');
  assert.equal(transfer.body.payment_method, 'BANK_TRANSFER');
  assert.equal(Object.hasOwn(unsettled.body, 'payment_method'), false);
  assert.deepEqual(await create(100, cashKey, 'CASH'), cash);
  assert.equal((await create(100, cashKey, 'BANK_TRANSFER')).status, 409);

  const flowPath = `/reports/cashflow?from=${day}&to=${returnedOn}`;
  const profitPath = `/reports/daily-profit?date=${day}`;
  assert.deepEqual(await get(profitPath), { status: 200, body: { date: day, revenue_vnd: 0, expense_vnd: 600, profit_vnd: -600 } });
  assert.deepEqual(await get(flowPath), { status: 200, body: { items: [{ date: day, inflow_vnd: 0, outflow_vnd: 300, cash_inflow_vnd: 0, cash_outflow_vnd: 100, bank_inflow_vnd: 0, bank_outflow_vnd: 200, other_inflow_vnd: 0, other_outflow_vnd: 0 }] } });
  assert.deepEqual(await get(flowPath, household + '-other'), { status: 200, body: { items: [] } });
  const { rows } = await database.query(`SELECT type, amount_vnd::int, ref_type, ref_id FROM ledger_entry
    WHERE household_id=$1 AND entry_date=$2 ORDER BY type, amount_vnd`, [household, day]);
  assert.deepEqual(rows, [
    { type: 'BANK', amount_vnd: -200, ref_type: 'EXPENSE_PAYMENT', ref_id: transfer.body.id },
    { type: 'CASH', amount_vnd: -100, ref_type: 'EXPENSE_PAYMENT', ref_id: cash.body.id },
    { type: 'EXPENSE', amount_vnd: 100, ref_type: 'EXPENSE', ref_id: cash.body.id },
    { type: 'EXPENSE', amount_vnd: 200, ref_type: 'EXPENSE', ref_id: transfer.body.id },
    { type: 'EXPENSE', amount_vnd: 300, ref_type: 'EXPENSE', ref_id: unsettled.body.id },
  ]);
  // Signed fixture entries demonstrate Reports behavior without defining a cancellation API.
  await database.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
    VALUES ($1,$2,'EXPENSE',$3,'EXPENSE',-200,'REPORT_TEST_EXPENSE_REVERSAL',$4)`, [randomUUID(), household, day, transfer.body.id]);
  assert.equal((await get(profitPath)).body.expense_vnd, 400);
  assert.deepEqual((await get(flowPath)).body.items, [{ date: day, inflow_vnd: 0, outflow_vnd: 300, cash_inflow_vnd: 0, cash_outflow_vnd: 100, bank_inflow_vnd: 0, bank_outflow_vnd: 200, other_inflow_vnd: 0, other_outflow_vnd: 0 }]);
  await database.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
    VALUES ($1,$2,'BANK',$3,'BANK',200,'REPORT_TEST_EXPENSE_RETURN',$4)`, [randomUUID(), household, returnedOn, transfer.body.id]);
  assert.deepEqual((await get(flowPath)).body.items, [
    { date: day, inflow_vnd: 0, outflow_vnd: 300, cash_inflow_vnd: 0, cash_outflow_vnd: 100, bank_inflow_vnd: 0, bank_outflow_vnd: 200, other_inflow_vnd: 0, other_outflow_vnd: 0 },
    { date: returnedOn, inflow_vnd: 200, outflow_vnd: 0, cash_inflow_vnd: 0, cash_outflow_vnd: 0, bank_inflow_vnd: 0, bank_outflow_vnd: 0, other_inflow_vnd: 200, other_outflow_vnd: 0 },
  ]);
});

test(
  'cashflow counts payment refunds and reversals once and excludes unsettled expense',
  { skip },
  async () => {
    const ledger = app.get(LedgerService);
    const sale = 'cashflow-' + randomUUID();
    const sector = 'GOODS_DISTRIBUTION';
    const day = '2026-12-24';
    await ledger.recordSale(household, {
      sale_id: sale,
      entry_date: day,
      amount_vnd: 1000,
      sector_code: sector,
      sector_amounts: [{ sector_code: sector, amount_vnd: 1000 }],
      payments: [
        { method: 'CASH', amount_vnd: 500 },
        { method: 'QR_TRANSFER', amount_vnd: 400 },
        { method: 'CARD', amount_vnd: 100 },
      ],
    });
    const refund = {
      refund_id: randomUUID(),
      sale_id: sale,
      entry_date: '2026-12-25',
      amount_vnd: 150,
      sector_amounts: [{ sector_code: sector, amount_vnd: 150 }],
      payments: [{ method: 'QR_TRANSFER' as const, amount_vnd: 150 }],
      reason: 'Cashflow integration test',
    };
    assert.equal((await ledger.refundSale(household, refund)).duplicate, false);
    assert.equal((await ledger.refundSale(household, refund)).duplicate, true);
    assert.equal(
      (await ledger.reverseSale(household, sale, 'Cashflow integration test'))
        .duplicate,
      false,
    );
    assert.equal(
      (await ledger.reverseSale(household, sale, 'Cashflow integration test'))
        .duplicate,
      true,
    );
    await database.query(
      `INSERT INTO ledger_entry(id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
    VALUES ($1,$2,'EXPENSE','2026-12-26','EXPENSE',300,'REPORT_TEST',$3),
           ($4,$2,'EXPENSE','2026-12-27','EXPENSE',-100,'REPORT_REVERSAL',$3)`,
      [randomUUID(), household, sale, randomUUID()],
    );

    const path = '/reports/cashflow?from=2026-12-24&to=2026-12-27';
    assert.deepEqual(await get(path), {
      status: 200,
      body: {
        items: [
          { date: day, inflow_vnd: 1000, outflow_vnd: 850, cash_inflow_vnd: 500, cash_outflow_vnd: 500, bank_inflow_vnd: 400, bank_outflow_vnd: 250, other_inflow_vnd: 100, other_outflow_vnd: 100 },
          { date: '2026-12-25', inflow_vnd: 0, outflow_vnd: 150, cash_inflow_vnd: 0, cash_outflow_vnd: 0, bank_inflow_vnd: 0, bank_outflow_vnd: 150, other_inflow_vnd: 0, other_outflow_vnd: 0 },
        ],
      },
    });
    assert.deepEqual(await get(path, household + '-other'), {
      status: 200,
      body: { items: [] },
    });
    assert.deepEqual(
      await get('/reports/cashflow?from=2026-12-26&to=2026-12-27'),
      { status: 200, body: { items: [] } },
    );
    for (const invalid of [
      'from=2026-02-30&to=2026-03-01',
      'from=2026-12-27&to=2026-12-24',
      'to=2026-12-24',
    ]) {
      assert.equal((await get('/reports/cashflow?' + invalid)).status, 422);
    }
    for (const headers of [undefined, { authorization: 'Bearer invalid' }]) {
      const rejected = await fetch(base + path, { headers });
      assert.equal(rejected.status, 401);
      assert.equal(
        ((await rejected.json()) as { error: { code: string } }).error.code,
        'UNAUTHENTICATED',
      );
    }
  },
);
