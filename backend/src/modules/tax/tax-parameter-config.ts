import Ajv2020, { AnySchema } from 'ajv/dist/2020';
import addFormats from 'ajv-formats';
import { TAX_PARAMETER_SCHEMA_V2 } from './tax-parameter.schema.v2';
import { validateV2TaxParameterSemantics } from './tax-parameter-validation';

export const INDUSTRY_GROUPS = [
  'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER',
] as const;
export type IndustryGroup = typeof INDUSTRY_GROUPS[number];
export type TaxParameterStatus = 'DRAFT_UNVERIFIED' | 'APPROVED';

export interface ActivityRate { vat_rate: number | null; pit_ratio: number }
export interface V2TaxParameter {
  schema_version: 2;
  version: string;
  status: TaxParameterStatus;
  approved_by?: string;
  effective_from: string;
  effective_to: string | null;
  annual_exemption_threshold_vnd: number;
  industry_groups: Readonly<Record<IndustryGroup, ActivityRate>>;
  activity_codes: Readonly<Record<string, { industry_group: IndustryGroup }>>;
  brackets: readonly Readonly<Record<string, unknown>>[];
  legal_basis: readonly string[];
  fixture_context: Readonly<Record<string, unknown>>;
  raw: Readonly<Record<string, unknown>>;
}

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
  return immutableCopy(parsed);
}
