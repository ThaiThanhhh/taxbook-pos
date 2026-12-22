import type { V2TaxParameter } from './tax-parameter-config';

type Bracket = Readonly<Record<string, unknown>>;

function rangeBounds(bracket: Bracket): { low: number; high: number } {
  const minimum = bracket.revenue_min_vnd as number;
  const low = minimum + (bracket.revenue_min_inclusive === true ? 0 : 1);
  const maximum = bracket.revenue_max_vnd as number | null;
  const high = maximum === null ? Number.POSITIVE_INFINITY : maximum - (bracket.revenue_max_inclusive === true ? 0 : 1);
  return { low, high };
}

/** JSON Schema covers shape; these checks cover domain invariants over integer VND ranges. */
export function validateV2TaxParameterSemantics(parameter: V2TaxParameter): void {
  for (const [code, mapping] of Object.entries(parameter.activity_codes)) {
    if (!code.trim()) throw new Error('Activity code cannot be empty');
    if (mapping.vat_rate_override !== undefined && mapping.vat_rate_override !== null &&
        (!Number.isFinite(mapping.vat_rate_override) || mapping.vat_rate_override < 0 || mapping.vat_rate_override > 1)) {
      throw new Error(`Invalid VAT override for activity ${code}`);
    }
  }
  const expectedCodes = ['B0', 'B1', 'B2', 'B3'];
  const codes = parameter.brackets.map(bracket => bracket.code);
  if (codes.length !== 4 || new Set(codes).size !== 4 || expectedCodes.some(code => !codes.includes(code))) {
    throw new Error('V2 tax configuration must define B0, B1, B2 and B3 exactly once');
  }
  const ordered = [...parameter.brackets].sort((a, b) => Number(a.revenue_min_vnd) - Number(b.revenue_min_vnd));
  for (let index = 0; index < ordered.length; index++) {
    const bracket = ordered[index];
    const { low, high } = rangeBounds(bracket);
    if (low > high) throw new Error(`Empty revenue range for ${String(bracket.code)}`);
    if (index > 0) {
      const previous = ordered[index - 1];
      const previousBounds = rangeBounds(previous);
      if (low <= previousBounds.high) throw new Error(`Revenue brackets overlap: ${String(previous.code)} and ${String(bracket.code)}`);
      if (low !== previousBounds.high + 1) throw new Error(`Revenue brackets have a gap before ${String(bracket.code)}`);
    }
    const vat = bracket.vat_formula as Record<string, unknown>;
    if (vat.method === 'REVENUE_TIMES_ACTIVITY_RATE' && vat.base !== 'FULL_REVENUE') {
      throw new Error(`VAT formula base missing for ${String(bracket.code)}`);
    }
    const pit = bracket.pit_formula as Record<string, unknown>;
    if (pit.method === 'CHOICE' && (pit.threshold_ref !== 'annual_exemption_threshold_vnd' || pit.rate_ref !== 'industry_groups.pit_ratio')) {
      throw new Error(`PIT formula references missing for ${String(bracket.code)}`);
    }
    if (pit.method === 'CHOICE' && (typeof pit.profit_rate !== 'number' || pit.profit_rate < 0 || pit.profit_rate > 1)) {
      throw new Error(`PIT profit rate missing for ${String(bracket.code)}`);
    }
  }
}

export interface ParameterVersionRange {
  version: string;
  status: 'DRAFT_UNVERIFIED' | 'APPROVED';
  effective_from: string;
  effective_to: string | null;
}

/** Draft fixtures may coexist; overlapping approved windows would make selection ambiguous. */
export function validateTaxParameterVersionSet(parameters: readonly ParameterVersionRange[]): void {
  if (parameters.length === 0) throw new Error('Tax parameter configuration is empty');
  if (new Set(parameters.map(parameter => parameter.version)).size !== parameters.length) {
    throw new Error('Duplicate tax parameter version');
  }
  const approved = parameters.filter(parameter => parameter.status === 'APPROVED')
    .sort((left, right) => left.effective_from.localeCompare(right.effective_from));
  for (let index = 1; index < approved.length; index++) {
    const previous = approved[index - 1];
    if (previous.effective_to === null || previous.effective_to >= approved[index].effective_from) {
      throw new Error(`Approved tax parameter effective ranges overlap: ${previous.version} and ${approved[index].version}`);
    }
  }
}

export function selectApprovedTaxParameter<T extends ParameterVersionRange>(parameters: readonly T[], asOf: string): T | undefined {
  const matches = parameters.filter(parameter => parameter.status === 'APPROVED' &&
    parameter.effective_from <= asOf && (parameter.effective_to === null || parameter.effective_to >= asOf));
  if (matches.length > 1) throw new Error('Ambiguous approved tax parameter effective date');
  return matches[0];
}
