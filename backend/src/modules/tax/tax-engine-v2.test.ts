import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { parse as parseCsv } from 'csv-parse/sync';
import { parseTaxParameter, V2TaxParameter } from './tax-parameter-config';
import { adaptBaTaxParameterV2 } from './tax-parameter-ba-v2';
import { calculateDraftTaxV2, ExpenseEvent, RevenueEvent } from './tax-engine-v2';

async function parameter(): Promise<V2TaxParameter> {
  const source = JSON.parse(await readFile(resolve('../tax/tax-params.v1.json'), 'utf8'));
  return adaptBaTaxParameterV2(source);
}
async function parameterWithPolicy(overrides: Partial<V2TaxParameter['calculation_policy']>): Promise<V2TaxParameter> {
  const base = await parameter();
  const raw = structuredClone(base.raw) as Record<string, unknown>;
  raw.calculation_policy = { ...base.calculation_policy, ...overrides };
  const parsed = parseTaxParameter(raw);
  if (parsed.legacy) throw new Error('v2 fixture expected');
  return parsed;
}

function input(overrides: Partial<Parameters<typeof calculateDraftTaxV2>[1]> = {}) {
  return {
    as_of: '2026-12-31', pit_method: 'RATIO' as const,
    ytd_revenue_by_activity: {}, ytd_eligible_expense_by_activity: {},
    period_revenue_events: [] as RevenueEvent[], period_expenses: [] as ExpenseEvent[],
    previously_declared_vat_vnd: 0, previously_declared_pit_vnd: 0,
    ...overrides,
  };
}
function sale(id: string, activity_code: string, amount_vnd: number): RevenueEvent {
  return { id, activity_code, kind: 'SALE', amount_vnd };
}
function expense(id: string, activity_code: string, amount_vnd: number): ExpenseEvent {
  return { id, activity_code, amount_vnd, business_related: true, documented: true, payment_method: 'NON_CASH', status: 'POSTED' };
}

// The published source CSV currently contains TV-01..TV-06; tests compare their
// values to that BA file and do not label derived cases as official vectors.
test('BA TV-01 through TV-06 draft vectors match configured arithmetic', async () => {
  const params = await parameter();
  const sourceCsv = await readFile(resolve('../docs/test-plan/tax-test-vectors.csv'), 'utf8');
  const sourceRows = parseCsv(sourceCsv) as string[][];
  const officialRows = sourceRows.slice(1).filter(row => row[0]?.startsWith('TV-'));
  assert.deepEqual(officialRows.map(row => row[0]), ['TV-01', 'TV-02', 'TV-03', 'TV-04', 'TV-05', 'TV-06']);
  assert.equal(officialRows.length, 6, 'the current BA CSV supplies only TV-01 through TV-06');
  const vectors = [
    { id: 'TV-01', group: 'GOODS_DISTRIBUTION', revenue: 2_400_000_000, expense: 2_200_000_000, method: 'RATIO' as const, vat: 24_000_000, pit: 7_000_000 },
    { id: 'TV-02', group: 'PRODUCTION_TRANSPORT', revenue: 1_800_000_000, expense: 1_500_000_000, method: 'RATIO' as const, vat: 54_000_000, pit: 12_000_000 },
    { id: 'TV-03', group: 'SERVICE', revenue: 1_200_000_000, expense: 900_000_000, method: 'RATIO' as const, vat: 60_000_000, pit: 4_000_000 },
    { id: 'TV-04', group: 'SERVICE', revenue: 1_000_000_000, expense: 0, method: 'RATIO' as const, vat: 0, pit: 0 },
    { id: 'TV-05', group: 'SERVICE', revenue: 1_000_000_001, expense: 900_000_000, method: 'INCOME' as const, vat: 50_000_000, pit: 15_000_000 },
    { id: 'TV-06', group: 'GOODS_DISTRIBUTION', revenue: 4_000_000_000, expense: 3_500_000_000, method: 'INCOME' as const, vat: 40_000_000, pit: 85_000_000 },
  ];
  for (const vector of vectors) {
    const sourceRow = officialRows.find(row => row[0] === vector.id);
    assert.ok(sourceRow, `${vector.id} must exist in Ngoc Thai's source CSV`);
    assert.equal(sourceRow[2], vector.group, `${vector.id} sector from source CSV`);
    assert.equal(Number(sourceRow[3]), vector.revenue, `${vector.id} revenue from source CSV`);
    assert.equal(Number(sourceRow[4]), vector.expense, `${vector.id} expense from source CSV`);
    assert.equal(Number(sourceRow[5]), vector.vat, `${vector.id} VAT from source CSV`);
    assert.equal(Number(sourceRow[vector.method === 'RATIO' ? 6 : 7]), vector.pit, `${vector.id} PIT from source CSV`);
    const result = calculateDraftTaxV2(params, input({
      pit_method: vector.method,
      period_revenue_events: [sale(vector.id, vector.group, vector.revenue)],
      period_expenses: vector.expense ? [expense(vector.id + '-expense', vector.group, vector.expense)] : [],
    }));
    assert.equal(result.official, false, `${vector.id} must remain draft`);
    assert.equal(result.vat_ytd_vnd, vector.vat, vector.id);
    assert.equal(result.pit_ytd_vnd, vector.pit, vector.id);
  }
});

test('DV-07: multi-activity threshold allocation conserves exactly one configured threshold', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ period_revenue_events: [
    sale('goods', 'GOODS_DISTRIBUTION', 1_200_000_000), sale('service', 'SERVICE', 800_000_000),
  ] }));
  assert.equal(result.bracket_code, 'B1');
  assert.equal(result.activity_lines.reduce((sum, line) => sum + line.allocated_threshold_vnd, 0), 1_000_000_000);
  assert.equal(result.pit_ytd_vnd, 11_000_000);
});

test('BA v2 draft rates cover all six sectors without treating special agent commission as taxable VAT', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ period_revenue_events: [
    sale('goods', 'GOODS_DISTRIBUTION', 200_000_000), sale('service', 'SERVICE', 200_000_000),
    sale('production', 'PRODUCTION_TRANSPORT', 200_000_000), sale('rental', 'RENTAL_AGENT', 200_000_000),
    sale('digital', 'DIGITAL_CONTENT', 200_000_000), sale('other', 'OTHER', 200_000_000),
  ] }));
  assert.equal(result.bracket_code, 'B1');
  assert.equal(result.vat_ytd_vnd, 42_000_000);
  assert.deepEqual(result.activity_lines.map(line => line.industry_group), [
    'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER',
  ]);
});

test('draft unallocated revenue follows BA highest-rate rule across active classified sectors', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ period_revenue_events: [
    sale('goods', 'GOODS_DISTRIBUTION', 600_000_000), sale('service', 'SERVICE', 600_000_000),
    { id: 'unassigned', kind: 'SALE', amount_vnd: 200_000_000 },
  ] }));
  assert.equal(result.activity_lines.find(line => line.industry_group === 'SERVICE')?.revenue_ytd_vnd, 800_000_000);
  assert.equal(result.activity_lines.find(line => line.industry_group === 'GOODS_DISTRIBUTION')?.revenue_ytd_vnd, 600_000_000);
});

test('DV-08: unallocated revenue follows configured pro-rata allocation', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ period_revenue_events: [
    sale('goods', 'GOODS_DISTRIBUTION', 1_000_000_000), { id: 'unassigned', kind: 'SALE', amount_vnd: 1_000_000_000 },
  ] }));
  assert.equal(result.revenue_ytd_vnd, 2_000_000_000);
  assert.equal(result.activity_lines.find(line => line.industry_group === 'GOODS_DISTRIBUTION')?.revenue_ytd_vnd, 2_000_000_000);
  assert.equal(result.pit_ytd_vnd, 5_000_000);
});

test('DV-09: year-to-date threshold crossing recomputes and subtracts already declared tax', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({
    ytd_revenue_by_activity: { GOODS_DISTRIBUTION: 990_000_000 },
    period_revenue_events: [sale('cross', 'GOODS_DISTRIBUTION', 20_000_000)],
    previously_declared_vat_vnd: 10_000_000, previously_declared_pit_vnd: 20_000,
  }));
  assert.equal(result.bracket_code, 'B1');
  assert.equal(result.revenue_ytd_vnd, 1_010_000_000);
  assert.equal(result.vat_due_vnd, 100_000);
  assert.equal(result.pit_due_vnd, 30_000);
});

test('DV-10: discounts, refunds and reversals reduce year-to-date revenue', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({
    ytd_revenue_by_activity: { SERVICE: 1_200_000_000 },
    period_revenue_events: [
      { id: 'discount', activity_code: 'SERVICE', kind: 'DISCOUNT', amount_vnd: 100_000_000 },
      { id: 'refund', activity_code: 'SERVICE', kind: 'REFUND', amount_vnd: 50_000_000 },
      { id: 'cancel', activity_code: 'SERVICE', kind: 'CANCELLATION', amount_vnd: 50_000_000, reverses_id: 'old-sale' },
    ],
  }));
  assert.equal(result.revenue_ytd_vnd, 1_000_000_000);
  assert.equal(result.bracket_code, 'B0');
  assert.equal(result.vat_ytd_vnd, 0);
  assert.equal(result.pit_ytd_vnd, 0);
});

test('DV-11: expense qualification uses configured business, evidence and non-cash rules', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ pit_method: 'INCOME',
    period_revenue_events: [sale('service', 'SERVICE', 1_500_000_000)],
    period_expenses: [
      expense('cash-below', 'SERVICE', 4_999_999),
      { ...expense('cash-boundary', 'SERVICE', 5_000_000), payment_method: 'CASH' },
      expense('noncash-boundary', 'SERVICE', 5_000_000),
      { ...expense('no-doc', 'SERVICE', 5_000_000), documented: false },
      { ...expense('cancelled', 'SERVICE', 1_000_000), status: 'CANCELLED' },
    ],
  }));
  assert.equal(result.eligible_expense_ytd_vnd, 9_999_999);
  assert.deepEqual(result.excluded_expense_ids.map(value => value.id), ['cash-boundary', 'no-doc', 'cancelled']);
  assert.equal(result.pit_ytd_vnd, 223_500_000);
});

test('draft v2: negative profit is reported but loss is not carried forward by the BA source policy', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ pit_method: 'INCOME',
    period_revenue_events: [sale('service', 'SERVICE', 1_200_000_000)],
    period_expenses: [expense('loss-expense', 'SERVICE', 1_400_000_000)],
  }));
  const line = result.activity_lines.find(value => value.industry_group === 'SERVICE')!;
  assert.equal(line.loss_ytd_vnd, 200_000_000);
  assert.equal(line.loss_carryforward_vnd, 0);
  assert.equal(line.pit_base_ytd_vnd, 0);
  assert.equal(result.pit_ytd_vnd, 0);
});

test('DV-13: duplicate reversals, invalid amounts and unspecified VAT do not produce a result', async () => {
  const params = await parameter();
  assert.throws(() => calculateDraftTaxV2(params, input({ period_revenue_events: [
    { id: 'cancel', kind: 'CANCELLATION', activity_code: 'SERVICE', amount_vnd: 1, reverses_id: 'sale' },
    { id: 'cancel-2', kind: 'CANCELLATION', activity_code: 'SERVICE', amount_vnd: 1, reverses_id: 'sale' },
  ] })), /cancelled more than once/);
  assert.throws(() => calculateDraftTaxV2(params, input({ period_revenue_events: [sale('unsafe', 'SERVICE', Number.MAX_SAFE_INTEGER + 1)] })), /safe integer/);
  const agent = calculateDraftTaxV2(params, input({ period_revenue_events: [sale('agent', 'AGENT_INSURANCE', 1_500_000_000)] }));
  assert.equal(agent.vat_ytd_vnd, 0, 'BA v2 draft declares special agent commission VAT-exempt');
  assert.deepEqual(agent.vat_unspecified_groups, []);
});

test('DV-14: policy may reject unallocated revenue rather than invent an industry', async () => {
  const params = await parameterWithPolicy({ unallocated_revenue: 'REJECT' });
  assert.throws(() => calculateDraftTaxV2(params, input({ period_revenue_events: [
    { id: 'unassigned', kind: 'SALE', amount_vnd: 1 },
  ] })), /no activity code/);
});

test('DV-15: policy may reject threshold allocation across multiple activities', async () => {
  const params = await parameterWithPolicy({ threshold_allocation: 'REJECT_MULTI_ACTIVITY' });
  assert.throws(() => calculateDraftTaxV2(params, input({ period_revenue_events: [
    sale('goods', 'GOODS_DISTRIBUTION', 1_200_000_000), sale('service', 'SERVICE', 800_000_000),
  ] })), /Threshold allocation across multiple activities/);
});

test('draft v2: property rental keeps the group VAT rate while agent commissions use the exemption override', async () => {
  const params = await parameter();
  const result = calculateDraftTaxV2(params, input({ period_revenue_events: [
    sale('rental', 'RENTAL_AGENT', 1_500_000_000),
    sale('insurance-commission', 'AGENT_INSURANCE', 1_000_000_000),
  ] }));
  assert.equal(result.vat_ytd_vnd, 75_000_000);
  assert.equal(result.activity_lines.find(line => line.industry_group === 'RENTAL_AGENT')?.pit_ytd_vnd, 75_000_000);
});

test('DV-17: configured rounding is exact at a half-unit tax boundary', async () => {
  const params = await parameter();
  const floored = calculateDraftTaxV2(params, input({ period_revenue_events: [sale('half-floor', 'GOODS_DISTRIBUTION', 1_000_000_050)] }));
  const rounded = calculateDraftTaxV2(await parameterWithPolicy({ rounding: 'HALF_UP' }), input({
    period_revenue_events: [sale('half', 'GOODS_DISTRIBUTION', 1_000_000_050)],
  }));
  assert.equal(rounded.vat_ytd_vnd, 10_000_001);
  assert.equal(floored.vat_ytd_vnd, 10_000_000);
});

test('DV-18: B3 uses its configured income rate at the open-ended top boundary', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ pit_method: 'INCOME', period_revenue_events: [
    sale('top-band', 'GOODS_DISTRIBUTION', 50_000_000_001),
  ], period_expenses: [expense('top-expense', 'GOODS_DISTRIBUTION', 49_000_000_001)] }));
  assert.equal(result.bracket_code, 'B3');
  assert.equal(result.vat_ytd_vnd, 500_000_000);
  assert.equal(result.pit_ytd_vnd, 200_000_000);
});

test('DV-18: exact 3b and 50b boundaries and their next VND select configured bands', async () => {
  const params = await parameter();
  const calculateAt = (id: string, revenue: number, pit_method: 'RATIO' | 'INCOME') => calculateDraftTaxV2(params, input({
    pit_method, period_revenue_events: [sale(id, 'GOODS_DISTRIBUTION', revenue)],
  }));
  assert.equal(calculateAt('b1-max', 3_000_000_000, 'RATIO').bracket_code, 'B1');
  assert.equal(calculateAt('b2-start', 3_000_000_001, 'INCOME').bracket_code, 'B2');
  assert.equal(calculateAt('b2-max', 50_000_000_000, 'INCOME').bracket_code, 'B2');
  assert.equal(calculateAt('b3-start', 50_000_000_001, 'INCOME').bracket_code, 'B3');
});

test('DV-19: configurable OTHER mapping is explicit for unallocated revenue and expense', async () => {
  const params = await parameterWithPolicy({ unallocated_revenue: 'MAP_TO_OTHER', unallocated_expense: 'MAP_TO_OTHER' });
  const result = calculateDraftTaxV2(params, input({ pit_method: 'INCOME',
    period_revenue_events: [{ id: 'unassigned-other', kind: 'SALE', amount_vnd: 1_500_000_000 }],
    period_expenses: [{ ...expense('unassigned-cost', 'OTHER', 1), activity_code: undefined }],
  }));
  assert.equal(result.activity_lines.find(line => line.industry_group === 'OTHER')?.revenue_ytd_vnd, 1_500_000_000);
  assert.equal(result.activity_lines.find(line => line.industry_group === 'OTHER')?.eligible_expense_ytd_vnd, 1);
});

