import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { parse } from 'csv-parse/sync';
import { parseTaxParameter, V2TaxParameter } from './tax-parameter-config';
import { adaptBaTaxParameterV2 } from './tax-parameter-ba-v2';
import { calculateDraftTaxV2, ExpenseEvent, RevenueEvent } from './tax-engine-v2';
import { buildDraftFilingReminderPlan } from './tax-filing-calendar';

async function parameter(): Promise<V2TaxParameter> {
  const raw = JSON.parse(await readFile(resolve('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json'), 'utf8'));
  const parsed = parseTaxParameter(raw);
  if (parsed.legacy) throw new Error('v2 fixture expected');
  return parsed;
}
async function baParameter(): Promise<V2TaxParameter> {
  const sourcePath = resolve(__dirname, '../../../../tax/tax-params.v1.json');
  const parsed = adaptBaTaxParameterV2(JSON.parse(await readFile(sourcePath, 'utf8')) as unknown);
  assert.equal(parsed.version, '2026.2-draft');
  assert.equal(parsed.status, 'DRAFT_UNVERIFIED');
  return parsed;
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

// Both CSVs are copied byte-for-byte from the BA branch (b56116e and 40f3f69).
for (const current of [false, true]) {
  const count = current ? 19 : 17;
  const version = current ? '2026.3-draft' : '2026.2-draft';
  test(`UAT-10 checks VAT and applicable PIT methods against all ${count} BA vectors (${version})`, async t => {
    const params = current ? adaptBaTaxParameterV2(JSON.parse(await readFile(
      resolve('../tax/tax-params.2026.3-draft.json'), 'utf8'))) : await baParameter();
    assert.equal(params.version, version);
    if (current) {
      const publishable = JSON.parse(await readFile(resolve('../config/tax/fixtures/tax-params.2026.3-draft.fixture.json'), 'utf8'));
      assert.deepEqual(params.raw, publishable);
    }
    const csvName = current ? 'ba-tax-test-vectors.2026.3-draft.csv' : 'ba-tax-test-vectors.csv';
    const csv = await readFile(resolve('tests/fixtures', csvName), 'utf8');
    const vectors = parse(csv, { bom: true, from_line: 2 }) as string[][];
    const filingByBracket = { B0: 'YEAR', B1: 'QUARTER', B2: 'QUARTER', B3: 'MONTH' };
    assert.deepEqual(vectors.map(row => row[0]), Array.from({ length: count }, (_, i) => `TV-${String(i + 1).padStart(2, '0')}`));
    for (const [id, , sector, revenue, cost, bracket, vat, ratio, income] of vectors) {
      await t.test(id, () => {
        const sectorCost = ({
          'TV-14': [300_000_000, 800_000_000],
          'TV-18': [1_000_000_000, 400_000_000],
          'TV-19': [1_100_000_000, 500_000_000],
        } as Record<string, [number, number]>)[id];
        const cumulative = id === 'TV-16' || id === 'TV-17';
        const lastQuarter = id === 'TV-17';
        const activity = current && id === 'TV-11' ? 'PROPERTY_RENTAL' : sector;
        const events = sectorCost
          ? [sale(id + '-service', 'SERVICE', 900_000_000), sale(id + '-goods', 'GOODS_DISTRIBUTION', 600_000_000)]
          : cumulative
            ? [sale(id + '-goods', 'GOODS_DISTRIBUTION', 300_000_000), sale(id + '-service', 'SERVICE', 100_000_000)]
            : [sale(id, activity, Number(revenue))];
        const expenses = sectorCost
          ? [expense(id + '-service-cost', 'SERVICE', sectorCost[0]), expense(id + '-goods-cost', 'GOODS_DISTRIBUTION', sectorCost[1])]
          : Number(cost) ? [expense(id + '-cost', activity, Number(cost))] : [];
        const as_of = id === 'TV-16' ? '2026-09-30' : '2026-12-31';
        for (const [pit_method, expected] of [['RATIO', ratio], ['INCOME', income]] as const) {
          if (!expected) continue;
          const result = calculateDraftTaxV2(params, input({
            pit_method, as_of, period_revenue_events: events, period_expenses: expenses,
            ytd_revenue_by_activity: cumulative
              ? { GOODS_DISTRIBUTION: lastQuarter ? 900_000_000 : 600_000_000,
                  SERVICE: lastQuarter ? 300_000_000 : 200_000_000 } : {},
            previously_declared_vat_vnd: lastQuarter ? (current ? 8_000_000 : 24_000_000) : 0,
            previously_declared_pit_vnd: lastQuarter ? (current ? 1_000_000 : 1_750_000) : 0,
          }));
          assert.equal(result.bracket_code, bracket, pit_method);
          assert.equal(result.revenue_ytd_vnd, Number(revenue));
          assert.equal(result.vat_due_vnd, Number(vat), pit_method);
          assert.equal(result.pit_due_vnd, Number(expected), pit_method);
          assert.equal(result.official, false);
          const filing = buildDraftFilingReminderPlan({ annualRevenueVnd: result.revenue_ytd_vnd,
            periodEnd: as_of, pitMethod: pit_method });
          assert.equal(filing.filing[0].filing_period, filingByBracket[bracket as keyof typeof filingByBracket]);
          assert.equal(filing.official, false);
        }
      });
    }
  });
}

test('2026.3 draft separates property rental from known agents and rejects ambiguous or excluded inputs', async () => {
  const params = adaptBaTaxParameterV2(JSON.parse(await readFile(resolve('../tax/tax-params.2026.3-draft.json'), 'utf8')));
  const rental = sale('rental', 'PROPERTY_RENTAL', 1_500_000_000);
  const agent = sale('agent', 'AGENT_INSURANCE', 1_500_000_000);
  assert.equal(calculateDraftTaxV2(params, input({ period_revenue_events: [agent] })).vat_due_vnd, 0);
  assert.throws(() => calculateDraftTaxV2(params, input({ period_revenue_events: [sale('unknown', 'RENTAL_AGENT', 1_500_000_000)] })), /requires an activity code/);
  assert.throws(() => calculateDraftTaxV2(params, input({ pit_method: 'INCOME', period_revenue_events: [rental] })), /requires ratio PIT/);
  assert.throws(() => calculateDraftTaxV2(params, input({ period_revenue_events: [rental, agent] })), /outside sandbox scope/);
  assert.throws(() => calculateDraftTaxV2(params, input({ period_revenue_events: [{ ...rental, amount_vnd: 3_000_000_001 }] })), /outside sandbox scope/);
});

test('2026.3 draft PIT allocation resolves equal rates by revenue then BA sector order', async () => {
  const params = adaptBaTaxParameterV2(JSON.parse(await readFile(resolve('../tax/tax-params.2026.3-draft.json'), 'utf8')));
  for (const [agency, digital, agencyShare] of [
    [600_000_000, 900_000_000, 100_000_000],
    [750_000_000, 750_000_000, 750_000_000],
  ]) {
    const result = calculateDraftTaxV2(params, input({ period_revenue_events: [
      sale('agency', 'AGENT_INSURANCE', agency), sale('digital', 'DIGITAL_CONTENT', digital),
    ] }));
    assert.equal(result.activity_lines.find(line => line.industry_group === 'RENTAL_AGENT')?.allocated_threshold_vnd, agencyShare);
  }
});

// TV-01..TV-06 are copied from the CSV in Ngoc Thai's BA v2.0 branch at
// e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9. The source remains draft-only.
test('BA TV-01 through TV-06 draft vectors match configured arithmetic', async () => {
  const params = await parameter();
  const vectors = [
    { id: 'TV-01', group: 'GOODS_DISTRIBUTION', revenue: 2_400_000_000, expense: 2_200_000_000, method: 'RATIO' as const, vat: 24_000_000, pit: 7_000_000 },
    { id: 'TV-02', group: 'PRODUCTION_TRANSPORT', revenue: 1_800_000_000, expense: 1_500_000_000, method: 'RATIO' as const, vat: 54_000_000, pit: 12_000_000 },
    { id: 'TV-03', group: 'SERVICE', revenue: 1_200_000_000, expense: 900_000_000, method: 'RATIO' as const, vat: 60_000_000, pit: 4_000_000 },
    { id: 'TV-04', group: 'SERVICE', revenue: 1_000_000_000, expense: 0, method: 'RATIO' as const, vat: 0, pit: 0 },
    { id: 'TV-05', group: 'SERVICE', revenue: 1_000_000_001, expense: 900_000_000, method: 'INCOME' as const, vat: 50_000_000, pit: 15_000_000 },
    { id: 'TV-06', group: 'GOODS_DISTRIBUTION', revenue: 4_000_000_000, expense: 3_500_000_000, method: 'INCOME' as const, vat: 40_000_000, pit: 85_000_000 },
  ];
  for (const vector of vectors) {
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

test('DV-08: unallocated revenue follows configured pro-rata allocation', async () => {
  const params = await parameterWithPolicy({ unallocated_revenue: 'PRO_RATA_GROSS_CLASSIFIED' });
  const result = calculateDraftTaxV2(params, input({ period_revenue_events: [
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
  const result = calculateDraftTaxV2(await baParameter(), input({ pit_method: 'INCOME',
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

test('DV-12: negative profit is reported and carried only by configured draft policy', async () => {
  const params = await parameterWithPolicy({ negative_profit: 'CARRY_FORWARD_WITHIN_ACTIVITY' });
  const result = calculateDraftTaxV2(params, input({ pit_method: 'INCOME',
    period_revenue_events: [sale('service', 'SERVICE', 1_200_000_000)],
    period_expenses: [expense('loss-expense', 'SERVICE', 1_400_000_000)],
  }));
  const line = result.activity_lines.find(value => value.industry_group === 'SERVICE')!;
  assert.equal(line.loss_ytd_vnd, 200_000_000);
  assert.equal(line.loss_carryforward_vnd, 200_000_000);
  assert.equal(line.pit_base_ytd_vnd, null);
  assert.equal(result.pit_ytd_vnd, 0);
});

test('BA draft unallocated revenue applies configured highest-rate selection across active groups', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ period_revenue_events: [
    sale('goods-classified', 'GOODS_DISTRIBUTION', 600_000_000),
    sale('service-classified', 'SERVICE', 600_000_000),
    { id: 'unallocated-highest', kind: 'SALE', amount_vnd: 200_000_000 },
  ] }));
  assert.equal(result.activity_lines.find(line => line.industry_group === 'SERVICE')?.revenue_ytd_vnd, 800_000_000);
  assert.equal(result.activity_lines.find(line => line.industry_group === 'GOODS_DISTRIBUTION')?.revenue_ytd_vnd, 600_000_000);
});

test('BA activity override exempts agent commission without exempting ordinary rental revenue', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ period_revenue_events: [
    sale('rent', 'PROPERTY_RENTAL', 1_000_000_000),
    sale('commission', 'AGENT_INSURANCE', 1_000_000_000),
  ] }));
  assert.equal(result.vat_ytd_vnd, 50_000_000);
});

test('DV-13: duplicate reversals, invalid amounts and unspecified VAT do not produce a result', async () => {
  const params = await baParameter();
  assert.throws(() => calculateDraftTaxV2(params, input({ period_revenue_events: [
    { id: 'cancel', kind: 'CANCELLATION', activity_code: 'SERVICE', amount_vnd: 1, reverses_id: 'sale' },
    { id: 'cancel-2', kind: 'CANCELLATION', activity_code: 'SERVICE', amount_vnd: 1, reverses_id: 'sale' },
  ] })), /cancelled more than once/);
  assert.throws(() => calculateDraftTaxV2(params, input({ period_revenue_events: [sale('unsafe', 'SERVICE', Number.MAX_SAFE_INTEGER + 1)] })), /safe integer/);
  assert.equal(calculateDraftTaxV2(params, input({ period_revenue_events: [sale('agent', 'AGENT_INSURANCE', 1_500_000_000)] })).vat_ytd_vnd, 0);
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

test('DV-16: report an unspecified VAT rate as unknown instead of silently using zero', async () => {
  const params = await parameterWithPolicy({ null_vat: 'REPORT_UNSPECIFIED' });
  const raw = structuredClone(params.raw) as Record<string, any>;
  raw.industry_groups.DIGITAL_CONTENT.vat_rate = null;
  const parsed = parseTaxParameter(raw);
  if (parsed.legacy) throw new Error('v2 fixture expected');
  const result = calculateDraftTaxV2(parsed, input({ period_revenue_events: [sale('rental', 'DIGITAL_CONTENT_GENERAL', 1_500_000_000)] }));
  assert.equal(result.vat_ytd_vnd, null);
  assert.deepEqual(result.vat_unspecified_groups, ['DIGITAL_CONTENT']);
});

test('DV-17: BA-configured FLOOR and explicit HALF_UP remain exact at a half-unit tax boundary', async () => {
  const floored = calculateDraftTaxV2(await parameter(), input({ period_revenue_events: [
    sale('half-floor', 'GOODS_DISTRIBUTION', 1_000_000_050),
  ] }));
  const rounded = calculateDraftTaxV2(await parameterWithPolicy({ rounding: 'HALF_UP' }), input({
    period_revenue_events: [sale('half-up', 'GOODS_DISTRIBUTION', 1_000_000_050)],
  }));
  assert.equal(floored.vat_ytd_vnd, 10_000_000);
  assert.equal(rounded.vat_ytd_vnd, 10_000_001);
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

test('differential: all three configured revenue boundaries match BA below/equal/above cases', async () => {
  const params = await parameter();
  const cases: Array<{ label: string; revenue: number; expected: 'B0' | 'B1' | 'B2' | 'B3' }> = [
    { label: '1b-below', revenue: 999_999_999, expected: 'B0' },
    { label: '1b-equal', revenue: 1_000_000_000, expected: 'B0' },
    { label: '1b-above', revenue: 1_000_000_001, expected: 'B1' },
    { label: '3b-below', revenue: 2_999_999_999, expected: 'B1' },
    { label: '3b-equal', revenue: 3_000_000_000, expected: 'B1' },
    { label: '3b-above', revenue: 3_000_000_001, expected: 'B2' },
    { label: '50b-below', revenue: 49_999_999_999, expected: 'B2' },
    { label: '50b-equal', revenue: 50_000_000_000, expected: 'B2' },
    { label: '50b-above', revenue: 50_000_000_001, expected: 'B3' },
  ];
  for (const vector of cases) {
    const result = calculateDraftTaxV2(params, input({
      pit_method: vector.expected === 'B2' || vector.expected === 'B3' ? 'INCOME' : 'RATIO',
      period_revenue_events: [sale(`diff-${vector.label}`, 'SERVICE', vector.revenue)],
    }));
    assert.equal(result.bracket_code, vector.expected, vector.label);
    assert.equal(result.revenue_ytd_vnd, vector.revenue, vector.label);
    assert.equal(result.official, false, vector.label);
  }
});

test('BA draft TV-07 through TV-10 preserve bracket and PIT-method rules at exact upper bounds', async () => {
  const params = await parameter();
  const calculate = (id: string, revenue: number, pit_method: 'RATIO' | 'INCOME') => calculateDraftTaxV2(params, input({
    pit_method, period_revenue_events: [sale(id, 'SERVICE', revenue)],
  }));
  const tv07 = calculate('TV-07', 3_000_000_000, 'RATIO');
  assert.equal(tv07.bracket_code, 'B1');
  assert.equal(tv07.pit_method, 'RATIO');
  const tv08 = calculate('TV-08', 3_000_000_001, 'INCOME');
  assert.equal(tv08.bracket_code, 'B2');
  assert.equal(tv08.pit_method, 'INCOME');
  const tv09 = calculate('TV-09', 50_000_000_000, 'INCOME');
  assert.equal(tv09.bracket_code, 'B2');
  const tv10 = calculate('TV-10', 50_000_000_001, 'INCOME');
  assert.equal(tv10.bracket_code, 'B3');
});

test('BA draft TV-14 allocates the one-billion deduction by activity revenue and conserves tax totals', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ period_revenue_events: [
    sale('TV-14-service', 'SERVICE', 900_000_000),
    sale('TV-14-goods', 'GOODS_DISTRIBUTION', 600_000_000),
  ] }));
  assert.equal(result.revenue_ytd_vnd, 1_500_000_000);
  assert.equal(result.bracket_code, 'B1');
  assert.equal(result.vat_ytd_vnd, 51_000_000);
  assert.equal(result.pit_ytd_vnd, 7_000_000);
  assert.equal(result.activity_lines.reduce((sum, line) => sum + line.allocated_threshold_vnd, 0), 1_000_000_000);
});

test('BA TV-14 income PIT offsets the losses of one sector against the profit of another', async () => {
  const params = await baParameter();
  for (const [goodsCost, expected] of [[800_000_000, 60_000_000], [1_200_000_000, 0], [1_300_000_000, 0]]) {
    const result = calculateDraftTaxV2(params, input({
      pit_method: 'INCOME',
      period_revenue_events: [sale('service', 'SERVICE', 900_000_000), sale('goods', 'GOODS_DISTRIBUTION', 600_000_000)],
      period_expenses: [expense('service-cost', 'SERVICE', 300_000_000), expense('goods-cost', 'GOODS_DISTRIBUTION', goodsCost)],
    }));
    assert.equal(result.vat_ytd_vnd, 51_000_000);
    assert.equal(result.pit_ytd_vnd, expected, `goods costs ${goodsCost}`);
    assert.ok(result.activity_lines.every(line => line.pit_ytd_vnd === null));
  }
});

test('BA draft TV-15 floors configured tax fractions once to whole VND', async () => {
  const result = calculateDraftTaxV2(await parameter(), input({ period_revenue_events: [
    sale('TV-15', 'GOODS_DISTRIBUTION', 1_000_000_333),
  ] }));
  assert.equal(result.vat_ytd_vnd, 10_000_003);
  assert.equal(result.pit_ytd_vnd, 1);
});

test('BA draft TV-16 and TV-17 cumulative quarter example subtracts prior declared tax', async () => {
  const params = await parameter();
  const quarter = (id: string, previousGoods: number, previousService: number,
    declaredVat: number, declaredPit: number) => calculateDraftTaxV2(params, input({
    period_revenue_events: [sale(`${id}-goods`, 'GOODS_DISTRIBUTION', 300_000_000),
      sale(`${id}-service`, 'SERVICE', 100_000_000)],
    ytd_revenue_by_activity: { GOODS_DISTRIBUTION: previousGoods, SERVICE: previousService },
    previously_declared_vat_vnd: declaredVat, previously_declared_pit_vnd: declaredPit,
  }));
  const q1 = quarter('TV-16-Q1', 0, 0, 0, 0);
  assert.equal(q1.vat_ytd_vnd, 0);
  assert.equal(q1.pit_ytd_vnd, 0);
  const q2 = quarter('TV-16-Q2', 300_000_000, 100_000_000, 0, 0);
  assert.equal(q2.vat_ytd_vnd, 0);
  assert.equal(q2.pit_ytd_vnd, 0);
  const q3 = quarter('TV-16-Q3', 600_000_000, 200_000_000, 0, 0);
  assert.equal(q3.vat_ytd_vnd, 24_000_000);
  assert.equal(q3.vat_due_vnd, 24_000_000);
  assert.equal(q3.pit_ytd_vnd, 1_750_000);
  assert.equal(q3.pit_due_vnd, 1_750_000);
  const q4 = quarter('TV-17-Q4', 900_000_000, 300_000_000, 24_000_000, 1_750_000);
  assert.equal(q4.vat_ytd_vnd, 32_000_000);
  assert.equal(q4.vat_due_vnd, 8_000_000);
  assert.equal(q4.pit_ytd_vnd, 5_250_000);
  assert.equal(q4.pit_due_vnd, 3_500_000);
});

// Regression against the un-normalized BA JSON, not only the checked-in engine
// fixture. Expected amounts below are transcribed from the worked examples in
// docs/tax-rules/tax-rules.md (TV-14 through TV-17) at
// origin/ngoc-thai/BA-lead@e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9.
// They remain draft examples; this test does not approve their legal basis.
test('BA Markdown worked examples run against the source schema-v2 JSON', async () => {
  const sourcePath = resolve(__dirname, '../../../../tax/tax-params.v1.json');
  const baSource = JSON.parse(await readFile(sourcePath, 'utf8')) as unknown;
  const params = adaptBaTaxParameterV2(baSource);
  assert.equal(params.version, '2026.2-draft');
  assert.equal(params.status, 'DRAFT_UNVERIFIED');

  const multiSector = calculateDraftTaxV2(params, input({ period_revenue_events: [
    sale('md-tv14-service', 'SERVICE', 900_000_000),
    sale('md-tv14-goods', 'GOODS_DISTRIBUTION', 600_000_000),
  ] }));
  assert.equal(multiSector.vat_ytd_vnd, 51_000_000);
  assert.equal(multiSector.pit_ytd_vnd, 7_000_000);

  const rounded = calculateDraftTaxV2(params, input({ period_revenue_events: [
    sale('md-tv15', 'GOODS_DISTRIBUTION', 1_000_000_333),
  ] }));
  assert.equal(rounded.vat_ytd_vnd, 10_000_003);
  assert.equal(rounded.pit_ytd_vnd, 1);

  const quarter = (id: string, previousGoods: number, previousService: number,
    previouslyDeclaredVatVnd: number, previouslyDeclaredPitVnd: number) => calculateDraftTaxV2(params, input({
    ytd_revenue_by_activity: { GOODS_DISTRIBUTION: previousGoods, SERVICE: previousService },
    period_revenue_events: [sale(`${id}-goods`, 'GOODS_DISTRIBUTION', 300_000_000),
      sale(`${id}-service`, 'SERVICE', 100_000_000)],
    previously_declared_vat_vnd: previouslyDeclaredVatVnd,
    previously_declared_pit_vnd: previouslyDeclaredPitVnd,
  }));
  const q3 = quarter('md-tv16', 600_000_000, 200_000_000, 0, 0);
  assert.equal(q3.vat_due_vnd, 24_000_000);
  assert.equal(q3.pit_due_vnd, 1_750_000);
  const q4 = quarter('md-tv17', 900_000_000, 300_000_000, 24_000_000, 1_750_000);
  assert.equal(q4.vat_due_vnd, 8_000_000);
  assert.equal(q4.pit_due_vnd, 3_500_000);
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

test('BA v2 draft source JSON: six sector rates drive exact VAT and ratio PIT totals', async () => {
  const params = await baParameter();
  const expected = {
    GOODS_DISTRIBUTION: { vat: 20_000_000, pit: 5_000_000 },
    SERVICE: { vat: 100_000_000, pit: 20_000_000 },
    PRODUCTION_TRANSPORT: { vat: 60_000_000, pit: 15_000_000 },
    RENTAL_AGENT: { vat: 100_000_000, pit: 50_000_000 },
    DIGITAL_CONTENT: { vat: 100_000_000, pit: 50_000_000 },
    OTHER: { vat: 40_000_000, pit: 10_000_000 },
  } as const;
  const groups = Object.keys(expected) as Array<keyof typeof expected>;
  for (const group of groups) {
    const result = calculateDraftTaxV2(params, input({ period_revenue_events: [sale(`group-${group}`, group, 2_000_000_000)] }));
    const line = result.activity_lines.find(value => value.industry_group === group)!;
    assert.equal(line.revenue_ytd_vnd, 2_000_000_000, group);
    assert.equal(line.vat_ytd_vnd, expected[group].vat, `${group} VAT`);
    assert.equal(line.pit_ytd_vnd, expected[group].pit, `${group} ratio PIT`);
    assert.equal(result.bracket_code, 'B1', group);
    assert.equal(result.official, false);
  }
});

test('BA v2 draft: special agent activity codes override rental-agent VAT to zero', async () => {
  const params = await parameter();
  for (const code of ['AGENT_LOTTERY', 'AGENT_INSURANCE', 'AGENT_MULTI_LEVEL']) {
    const result = calculateDraftTaxV2(params, input({ period_revenue_events: [sale(code, code, 2_000_000_000)] }));
    const line = result.activity_lines.find(value => value.industry_group === 'RENTAL_AGENT')!;
    assert.equal(line.vat_ytd_vnd, 0, code);
    assert.equal(line.pit_ytd_vnd, 50_000_000, code);
  }
});

test('BA v2 draft: household revenue across all six activities is conserved and calculated by sector', async () => {
  const groups = ['GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'];
  const result = calculateDraftTaxV2(await parameter(), input({ period_revenue_events: groups.map((group, index) =>
    sale(`multi-${index}`, group, 200_000_000)) }));
  assert.equal(result.revenue_ytd_vnd, 1_200_000_000);
  assert.equal(result.activity_lines.reduce((sum, line) => sum + line.revenue_ytd_vnd, 0), 1_200_000_000);
  assert.equal(result.activity_lines.length, 6);
});
