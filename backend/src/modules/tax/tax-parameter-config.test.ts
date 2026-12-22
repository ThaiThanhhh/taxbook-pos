import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import {
  parseTaxParameter,
  resolvePinnedTaxParameter,
  selectApprovedTaxParameter,
  validateTaxParameterSet,
} from './tax-parameter-config';
import { adaptBaTaxParameterV2 } from './tax-parameter-ba-v2';

async function v2Fixture(): Promise<Record<string, unknown>> {
  const source = JSON.parse(await readFile(resolve('../tax/tax-params.v1.json'), 'utf8'));
  return structuredClone(adaptBaTaxParameterV2(source).raw) as Record<string, unknown>;
}

function legacyV1(): Record<string, unknown> {
  return {
    version: '2026.1-draft', status: 'DRAFT_UNVERIFIED', effective_from: '2026-01-01',
    threshold_vnd: 1_000_000_000, vat_base: 'FULL_REVENUE',
    pit_methods: { PROFIT_15: 'draft' }, filing_period: 'TO_BE_CONFIRMED',
    rates: {
      GOODS_DISTRIBUTION: { vat: 0.01, pit_ratio: 0.005 },
      RENTAL_AGENT: { vat: null, pit_ratio: 0.05 },
    }, legal_basis: ['BA draft source'],
  };
}

test('schema v2 parses six groups, four brackets and special agent activity mappings as draft', async () => {
  const fixture = await v2Fixture();
  const parsed = parseTaxParameter(fixture);
  assert.equal(parsed.version, '2026.2-draft');
  assert.equal(parsed.status, 'DRAFT_UNVERIFIED');
  assert.equal(parsed.source_schema_version, 2);
  assert.equal(parsed.legacy, false);
  if (parsed.legacy) assert.fail('expected v2 config');
  assert.deepEqual(Object.keys(parsed.industry_groups).sort(), [
    'DIGITAL_CONTENT', 'GOODS_DISTRIBUTION', 'OTHER', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'SERVICE',
  ]);
  assert.deepEqual(parsed.brackets.map(bracket => bracket.code), ['B0', 'B1', 'B2', 'B3']);
  assert.equal(parsed.activity_codes.AGENT_INSURANCE.industry_group, 'RENTAL_AGENT');
  assert.equal(parsed.activity_codes.AGENT_LOTTERY.industry_group, 'RENTAL_AGENT');
  assert.equal(parsed.activity_codes.AGENT_MULTI_LEVEL.industry_group, 'RENTAL_AGENT');
  assert.equal(parsed.industry_groups.RENTAL_AGENT.vat_rate, 0.05);
  assert.equal(parsed.industry_groups.DIGITAL_CONTENT.vat_rate, 0.05);
  assert.equal(parsed.activity_codes.AGENT_INSURANCE.vat_rate_override, 0);
  assert.equal(parsed.calculation_policy.rounding, 'FLOOR');
  assert.equal(parsed.calculation_policy.unallocated_revenue, 'HIGHEST_CONFIGURED_RATE');
  assert.equal(parsed.calculation_policy.unallocated_expense, 'REJECT');
  assert.equal(parsed.fixture_context?.verified, false);
});

test('Ngoc Thai BA source file 2026.2-draft adapts to the engine without becoming approved', async () => {
  const source = JSON.parse(await readFile(resolve('../tax/tax-params.v1.json'), 'utf8'));
  const adapted = adaptBaTaxParameterV2(source);
  assert.equal(adapted.version, '2026.2-draft');
  assert.equal(adapted.status, 'DRAFT_UNVERIFIED');
  assert.equal(adapted.fixture_context?.verified, false);
  assert.equal(adapted.brackets.length, 4);
  assert.equal(adapted.industry_groups.RENTAL_AGENT.vat_rate, 0.05);
  assert.equal(adapted.activity_codes.AGENT_LOTTERY.vat_rate_override, 0);
  assert.throws(() => adaptBaTaxParameterV2({ ...source, status: 'APPROVED' }), /Invalid BA v2 tax parameter schema/);
  const missingGroup = structuredClone(source);
  delete missingGroup.sectors.OTHER;
  assert.throws(() => adaptBaTaxParameterV2(missingGroup), /Invalid BA v2 tax parameter schema/);
});

test('v0 pit_revenue and v1 pit_ratio normalize to the same read-only meaning', async () => {
  const oldV0 = JSON.parse(await readFile(resolve('../config/tax/tax-params.v0.json'), 'utf8'));
  const parsedV0 = parseTaxParameter(oldV0);
  const parsedV1 = parseTaxParameter(legacyV1());
  assert.equal(parsedV0.legacy, true);
  if (!parsedV1.legacy) assert.fail('expected legacy v1 config');
  assert.equal(parsedV0.rates.GOODS_DISTRIBUTION.pit_ratio, 0.005);
  assert.equal(parsedV1.rates.GOODS_DISTRIBUTION.pit_ratio, 0.005);
  assert.equal(parsedV0.raw.rates instanceof Object, true);
  assert.equal((parsedV0.raw.rates as Record<string, Record<string, unknown>>).GOODS_DISTRIBUTION.pit_revenue, 0.005);
  assert.throws(() => { (parsedV0.raw as Record<string, unknown>).version = 'changed'; }, TypeError);
});

test('legacy conflicting ratio aliases and unsupported schema are rejected', () => {
  const conflicting = legacyV1();
  (conflicting.rates as Record<string, Record<string, unknown>>).GOODS_DISTRIBUTION.pit_revenue = 0.006;
  assert.throws(() => parseTaxParameter(conflicting), /Conflicting pit_ratio and pit_revenue/);
  assert.throws(() => parseTaxParameter({ ...legacyV1(), schema_version: 3 }), /Unsupported/);
});

test('JSON Schema rejects missing groups, invalid dates, and incomplete approved metadata', async () => {
  const fixture = await v2Fixture();
  const missing = structuredClone(fixture);
  delete (missing.industry_groups as Record<string, unknown>).OTHER;
  assert.throws(() => parseTaxParameter(missing), /Invalid v2 tax parameter schema/);
  assert.throws(() => parseTaxParameter({ ...fixture, effective_from: '2026-02-30' }), /Invalid v2 tax parameter schema/);
  assert.throws(() => parseTaxParameter({ ...fixture, status: 'APPROVED' }), /Invalid v2 tax parameter schema/);
});

test('choice PIT formula requires an explicit configured income rate', async () => {
  const fixture = await v2Fixture();
  const b1 = (fixture.brackets as Array<Record<string, unknown>>).find(bracket => bracket.code === 'B1')!;
  delete ((b1.pit_formula as Record<string, unknown>).profit_rate);
  assert.throws(() => parseTaxParameter(fixture), /PIT profit rate missing for B1/);
});

test('duplicate versions, overlapping approved dates and missing sets are rejected', async () => {
  const fixture = await v2Fixture();
  assert.throws(() => validateTaxParameterSet([]), /empty/);
  assert.throws(() => validateTaxParameterSet([fixture, structuredClone(fixture)]), /Duplicate/);
  const approved = { ...fixture, id: 'fixture-id', approved_by: 'test-only-reviewer', status: 'APPROVED' };
  const overlap = { ...approved, version: 'fixture-next', effective_from: '2026-12-01' };
  assert.throws(() => validateTaxParameterSet([approved, overlap]), /overlap/);
});

test('draft is not selectable; existing period pin resolves its original parameter version', async () => {
  const fixture = await v2Fixture();
  const old = parseTaxParameter({ ...legacyV1(), version: 'legacy-pinned' });
  const newer = parseTaxParameter(fixture);
  assert.equal(selectApprovedTaxParameter([old, newer], '2026-12-31'), undefined);
  assert.equal(resolvePinnedTaxParameter('legacy-pinned', [old, newer]).version, 'legacy-pinned');
  assert.throws(() => resolvePinnedTaxParameter('missing-version', [old, newer]), /not found/);
});
