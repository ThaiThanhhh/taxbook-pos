import Ajv2020, { AnySchema } from 'ajv/dist/2020';
import addFormats from 'ajv-formats';
import { date } from '../ledger/helpers';
import { TAX_PARAMETER_SCHEMA_V2 } from './tax-parameter.schema.v2';
import { normalizeLegacyRates } from './tax-parameter-compat';
import { validateV2TaxParameterSemantics } from './tax-parameter-validation';
import { selectApprovedTaxParameter as selectEffectiveTaxParameter, validateTaxParameterVersionSet } from './tax-parameter-validation';

export const INDUSTRY_GROUPS = [
  'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER',
] as const;
export type IndustryGroup = typeof INDUSTRY_GROUPS[number];
export type TaxParameterStatus = 'DRAFT_UNVERIFIED' | 'APPROVED';

export interface ActivityRate { vat_rate: number | null; pit_ratio: number }
export interface TaxCalculationPolicy {
  status: 'DRAFT_UNVERIFIED';
  rounding: 'FLOOR' | 'HALF_UP';
  threshold_transition: 'RECOMPUTE_YTD_SUBTRACT_DECLARED';
  vat_transition?: 'CURRENT_PERIOD_FROM_CROSSING';
  real_estate_rental_scope?: 'PURE_UP_TO_RATIO_BRACKET';
  threshold_allocation: 'PRO_RATA_NET_REVENUE' | 'LOWEST_ACTIVITY_CODE_FIRST' | 'REJECT_MULTI_ACTIVITY' | 'HIGHEST_PIT_RATE_FIRST';
  unallocated_revenue: 'PRO_RATA_GROSS_CLASSIFIED' | 'HIGHEST_CONFIGURED_RATE' | 'MAP_TO_OTHER' | 'REJECT';
  unallocated_expense: 'PRO_RATA_NET_REVENUE' | 'MAP_TO_OTHER' | 'REJECT';
  negative_profit: 'FLOOR_ZERO' | 'CARRY_FORWARD_WITHIN_ACTIVITY';
  negative_revenue: 'FLOOR_ZERO' | 'REPORT_CREDIT';
  null_vat: 'REJECT' | 'REPORT_UNSPECIFIED';
  deductible_expense: {
    require_business_related: boolean;
    require_documentation: boolean;
    non_cash_threshold_vnd: number;
  };
}
export interface V2TaxParameter {
  source_schema_version: 2;
  legacy: false;
  schema_version: 2;
  version: string;
  status: TaxParameterStatus;
  approved_by?: string;
  effective_from: string;
  effective_to: string | null;
  annual_exemption_threshold_vnd: number;
  industry_groups: Readonly<Record<IndustryGroup, ActivityRate>>;
  activity_codes: Readonly<Record<string, { industry_group: IndustryGroup; vat_rate_override?: number | null }>>;
  brackets: readonly Readonly<Record<string, unknown>>[];
  calculation_policy: Readonly<TaxCalculationPolicy>;
  legal_basis: readonly string[];
  fixture_context?: Readonly<Record<string, unknown>>;
  raw: Readonly<Record<string, unknown>>;
}

export interface LegacyTaxParameter {
  source_schema_version: 1;
  legacy: true;
  version: string;
  status: TaxParameterStatus;
  effective_from: string;
  effective_to: string | null;
  legal_basis: readonly string[];
  rates: Readonly<Record<string, ActivityRate>>;
  raw: Readonly<Record<string, unknown>>;
}
export type TaxParameterConfig = LegacyTaxParameter | V2TaxParameter;

const ajv = new Ajv2020({ allErrors: true, strict: true });
addFormats(ajv, ['date']);
const validateV2Schema = ajv.compile(TAX_PARAMETER_SCHEMA_V2 as unknown as AnySchema);

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function immutableCopy<T>(value: T): T {
  if (value && typeof value === 'object' && !Object.isFrozen(value)) {
    Object.freeze(value);
    for (const child of Object.values(value as Record<string, unknown>)) immutableCopy(child);
  }
  return value;
}

/** Parse a schema v2 JSON object without mutating the caller's source data. */
export function parseV2TaxParameter(raw: unknown): V2TaxParameter {
  if (!isRecord(raw) || !validateV2Schema(raw)) {
    const errors = validateV2Schema.errors?.map(error => `${error.instancePath || '/'} ${error.message}`).join('; ');
    throw new Error(`Invalid v2 tax parameter schema: ${errors ?? 'expected a JSON object'}`);
  }
  const parsed = { ...structuredClone(raw), raw: structuredClone(raw) } as unknown as V2TaxParameter;
  validateV2TaxParameterSemantics(parsed);
  return immutableCopy({ ...parsed, source_schema_version: 2 as const, legacy: false as const });
}

function parseLegacyTaxParameter(raw: Record<string, unknown>): LegacyTaxParameter {
  if (raw.schema_version !== undefined && raw.schema_version !== 1) throw new Error('Unsupported tax parameter schema_version');
  if (typeof raw.version !== 'string' || !raw.version.trim()) throw new Error('Tax parameter version required');
  if (raw.status !== 'DRAFT_UNVERIFIED' && raw.status !== 'APPROVED') throw new Error('Unknown tax parameter status');
  if (typeof raw.effective_from !== 'string') throw new Error('effective_from required');
  date(raw.effective_from, 'effective_from');
  const effectiveTo = raw.effective_to;
  if (effectiveTo !== undefined && effectiveTo !== null) {
    if (typeof effectiveTo !== 'string') throw new Error('effective_to must be a date or null');
    date(effectiveTo, 'effective_to');
    if (effectiveTo < raw.effective_from) throw new Error('Invalid effective range');
  }
  if (!Array.isArray(raw.legal_basis) || raw.legal_basis.length === 0 ||
      raw.legal_basis.some(item => typeof item !== 'string' || !item.trim())) throw new Error('Legal basis required');
  return immutableCopy({
    source_schema_version: 1 as const, legacy: true as const,
    version: raw.version, status: raw.status,
    effective_from: raw.effective_from, effective_to: typeof effectiveTo === 'string' ? effectiveTo : null,
    legal_basis: [...raw.legal_basis], rates: normalizeLegacyRates(raw.rates), raw: structuredClone(raw),
  }) as LegacyTaxParameter;
}

/** Dispatch old records through a read-only adapter; never rewrite stored parameters. */
export function parseTaxParameter(raw: unknown): TaxParameterConfig {
  if (!isRecord(raw)) throw new Error('Tax parameter must be a JSON object');
  if (raw.schema_version === 2) return parseV2TaxParameter(raw);
  return parseLegacyTaxParameter(raw);
}

export function validateTaxParameterSet(rawParameters: readonly unknown[]): TaxParameterConfig[] {
  const parameters = rawParameters.map(parseTaxParameter);
  validateTaxParameterVersionSet(parameters);
  return parameters;
}

export function selectApprovedTaxParameter(parameters: readonly TaxParameterConfig[], asOf: string): TaxParameterConfig | undefined {
  date(asOf, 'as_of');
  return selectEffectiveTaxParameter(parameters, asOf);
}

/** Use the parameter version already attached to an existing period; never pick a newer one. */
export function resolvePinnedTaxParameter(version: string, parameters: readonly TaxParameterConfig[]): TaxParameterConfig {
  const pinned = parameters.find(parameter => parameter.version === version);
  if (!pinned) throw new Error(`Pinned tax parameter version not found: ${version}`);
  return pinned;
}
