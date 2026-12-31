const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { randomUUID } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { parse } = require('csv-parse/sync');
const { Client } = require('pg');
const { sign } = require('jsonwebtoken');

const backend = resolve(__dirname, '..');
const day = '2026-12-15';
const end = '2026-12-31';
const costs = {
  'TV-14': [800_000_000, 300_000_000],
  'TV-15': [],
  'TV-18': [400_000_000, 1_000_000_000],
  'TV-19': [500_000_000, 1_100_000_000],
};
const sectors = ['GOODS_DISTRIBUTION', 'SERVICE'];

function run(args) {
  const child = spawnSync(process.execPath, args, { cwd: backend, stdio: 'inherit' });
  if (child.error) throw child.error;
  assert.equal(child.status, 0, 'Regression process failed');
}

async function verifyDatabase() {
  assert.equal(process.argv[2], '--isolated-test-db', 'Confirm a disposable migrated database with --isolated-test-db');
  const url = new URL(process.env.QA_TAX_DATABASE_URL || '');
  assert.ok(['postgres:', 'postgresql:'].includes(url.protocol));
  assert.equal(url.hostname, '127.0.0.1');
  assert.equal(url.pathname, '/taxbook_sales_test');
  assert.ok(url.port && !['5432', '55434'].includes(url.port) && !url.search && !url.hash,
    'Use a dedicated loopback port besides 5432 and 55434, without URL options');
  const client = new Client({ connectionString: url.href });
  await client.connect();
  try {
    const { rows: [row] } = await client.query(`SELECT current_database() AS name,
      current_setting('server_version_num')::int / 10000 AS major,
      to_regclass('public.tax_draft_snapshot') IS NOT NULL AS snapshot,
      to_regclass('public.tax_demo_confirmation') IS NOT NULL AS confirmation,
      to_regclass('public.tax_prior_declaration') IS NOT NULL AS prior`);
    assert.deepEqual(row, { name: 'taxbook_sales_test', major: 16, snapshot: true, confirmation: true, prior: true });
  } finally {
    await client.end();
  }
  return url.href;
}

async function runHttp() {
  const { createApp } = require('../dist/app');
  const { Database } = require('../dist/common/database');
  const { LedgerService } = require('../dist/modules/ledger/ledger.service');
  const fixture = require('../../config/tax/fixtures/tax-params.2026.3-draft.fixture.json');
  const csv = readFileSync(resolve(backend, 'tests/fixtures/ba-tax-test-vectors.2026.3-draft.csv'));
  const vectors = new Map(parse(csv, { bom: true, from_line: 2 }).map(row => [row[0], row]));
  assert.deepEqual([...vectors.keys()], Array.from({ length: 19 }, (_, i) => 'TV-' + String(i + 1).padStart(2, '0')));

  const secret = randomUUID();
  process.env.JWT_SECRET = secret;
  const app = await createApp(new Database());
  try {
    await app.listen(0, '127.0.0.1');
    const base = (await app.getUrl()) + '/api/v1';
    async function call(household, role, path, status, body, key = randomUUID()) {
      const token = sign({ household_id: household, role }, secret, {
        subject: 'qa-ba-vectors', issuer: 'taxbook-pos', audience: 'taxbook-pos-api', expiresIn: '5m',
      });
      const headers = { authorization: 'Bearer ' + token };
      if (body !== undefined) Object.assign(headers, { 'content-type': 'application/json', 'idempotency-key': key });
      const response = await fetch(base + path, {
        method: body === undefined ? 'GET' : 'POST', headers,
        body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(15_000),
      });
      const data = await response.json();
      assert.ok([status].flat().includes(response.status), `${household} ${path}: ${response.status} ${JSON.stringify(data)}`);
      return data;
    }
    const admin = 'qa-ba-params-' + randomUUID();
    await call(admin, 'ADMIN', '/admin/tax-param-sets', [201, 409], fixture);
    const config = await call(admin, 'OWNER', '/tax/params?as_of=' + end, 200);
    assert.equal(config.version, fixture.version);
    assert.equal(config.status, 'DRAFT_UNVERIFIED');
    assert.equal(config.official, false);

    for (const [id, sectorCosts] of Object.entries(costs)) {
      const [, , , revenue, cost, bracket, vat, ratio, income] = vectors.get(id);
      const home = 'qa-' + id.toLowerCase() + '-' + randomUUID();
      const revenues = id === 'TV-15' ? [Number(revenue)] : [600_000_000, 900_000_000];
      const events = [];
      for (const [index, amount] of revenues.entries()) {
        const activity = sectors[index];
        const saleId = randomUUID();
        await app.get(LedgerService).recordSale(home, {
          sale_id: saleId, entry_date: day, sector_code: activity, amount_vnd: amount,
          payments: [{ method: 'CASH', amount_vnd: amount }],
        });
        events.push({ id: saleId, kind: 'SALE', activity_code: activity, amount_vnd: amount });
      }
      for (const [index, amount_vnd] of sectorCosts.entries()) {
        const sector_code = sectors[index];
        await call(home, 'OWNER', '/expenses', 201, {
          date: day, amount_vnd, category: 'QA', payment_method: 'BANK_TRANSFER',
          tax_details: { business_related: true, document_type: 'INVOICE',
            document_number: `${id}-${sector_code}`, expense_kind: 'ORDINARY', sector_code },
        });
      }
      const period = await call(home, 'OWNER', '/tax/periods', 201, {
        label: '2026-Q4', start_date: '2026-10-01', end_date: end,
      });
      const tax = '/tax/demo/periods/' + period.id;
      const snapshot = await call(home, 'ADMIN', tax + '/snapshot', 200, {});
      assert.equal(snapshot.totals.revenue_vnd, Number(revenue));
      assert.equal(snapshot.totals.expense_vnd, Number(cost));
      if (id === 'TV-14') {
        const payload = { snapshot_id: snapshot.id, parameter_id: snapshot.param_set_id, calculation_input: {
          as_of: end, pit_method: 'RATIO', ytd_revenue_by_activity: {}, ytd_eligible_expense_by_activity: {},
          period_expenses: [], period_revenue_events: events, previously_declared_vat_vnd: 0, previously_declared_pit_vnd: 0,
        } };
        const rejected = await call(home, 'ADMIN', tax + '/calculate', 409, {
          ...payload, calculation_input: { ...payload.calculation_input, period_revenue_events: events.slice(1) },
        });
        assert.equal(rejected.error.code, 'SNAPSHOT_INPUT_MISMATCH');
        const matched = await call(home, 'ADMIN', tax + '/calculate', 200, payload);
        assert.equal(matched.calculation.pit_due_vnd, Number(ratio));
        console.log('TV-14 ADMIN: mismatched revenue -> 409, exact snapshot revenue -> 200');
      }

      let preview;
      for (const [method, expected] of [['RATIO', ratio], ['INCOME', income]]) {
        if (expected === '') continue;
        preview = await call(home, 'OWNER', tax + '/calculate', 200, { pit_method: method });
        const calculation = preview.calculation;
        assert.equal(preview.official, false);
        assert.equal(calculation.bracket_code, bracket);
        assert.equal(calculation.vat_due_vnd, Number(vat));
        assert.equal(calculation.pit_due_vnd, Number(expected));
        assert.equal(calculation.revenue_ytd_vnd, Number(revenue));
        if (method === 'INCOME') assert.equal(calculation.eligible_expense_ytd_vnd, Number(cost));
        assert.equal(calculation.previously_declared_vat_vnd, 0);
        assert.equal(calculation.previously_declared_pit_vnd, 0);
        assert.deepEqual(Object.fromEntries(calculation.activity_lines.filter(line => line.period_revenue_vnd !== 0).map(line =>
          [line.industry_group, line.period_revenue_vnd])), Object.fromEntries(revenues.map((amt, i) => [sectors[i], amt])));
        console.log(`${id} ${method}: VAT=${calculation.vat_due_vnd} PIT=${calculation.pit_due_vnd}`);
      }
      const payload = { pit_method: preview.calculation.pit_method, source_revision: preview.source_revision };
      const key = randomUUID();
      const confirmed = await call(home, 'ACCOUNTANT', tax + '/confirm', 200, payload, key);
      assert.equal(confirmed.status, 'DEMO_CONFIRMED');
      assert.equal(confirmed.official, false);
      assert.deepEqual(await call(home, 'ACCOUNTANT', tax + '/confirm', 200, payload, key), confirmed);
      const saved = await call(home, 'OWNER', '/tax/periods/' + period.id, 200);
      const readSnapshot = await call(home, 'ADMIN', '/tax/demo/snapshots/' + confirmed.snapshot_id, 200);
      assert.equal(saved.confirmation_status, 'DEMO_CONFIRMED');
      assert.equal(saved.official, false);
      assert.equal(saved.vat_vnd, confirmed.calculation.vat_due_vnd);
      assert.equal(saved.pit_vnd, confirmed.calculation.pit_due_vnd);
      assert.equal(readSnapshot.totals.revenue_vnd, Number(revenue));
      assert.equal(readSnapshot.source_revision, confirmed.source_revision);
      console.log(`${id} confirmed: household=${home}, period=${period.id}, snapshot=${confirmed.snapshot_id}`);
    }
  } finally {
    await app.close();
  }
}

async function main() {
  process.env.DATABASE_URL = await verifyDatabase();
  process.env.NODE_ENV = 'test';
  process.env.TAX_DEMO_ENABLED = 'true';
  process.env.TAX_DEMO_READ_VERSION = '2026.3-draft';
  process.env.TAX_CONFIG_DIR = resolve(backend, '../config/tax');
  process.chdir(backend);
  run(['--test', '--test-name-pattern=2026.3-draft', 'dist/modules/tax/tax-engine-v2.test.js']);
  run(['--experimental-vm-modules', 'node_modules/jest/bin/jest.js', '--runInBand',
    '--runTestsByPath', 'src/modules/tax/ba-review.integration.spec.ts', '--testNamePattern=TV-16/17.*2026.3-draft']);
  await runHttp();
}

main().catch(error => { console.error(error.stack); process.exitCode = 1; });
