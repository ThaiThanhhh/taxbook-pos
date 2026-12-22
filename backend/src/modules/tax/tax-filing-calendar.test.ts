import { test } from 'node:test';
import assert from 'node:assert/strict';
import { baV2ThresholdPolicy, buildDraftFilingReminderPlan } from './tax-filing-calendar';

test('BA v2 alert policy reads configured threshold ratios and inclusive bracket transitions', () => {
  assert.deepEqual(baV2ThresholdPolicy(), {
    policy_version: '2026.2-draft',
    threshold_vnd: 1_000_000_000,
    threshold_ratios_percent: [80, 100],
    bracket_boundaries_vnd: [1_000_000_001, 3_000_000_001, 50_000_000_001],
  });
});

test('BA v2 selects annual notice, quarterly, monthly and settlement schedules from revenue bracket and method', () => {
  const b0 = buildDraftFilingReminderPlan({ annualRevenueVnd: 1_000_000_000, periodEnd: '2026-12-31' });
  assert.equal(b0.bracket_code, 'B0');
  assert.equal(b0.pit_method, 'NONE');
  assert.deepEqual(b0.filing.map(item => [item.kind, item.filing_period, item.period_label, item.due_on]), [
    ['FILING', 'YEAR', '2026', '2027-02-01'],
  ]);
  assert.deepEqual(b0.filing[0].days_before, [7, 3, 1]);
  assert.deepEqual(b0.filing[0].reminder_dates, ['2027-01-25', '2027-01-29', '2027-01-31']);

  const ratio = buildDraftFilingReminderPlan({ annualRevenueVnd: 2_000_000_000, periodEnd: '2026-09-30', pitMethod: 'RATIO' });
  assert.equal(ratio.bracket_code, 'B1');
  assert.equal(ratio.pit_method, 'RATIO_OVER_THRESHOLD');
  assert.equal(ratio.filing[0].filing_period, 'QUARTER');
  assert.equal(ratio.filing[0].period_label, '2026-Q3');
  assert.equal(ratio.filing[0].due_on, '2026-11-02');
  assert.equal(ratio.filing.length, 1);

  const income = buildDraftFilingReminderPlan({ annualRevenueVnd: 2_000_000_000, periodEnd: '2026-12-31', pitMethod: 'INCOME' });
  assert.equal(income.pit_method, 'PROFIT_15');
  assert.deepEqual(income.filing.map(item => [item.kind, item.period_label, item.due_on]), [
    ['FILING', '2026-Q4', '2027-02-01'], ['ANNUAL_SETTLEMENT', '2026-SETTLEMENT', '2027-03-31'],
  ]);

  const b2 = buildDraftFilingReminderPlan({ annualRevenueVnd: 3_000_000_001, periodEnd: '2026-06-30' });
  assert.equal(b2.bracket_code, 'B2');
  assert.equal(b2.pit_method, 'PROFIT_17');
  assert.equal(b2.filing[0].period_label, '2026-Q2');
  assert.equal(b2.filing.length, 2);

  const b3 = buildDraftFilingReminderPlan({ annualRevenueVnd: 50_000_000_001, periodEnd: '2026-09-30' });
  assert.equal(b3.bracket_code, 'B3');
  assert.equal(b3.pit_method, 'PROFIT_20');
  assert.deepEqual(b3.filing.map(item => [item.kind, item.filing_period, item.period_label, item.due_on]), [
    ['FILING', 'MONTH', '2026-09', '2026-10-20'], ['ANNUAL_SETTLEMENT', 'YEAR', '2026-SETTLEMENT', '2027-03-31'],
  ]);
});

test('configured holidays shift legal deadline; reminder offsets remain calendar days', () => {
  const plan = buildDraftFilingReminderPlan({ annualRevenueVnd: 50_000_000_001, periodEnd: '2026-09-30', holidays: ['2026-10-20'] });
  assert.equal(plan.filing[0].due_on, '2026-10-21');
  assert.deepEqual(plan.filing[0].reminder_dates, ['2026-10-14', '2026-10-18', '2026-10-20']);
});

test('strict calendar boundaries, leap years and invalid dates are enforced', () => {
  const leapMonth = buildDraftFilingReminderPlan({ annualRevenueVnd: 50_000_000_001, periodEnd: '2024-02-29' });
  assert.equal(leapMonth.bracket_code, 'B3');
  assert.equal(leapMonth.filing[0].due_on, '2024-03-20');
  assert.throws(() => buildDraftFilingReminderPlan({ annualRevenueVnd: -1, periodEnd: '2026-12-31' }), /safe integer VND/);
  assert.throws(() => buildDraftFilingReminderPlan({ annualRevenueVnd: 1, periodEnd: '2027-02-29' }), /valid calendar date/);
  assert.throws(() => buildDraftFilingReminderPlan({ annualRevenueVnd: 3_000_000_001, periodEnd: '2026-11-30' }), /quarter end/);
});
