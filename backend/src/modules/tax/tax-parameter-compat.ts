import type { ActivityRate } from './tax-parameter-config';

function object(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function ratio(value: unknown, field: string, nullable = false): number | null {
  if (nullable && value === null) return null;
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0 || value > 1) {
    throw new Error(`${field} must be a tax ratio from 0 through 1`);
  }
  return value;
}

/** Normalize v0/v1 rate spellings while preserving the original JSON outside this adapter. */
export function normalizeLegacyRates(rawRates: unknown): Readonly<Record<string, ActivityRate>> {
  if (!object(rawRates) || Object.keys(rawRates).length === 0) throw new Error('Legacy tax rates required');
  const normalized: Record<string, ActivityRate> = {};
  for (const [activity, value] of Object.entries(rawRates)) {
    if (!object(value)) throw new Error(`Invalid legacy rates for ${activity}`);
    const hasRatio = Object.hasOwn(value, 'pit_ratio');
    const hasRevenue = Object.hasOwn(value, 'pit_revenue');
    if (!hasRatio && !hasRevenue) throw new Error(`Missing legacy PIT ratio for ${activity}`);
    const pitRatio = hasRatio ? ratio(value.pit_ratio, `${activity}.pit_ratio`) : ratio(value.pit_revenue, `${activity}.pit_revenue`);
    if (hasRatio && hasRevenue && value.pit_ratio !== value.pit_revenue) {
      throw new Error(`Conflicting pit_ratio and pit_revenue for ${activity}`);
    }
    normalized[activity] = {
      vat_rate: ratio(value.vat, `${activity}.vat`, true),
      pit_ratio: pitRatio as number,
    };
  }
  return Object.freeze(normalized);
}
