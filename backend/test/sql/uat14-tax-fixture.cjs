const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { sign } = require('jsonwebtoken');
const { Client } = require('pg');
const { buildDraftFilingReminderPlan } = require('../../dist/modules/tax/tax-filing-calendar');

const household = 'report-house-a';
const version = '2026.2-draft-uat14';
const base = 'http://127.0.0.1:3000/api/v1';
const activity = 'GOODS_DISTRIBUTION';
const keys = {
  parameter: '87686571-5c51-49f8-83a1-682b50111014',
  period: '87686571-5c51-49f8-83a1-682b50112014',
  confirmation: '87686571-5c51-49f8-83a1-682b50113014',
};

function token(role, scope) {
  return sign({ household_id: scope, role }, process.env.JWT_SECRET, {
    algorithm: 'HS256',
    issuer: process.env.JWT_ISSUER ?? 'taxbook-pos',
    audience: process.env.JWT_AUDIENCE ?? 'taxbook-pos-api',
    expiresIn: '5m',
  });
}

async function request(path, { role = 'ADMIN', scope = household, body, key, expected = 200 } = {}) {
  const headers = { authorization: 'Bearer ' + token(role, scope) };
  if (key) headers['idempotency-key'] = key;
  if (body) headers['content-type'] = 'application/json';
  const response = await fetch(base + path, {
    method: body ? 'POST' : 'GET',
    headers, body: body && JSON.stringify(body), signal: AbortSignal.timeout(10_000),
  });
  const result = await response.json();
  assert.equal(response.status, expected, `${path}: ${result.error?.code ?? 'unexpected status'}`);
  return result;
}

async function main() {
  assert.equal(process.env.NODE_ENV, 'development');
  assert.equal(process.env.TAX_DEMO_ENABLED, 'true');
  assert.equal(process.env.TAX_DEMO_READ_VERSION, version);
  const url = new URL(process.env.DATABASE_URL);
  assert.ok(['postgres:', 'postgresql:'].includes(url.protocol));
  assert.equal(url.hostname, '127.0.0.1');
  assert.equal(url.port, '5432');
  assert.equal(url.pathname, '/taxbook_sales_test');
  const database = new Client({ connectionString: url.href });
  await database.connect();
  let totals;
  try {
    const result = await database.query(`SELECT COALESCE(SUM(amount_vnd),0)::text AS annual,
      COALESCE(SUM(amount_vnd) FILTER (WHERE entry_date >= '2026-12-01'),0)::text AS december
      FROM ledger_entry WHERE household_id=$1 AND type='REVENUE'
        AND entry_date BETWEEN '2026-01-01' AND '2026-12-31'`, [household]);
    totals = { annual: Number(result.rows[0].annual), december: Number(result.rows[0].december) };
    assert.ok(Number.isSafeInteger(totals.annual) && totals.annual > 0);
    assert.ok(Number.isSafeInteger(totals.december) && totals.december > 0 && totals.annual >= totals.december);
  } finally { await database.end(); }

  const fixture = JSON.parse(readFileSync('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json', 'utf8'));
  const parameter = await request('/admin/tax-param-sets', {
    body: { ...fixture, version }, key: keys.parameter, expected: 201,
  });
  assert.equal(parameter.status, 'DRAFT_UNVERIFIED');
  assert.equal(parameter.approved_by, null);
  assert.equal(parameter.official, false);
  const period = await request('/tax/periods', {
    role: 'OWNER', body: { label: '2026-12', start_date: '2026-12-01', end_date: '2026-12-31' },
    key: keys.period, expected: 201,
  });
  const scope = '/tax/demo/periods/' + period.id;
  await request('/tax/periods/' + period.id + '/parameter', { body: { parameter_id: parameter.id } });
  const snapshot = await request(scope + '/snapshot', { body: {} });
  assert.equal(snapshot.totals.revenue_vnd, totals.december);
  const priorRevenue = totals.annual - totals.december;
  // The Reports fixture has one synthetic retail activity. Ledger determines the
  // net posted revenue and the tax engine determines the resulting amounts.
  const body = { snapshot_id: snapshot.id, parameter_id: parameter.id, calculation_input: {
    as_of: '2026-12-31', pit_method: 'RATIO',
    ytd_revenue_by_activity: priorRevenue ? { [activity]: priorRevenue } : {},
    ytd_eligible_expense_by_activity: {}, period_expenses: [],
    period_revenue_events: [{
      id: 'uat14-posted-net-revenue', activity_code: activity, kind: 'SALE', amount_vnd: totals.december,
    }],
    previously_declared_vat_vnd: 0, previously_declared_pit_vnd: 0,
  } };
  const preview = await request(scope + '/calculate', { body });
  assert.equal(preview.official, false);
  assert.equal(preview.calculation.revenue_ytd_vnd, totals.annual);
  const { official } = await request(scope + '/confirm', { body, key: keys.confirmation });
  assert.equal(official, false);

  const [filing] = buildDraftFilingReminderPlan({
    annualRevenueVnd: totals.annual, periodEnd: '2026-12-31', pitMethod: 'RATIO', holidays: [],
  }).filing;
  const reminder = await request('/tax/demo/reminders', { expected: 201, body: {
    parameter_id: parameter.id, filing_period: filing.filing_period, period_label: filing.period_label,
    due_on: filing.due_on, days_before: filing.days_before[0], timezone: 'Asia/Ho_Chi_Minh',
  } });
  const params = await request('/tax/params?as_of=2026-12-20', { role: 'OWNER' });
  assert.equal(params.id, parameter.id);
  assert.equal(params.approved_by, null);
  assert.equal(params.official, false);
  const periods = await request('/tax/periods', { role: 'OWNER' });
  const listedPeriod = periods.items.find(item => item.id === period.id);
  assert.equal(listedPeriod?.revenue_vnd, totals.december);
  assert.equal(listedPeriod.ytd_revenue_vnd, totals.annual);
  assert.equal(listedPeriod.vat_vnd, preview.calculation.vat_due_vnd);
  assert.equal(listedPeriod.pit_vnd, preview.calculation.pit_due_vnd);
  assert.equal(listedPeriod.official, false);
  const reminders = await request('/tax/demo/reminders', { role: 'OWNER' });
  const listedReminder = reminders.items.find(item => item.id === reminder.id);
  assert.equal(listedReminder?.parameter_id, parameter.id);
  assert.equal(listedReminder.official, false);
  assert.equal(listedReminder.delivered, false);
  for (const path of ['/tax/periods', '/tax/demo/reminders']) {
    const other = await request(path, { role: 'OWNER', scope: 'uat14-fixture-empty-household' });
    assert.deepEqual(other.items, []);
  }
  console.log(JSON.stringify({ parameter: { id: params.id, version: params.version, status: params.status },
    period: listedPeriod, reminder: listedReminder, reminderCreatedNow: reminder.created_now }, null, 2));
}

main().catch(error => { console.error(error.message); process.exitCode = 1; });
