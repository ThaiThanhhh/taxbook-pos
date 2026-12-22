import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { PGlite } from '@electric-sql/pglite';
import { QueryResult, QueryResultRow } from 'pg';
import { Database, SqlClient } from '../../common/database';
import { LedgerSummaryService } from '../ledger/ledger-summary.service';
import { TaxPeriodService } from './tax-period.service';
import { TaxDemoService } from './tax-demo';
import { TaxParams } from './tax-params';

class DemoDatabase extends Database {
  readonly engine = new PGlite();
  override async query<T extends QueryResultRow = QueryResultRow>(sql: string, values?: unknown[]): Promise<QueryResult<T>> {
    const result = await this.engine.query<T>(sql, values);
    return { rows: result.rows, command: result.command ?? 'SELECT', rowCount: result.affectedRows ?? null, oid: 0, fields: [] };
  }
  override async transaction<T>(work: (client: SqlClient) => Promise<T>) {
    return this.engine.transaction(client => work({
      query: async <R extends QueryResultRow>(sql: string, values?: unknown[]) => {
        const result = await client.query<R>(sql, values);
        return { rows: result.rows };
      },
    }));
  }
  override async onModuleDestroy() { await this.engine.close(); await super.onModuleDestroy(); }
}

const database = new DemoDatabase();
const service = new TaxDemoService(database);
const periods = new TaxPeriodService(database, new LedgerSummaryService(database));
const params: TaxParams = {
  version: 'fixture-v10', status: 'DRAFT_UNVERIFIED', effective_from: '2026-01-01', threshold_vnd: 0,
  vat_base: 'FULL_REVENUE', pit_methods: ['RATIO_REVENUE'], filing_period: 'TO_BE_CONFIRMED',
  rates: { GOODS_DISTRIBUTION: { vat: 0.01, pit_revenue: 0.005 }, SERVICE: { vat: 0.05, pit_revenue: 0.02 },
    PRODUCTION_TRANSPORT: { vat: 0.03, pit_revenue: 0.015 }, RENTAL_AGENT: { vat: 0.05, pit_revenue: 0.05 },
    DIGITAL_CONTENT: { vat: 0.05, pit_revenue: 0.05 }, OTHER: { vat: 0.02, pit_revenue: 0.01 } },
  legal_basis: ['UNAPPROVED_TEST_FIXTURE'],
};
const bases = [{ sector_code: 'SERVICE', vat_base_vnd: 100_000, pit_base_vnd: 100_000 }];
const originalEnv = { mode: process.env.NODE_ENV, enabled: process.env.TAX_DEMO_ENABLED, url: process.env.DATABASE_URL };
const ids = { period: randomUUID(), parameter: randomUUID() };
const principal = { household_id: 'demo-confirm-house', role: 'ADMIN' as const };

before(async () => {
  process.env.NODE_ENV = 'test';
  process.env.TAX_DEMO_ENABLED = 'true';
  process.env.DATABASE_URL = 'postgresql://127.0.0.1/taxbook_sales_test';
  for (const module of ['ledger', 'tax']) {
    await database.engine.exec(await readFile(resolve('src/modules', module, 'schema.sql'), 'utf8'));
  }
  await database.engine.exec(await readFile(resolve('migrations/proposals/tax-draft-snapshot.sql'), 'utf8'));
  await database.engine.exec(await readFile(resolve('migrations/proposals/tax-demo-confirmation.sql'), 'utf8'));
  await database.query(`INSERT INTO tax_param_set(id,version,effective_from,status,payload)
    VALUES ($1,$2,$3,'DRAFT_UNVERIFIED',$4::jsonb)`,
  [ids.parameter, params.version, params.effective_from, JSON.stringify(params)]);
  await database.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,param_set_id)
    VALUES ($1,$2,'fixture','2026-12-01','2026-12-31',$3)`, [ids.period, principal.household_id, ids.parameter]);
});
after(async () => {
  await database.onModuleDestroy();
  if (originalEnv.mode === undefined) delete process.env.NODE_ENV; else process.env.NODE_ENV = originalEnv.mode;
  if (originalEnv.enabled === undefined) delete process.env.TAX_DEMO_ENABLED; else process.env.TAX_DEMO_ENABLED = originalEnv.enabled;
  if (originalEnv.url === undefined) delete process.env.DATABASE_URL; else process.env.DATABASE_URL = originalEnv.url;
});

test('sandbox confirm persists once, exact replay is stable, and a different payload cannot reuse the key', async () => {
  const pendingReminder = await service.createReminder(principal, { parameter_id: ids.parameter, filing_period: 'YEAR',
    period_label: 'fixture', due_on: '2027-01-31', days_before: 7, timezone: 'Asia/Ho_Chi_Minh' }) as { id: string };
  const snapshot = await periods.prepareSnapshot(principal.household_id, ids.period);
  const key = randomUUID();
  const input = { period_id: ids.period, snapshot_id: snapshot.id, parameter_id: ids.parameter, bases };
  const first = await service.confirmPeriod(principal, input, key);
  const replay = await service.confirmPeriod(principal, input, key);
  assert.deepEqual(replay, first);
  assert.equal((first as { confirmed: boolean }).confirmed, true);
  assert.equal((first as { official: boolean }).official, false);
  const exportData = await service.readReturnDraft(principal, ids.period);
  assert.equal(exportData.household_id, principal.household_id);
  assert.equal(exportData.period_id, ids.period);
  assert.equal(exportData.revenue_vnd, 0);
  await assert.rejects(() => service.readReturnDraft({ ...principal, household_id: 'other-house' }, ids.period), /Confirmed demo draft not found/);
  await assert.rejects(() => service.readReturnDraft({ ...principal, role: 'OWNER' }, ids.period), /Forbidden/);
  assert.equal((await database.query('SELECT count(*)::int AS n FROM tax_demo_confirmation')).rows[0].n, 1);
  const audit = await database.query<{ action: string; details: { snapshot_id: string } }>(
    "SELECT action,details FROM tax_period_audit WHERE period_id=$1 AND action='DEMO_TAX_CONFIRMED'", [ids.period]);
  assert.equal(audit.rows.length, 1);
  assert.equal(audit.rows[0].details.snapshot_id, snapshot.id);
  assert.equal((await service.listReminders(principal)).items.find(item => item.id === pendingReminder.id)?.status, 'COMPLETED');
  await assert.rejects(() => service.confirmPeriod(principal, { ...input, bases: [{ ...bases[0], vat_base_vnd: 200_000 }] }, key),
    /Idempotency key reused with different input/);
});

test('a confirmed demo period rejects a second decision, cross-household access, and Ledger mutations', async () => {
  const snapshot = (await database.query<{ id: string }>('SELECT id FROM tax_draft_snapshot WHERE period_id=$1', [ids.period])).rows[0];
  await assert.rejects(() => service.confirmPeriod({ ...principal, household_id: 'other-house' },
    { period_id: ids.period, snapshot_id: snapshot.id, parameter_id: ids.parameter, bases }, randomUUID()), /Tax period not found/);
  await assert.rejects(() => service.confirmPeriod(principal,
    { period_id: ids.period, snapshot_id: snapshot.id, parameter_id: ids.parameter, bases: [{ ...bases[0], pit_base_vnd: 120_000 }] }, randomUUID()),
  error => (error as { response?: { code?: string } }).response?.code === 'PERIOD_LOCKED');
  await assert.rejects(() => database.query(`INSERT INTO ledger_entry
    (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
    VALUES ($1,$2,'CASH','2026-12-20','EXPENSE',100,'EXPENSE','after-confirm')`, [randomUUID(), principal.household_id]),
  /Demo-confirmed period is locked/);
  await assert.rejects(() => database.query('DELETE FROM tax_demo_confirmation WHERE period_id=$1', [ids.period]), /Demo confirmation is immutable/);
});

test('concurrent demo confirmations serialize at the household lock and commit exactly one period decision', async () => {
  const periodId = randomUUID();
  const household = 'concurrent-demo-house';
  await database.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,param_set_id)
    VALUES ($1,$2,'concurrent-fixture','2026-12-01','2026-12-31',$3)`, [periodId, household, ids.parameter]);
  const snapshot = await periods.prepareSnapshot(household, periodId);
  const input = { period_id: periodId, snapshot_id: snapshot.id, parameter_id: ids.parameter, bases };
  const attempts = await Promise.allSettled(Array.from({ length: 6 }, () =>
    service.confirmPeriod({ ...principal, household_id: household }, input, randomUUID())));
  assert.equal(attempts.filter(result => result.status === 'fulfilled').length, 6);
  const responses = attempts.filter(result => result.status === 'fulfilled').map(result => result.value);
  assert.equal(new Set(responses.map(response => (response as { id: string }).id)).size, 1);
  assert.equal((await database.query('SELECT count(*)::int AS n FROM tax_demo_confirmation WHERE period_id=$1', [periodId])).rows[0].n, 1);
});

test('calculation failure rolls the confirm transaction back without a confirmation row', async () => {
  const periodId = randomUUID();
  const household = 'rollback-demo-house';
  await database.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,param_set_id)
    VALUES ($1,$2,'rollback-fixture','2026-12-01','2026-12-31',$3)`, [periodId, household, ids.parameter]);
  const snapshot = await periods.prepareSnapshot(household, periodId);
  await assert.rejects(() => service.confirmPeriod({ ...principal, household_id: household }, {
    period_id: periodId, snapshot_id: snapshot.id, parameter_id: ids.parameter,
    bases: [{ ...bases[0], vat_base_vnd: -1 }],
  }, randomUUID()));
  assert.equal((await database.query('SELECT count(*)::int AS n FROM tax_demo_confirmation WHERE period_id=$1', [periodId])).rows[0].n, 0);
});

test('sandbox annual threshold alerts are deduplicated and reminder schedules remain household scoped', async () => {
  const household = 'demo-alert-house';
  const revenueRow = (ref: string, amount: number) => database.query(`INSERT INTO ledger_entry
    (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
    VALUES ($1,$2,'REVENUE','2026-06-01','REVENUE',$3,'SALE',$4)`, [randomUUID(), household, amount, ref]);
  await revenueRow('below-80', 850_000);
  const input = { parameter_id: ids.parameter, tax_year: 2026, threshold_vnd: 1_000_000,
    threshold_ratios_percent: [80, 100], bracket_boundaries_vnd: [1_000_001] };
  const first = await service.createThresholdAlerts({ ...principal, household_id: household }, input);
  assert.deepEqual(first.items.map((item: { alert_level: string }) => item.alert_level), ['AT_80_PERCENT']);
  assert.equal(first.items[0].created_now, true);
  const replay = await service.createThresholdAlerts({ ...principal, household_id: household }, input);
  assert.equal(replay.items.length, 1); assert.equal(replay.items[0].created_now, false);
  await revenueRow('at-100', 150_000);
  const at100 = await service.createThresholdAlerts({ ...principal, household_id: household }, input);
  assert.deepEqual(at100.items.filter((item: { alert_level: string }) => item.alert_level.startsWith('AT_'))
    .map((item: { alert_level: string }) => item.alert_level).sort(), ['AT_100_PERCENT', 'AT_80_PERCENT']);
  await revenueRow('above-100', 1);
  const above = await service.createThresholdAlerts({ ...principal, household_id: household }, input);
  assert.equal(above.items.some((item: { alert_level: string }) => item.alert_level === 'ABOVE_100_PERCENT'), true);
  assert.equal(above.items.some((item: { alert_level: string }) => item.alert_level === 'BRACKET_CHANGED'), true);
  assert.equal((await service.createThresholdAlerts({ ...principal, household_id: 'other-alert-house' }, input)).items.length, 0);
  await database.query("DELETE FROM ledger_entry WHERE ref_id='above-100'");
  const afterRefund = await service.createThresholdAlerts({ ...principal, household_id: household }, input);
  assert.equal(afterRefund.items.find((item: { alert_level: string }) => item.alert_level === 'ABOVE_100_PERCENT')?.status, 'CLOSED');
  assert.equal((await service.listThresholdAlerts({ ...principal, household_id: household })).items.length, afterRefund.items.length);
  await revenueRow('above-100', 1);
  const afterRebound = await service.createThresholdAlerts({ ...principal, household_id: household }, input);
  const reopened = afterRebound.items.find((item: { alert_level: string }) => item.alert_level === 'ABOVE_100_PERCENT');
  assert.equal(reopened?.status, 'OPEN'); assert.equal(reopened?.created_now, true);
  assert.equal(afterRebound.items.filter((item: { alert_level: string }) => item.alert_level === 'BRACKET_CHANGED').length, 3);
  const history = await service.listThresholdAlertHistory({ ...principal, household_id: household });
  assert.deepEqual(history.items.filter(item => item.alert_id === reopened?.id).map(item => item.action), ['CREATED', 'CLOSED', 'REOPENED']);
  assert.equal(history.items.filter(item => afterRebound.items.some(alert => alert.alert_level === 'BRACKET_CHANGED' && alert.id === item.alert_id)).length, 3);

  const reminderInput = { parameter_id: ids.parameter, filing_period: 'QUARTER' as const, period_label: '2026-Q4',
    due_on: '2027-01-30', days_before: 7, days_before_list: [7, 3, 1], timezone: 'Asia/Ho_Chi_Minh' };
  const scheduled = await service.createReminder({ ...principal, household_id: household }, reminderInput) as {
    items: Array<{ id: string; days_before: number; remind_on: string }>; delivered: boolean;
  };
  assert.equal(scheduled.items.length, 3);
  assert.equal(scheduled.items.find(item => item.days_before === 7)?.remind_on, '2027-01-23'); assert.equal(scheduled.delivered, false);
  const sameSchedule = await service.createReminder({ ...principal, household_id: household }, reminderInput) as {
    items: Array<{ id: string; created_now: boolean }>;
  };
  assert.equal(sameSchedule.items.length, 3); assert.equal(sameSchedule.items.every(item => !item.created_now), true);
  await assert.rejects(() => service.createReminder({ ...principal, household_id: household },
    { ...reminderInput, due_on: '2027-02-01' }), error => (error as { response?: { code?: string } }).response?.code === 'REMINDER_SCHEDULE_EXISTS');
  const listed = await service.listReminders({ ...principal, household_id: household });
  assert.equal(listed.items.length, 3);
  await service.completeReminder({ ...principal, household_id: household }, scheduled.items[0].id);
  assert.equal((await service.listReminders({ ...principal, household_id: household })).items.filter(item => item.status === 'COMPLETED').length, 1);
  await assert.rejects(() => service.completeReminder({ ...principal, household_id: 'other-alert-house' }, scheduled.items[1].id), /Demo reminder not found/);
  const holidaySchedule = await service.createReminder({ ...principal, household_id: household }, {
    ...reminderInput, period_label: '2027-01', due_on: '2027-01-12', days_before: 0, days_before_list: [0],
    holidays: ['2027-01-12', '2027-01-13'], holiday_adjustment: 'NEXT_CONFIGURED_BUSINESS_DAY',
  }) as { items: Array<{ remind_on: string }> };
  assert.equal(holidaySchedule.items[0].remind_on, '2027-01-14');
  assert.equal((await service.listReminders({ ...principal, household_id: 'other-alert-house' })).items.length, 0);
});

test('configured alert ratios do not use fixed percentage thresholds and new-household alerts are idempotent', async () => {
  const household = 'draft-config-alert-house';
  await database.query(`INSERT INTO ledger_entry(id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
    VALUES ($1,$2,'REVENUE','2026-06-01','REVENUE',250,'SALE','custom-ratio')`, [randomUUID(), household]);
  const input = { parameter_id: ids.parameter, tax_year: 2026, threshold_vnd: 1_000,
    threshold_ratios_percent: [25], household_established_on: new Date().toISOString().slice(0, 10), new_household_grace_days: 3 };
  const result = await service.createThresholdAlerts({ ...principal, household_id: household }, input);
  assert.equal(result.items.some((item: { alert_level: string }) => item.alert_level === 'AT_25_PERCENT'), true);
  assert.equal(result.items.some((item: { alert_level: string }) => item.alert_level === 'NEW_HOUSEHOLD'), true);
  const replay = await service.createThresholdAlerts({ ...principal, household_id: household }, input);
  assert.equal(replay.items.filter((item: { alert_level: string }) => item.alert_level === 'NEW_HOUSEHOLD').length, 1);
});

test('BA v2 configured alert and reminder APIs use annual Ledger totals and keep all outputs draft-only', async () => {
  const household = 'ba-v2-calendar-house';
  await database.query(`INSERT INTO ledger_entry(id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
    VALUES ($1,$2,'REVENUE','2026-12-30','REVENUE',1500000000,'SALE','ba-v2-sale')`, [randomUUID(), household]);
  const alerts = await service.createBaV2ThresholdAlerts({ ...principal, household_id: household },
    { parameter_id: ids.parameter, tax_year: 2026 });
  assert.equal(alerts.policy_version, '2026.2-draft');
  assert.equal(alerts.revenue_vnd, '1500000000');
  assert.equal(alerts.items.some(item => item.alert_level === 'AT_80_PERCENT' && item.status === 'OPEN'), true);
  assert.equal(alerts.items.some(item => item.alert_level === 'AT_100_PERCENT' && item.status === 'OPEN'), true);
  const reminders = await service.createBaV2ReminderSchedule({ ...principal, household_id: household }, {
    parameter_id: ids.parameter, period_end: '2026-12-31', timezone: 'Asia/Ho_Chi_Minh', pit_method: 'RATIO',
  });
  assert.equal(reminders.policy_version, '2026.2-draft');
  assert.equal(reminders.bracket_code, 'B1');
  assert.equal(reminders.annual_revenue_vnd, '1500000000');
  assert.equal(reminders.schedules[0].due_on, '2027-02-01');
  assert.deepEqual(reminders.schedules[0].reminder_records.map(item => item.days_before), [7, 3, 1]);
  assert.equal(reminders.delivered, false);
  assert.equal(reminders.official, false);
});

test('confirm rejects stale snapshots and changed parameter content without writing a confirmation', async () => {
  const stalePeriod = randomUUID();
  await database.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,param_set_id)
    VALUES ($1,$2,'stale-fixture','2026-12-01','2026-12-31',$3)`, [stalePeriod, 'stale-house', ids.parameter]);
  const stale = await periods.prepareSnapshot('stale-house', stalePeriod);
  await database.query(`INSERT INTO ledger_entry(id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
    VALUES ($1,'stale-house','CASH','2026-12-20','EXPENSE',100,'EXPENSE','revision')`, [randomUUID()]);
  await assert.rejects(() => service.confirmPeriod({ ...principal, household_id: 'stale-house' },
    { period_id: stalePeriod, snapshot_id: stale.id, parameter_id: ids.parameter, bases }, randomUUID()),
  error => (error as { response?: { code?: string } }).response?.code === 'SNAPSHOT_STALE');

  const paramPeriod = randomUUID();
  await database.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,param_set_id)
    VALUES ($1,$2,'param-fixture','2026-12-01','2026-12-31',$3)`, [paramPeriod, 'param-house', ids.parameter]);
  const paramSnapshot = await periods.prepareSnapshot('param-house', paramPeriod);
  await database.query("UPDATE tax_param_set SET payload=jsonb_set(payload,'{threshold_vnd}','1') WHERE id=$1", [ids.parameter]);
  await assert.rejects(() => service.confirmPeriod({ ...principal, household_id: 'param-house' },
    { period_id: paramPeriod, snapshot_id: paramSnapshot.id, parameter_id: ids.parameter, bases }, randomUUID()),
  error => (error as { response?: { code?: string } }).response?.code === 'PARAMETER_CHANGED');
  assert.equal((await database.query('SELECT count(*)::int AS n FROM tax_demo_confirmation WHERE period_id=ANY($1::uuid[])', [[stalePeriod, paramPeriod]])).rows[0].n, 0);
});
