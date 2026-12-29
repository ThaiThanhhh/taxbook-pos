import { test } from 'node:test';
import assert from 'node:assert/strict';
import fc from 'fast-check';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { parseTaxParameter, V2TaxParameter } from './tax-parameter-config';
import { calculateDraftTaxV2 } from './tax-engine-v2';
import { allocateProRataVnd } from './tax-engine-v2.money';

async function parameter(): Promise<V2TaxParameter> {
  const raw = JSON.parse(await readFile(resolve('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json'), 'utf8'));
  const parsed = parseTaxParameter(raw);
  if (parsed.legacy) throw new Error('v2 fixture expected');
  return parsed;
}
function sale(id: string, amount_vnd: number) { return { id, activity_code: 'GOODS_DISTRIBUTION', kind: 'SALE' as const, amount_vnd }; }

test('property: pro-rata allocation conserves every signed integer amount exactly', () => {
  fc.assert(fc.property(
    fc.integer({ min: -1_000_000_000, max: 1_000_000_000 }),
    fc.array(fc.integer({ min: 0, max: 1_000_000 }), { minLength: 1, maxLength: 8 }),
    (amountVnd, weightsArray) => {
      const normalized = weightsArray.some(value => value > 0) ? weightsArray : [1, ...weightsArray.slice(1)];
      const weights = Object.fromEntries(normalized.map((weight, index) => [`G${index}`, weight]));
      const result = allocateProRataVnd(amountVnd, weights);
      assert.equal(Object.values(result).reduce((sum, value) => sum + value, 0), amountVnd);
      assert.deepEqual(Object.keys(result).sort(), Object.keys(weights).sort());
    },
  ), { numRuns: 250 });
});

test('property: configured ratio PIT and VAT are monotonic within the same revenue bracket', async () => {
  const params = await parameter();
  fc.assert(fc.property(
    fc.integer({ min: 1_000_000_001, max: 2_999_000_000 }),
    fc.integer({ min: 1, max: 1_000_000 }),
    (base, increment) => {
      const before = calculateDraftTaxV2(params, {
        as_of: '2026-12-31', pit_method: 'RATIO', ytd_revenue_by_activity: {},
        ytd_eligible_expense_by_activity: {}, period_revenue_events: [sale('before', base)], period_expenses: [],
        previously_declared_vat_vnd: 0, previously_declared_pit_vnd: 0,
      });
      const after = calculateDraftTaxV2(params, {
        as_of: '2026-12-31', pit_method: 'RATIO', ytd_revenue_by_activity: {},
        ytd_eligible_expense_by_activity: {}, period_revenue_events: [sale('after', base + increment)], period_expenses: [],
        previously_declared_vat_vnd: 0, previously_declared_pit_vnd: 0,
      });
      assert.equal(before.bracket_code, 'B1');
      assert.equal(after.bracket_code, 'B1');
      assert.ok(after.vat_ytd_vnd! >= before.vat_ytd_vnd!);
      assert.ok(after.pit_ytd_vnd >= before.pit_ytd_vnd);
    },
  ), { numRuns: 100 });
});
