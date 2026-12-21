/** JSON Schema for the sandbox-only v2 tax parameter format. */
export const TAX_PARAMETER_SCHEMA_V2 = {
  $schema: 'https://json-schema.org/draft/2020-12/schema',
  $id: 'https://taxbook.local/schemas/tax-parameter-v2.json',
  title: 'TaxBook tax parameter v2',
  type: 'object',
  additionalProperties: false,
  required: [
    'schema_version', 'version', 'status', 'effective_from', 'effective_to',
    'annual_exemption_threshold_vnd', 'industry_groups', 'activity_codes',
    'brackets', 'legal_basis',
  ],
  oneOf: [
    { properties: { status: { const: 'DRAFT_UNVERIFIED' } }, required: ['status'] },
    {
      properties: {
        status: { const: 'APPROVED' },
        id: { type: 'string', minLength: 1 },
        approved_by: { type: 'string', minLength: 1 },
      },
      required: ['status', 'id', 'approved_by'],
    },
  ],
  properties: {
    schema_version: { const: 2 },
    id: { type: 'string', minLength: 1 },
    version: { type: 'string', minLength: 1 },
    status: { enum: ['DRAFT_UNVERIFIED', 'APPROVED'] },
    approved_by: { type: 'string', minLength: 1 },
    effective_from: { type: 'string', format: 'date' },
    effective_to: { type: ['string', 'null'], format: 'date' },
    annual_exemption_threshold_vnd: { type: 'integer', minimum: 0, maximum: Number.MAX_SAFE_INTEGER },
    industry_groups: {
      type: 'object', additionalProperties: false,
      required: ['GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'],
      properties: {
        GOODS_DISTRIBUTION: { $ref: '#/$defs/groupRate' },
        SERVICE: { $ref: '#/$defs/groupRate' },
        PRODUCTION_TRANSPORT: { $ref: '#/$defs/groupRate' },
        RENTAL_AGENT: { $ref: '#/$defs/groupRate' },
        DIGITAL_CONTENT: { $ref: '#/$defs/groupRate' },
        OTHER: { $ref: '#/$defs/groupRate' },
      },
    },
    activity_codes: {
      type: 'object', minProperties: 1, additionalProperties: {
        type: 'object', additionalProperties: false, required: ['industry_group'],
        properties: { industry_group: { enum: ['GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'] } },
      },
    },
    brackets: { type: 'array', minItems: 4, maxItems: 4, items: { $ref: '#/$defs/bracket' } },
    legal_basis: { type: 'array', minItems: 1, items: { type: 'string', minLength: 1 } },
    fixture_context: {
      type: 'object', additionalProperties: false, required: ['source_document', 'verified', 'assumptions'],
      properties: {
        source_document: { type: 'string', minLength: 1 },
        verified: { type: 'boolean' },
        assumptions: { type: 'array', minItems: 1, items: { type: 'string', minLength: 1 } },
      },
    },
  },
  $defs: {
    rate: { type: ['number', 'null'], minimum: 0, maximum: 1 },
    groupRate: {
      type: 'object', additionalProperties: false, required: ['vat_rate', 'pit_ratio'],
      properties: { vat_rate: { $ref: '#/$defs/rate' }, pit_ratio: { type: 'number', minimum: 0, maximum: 1 } },
    },
    bracket: {
      type: 'object', additionalProperties: false,
      required: ['code', 'revenue_min_vnd', 'revenue_min_inclusive', 'revenue_max_vnd', 'revenue_max_inclusive', 'vat_formula', 'pit_formula', 'filing_period', 'annual_settlement'],
      properties: {
        code: { enum: ['B0', 'B1', 'B2', 'B3'] },
        revenue_min_vnd: { type: 'integer', minimum: 0, maximum: Number.MAX_SAFE_INTEGER },
        revenue_min_inclusive: { type: 'boolean' },
        revenue_max_vnd: { type: ['integer', 'null'], minimum: 0, maximum: Number.MAX_SAFE_INTEGER },
        revenue_max_inclusive: { type: 'boolean' },
        vat_formula: {
          type: 'object', additionalProperties: false, required: ['method'],
          properties: { method: { enum: ['NONE', 'REVENUE_TIMES_ACTIVITY_RATE'] }, base: { const: 'FULL_REVENUE' } },
        },
        pit_formula: {
          type: 'object', additionalProperties: false, required: ['method'],
          properties: {
            method: { enum: ['NONE', 'EXCESS_REVENUE_TIMES_ACTIVITY_RATIO', 'PROFIT_TIMES_RATE', 'CHOICE'] },
            threshold_ref: { const: 'annual_exemption_threshold_vnd' },
            rate_ref: { const: 'industry_groups.pit_ratio' },
            rate: { type: 'number', minimum: 0, maximum: 1 },
            alternatives: { type: 'array', minItems: 2, uniqueItems: true, items: { enum: ['EXCESS_REVENUE_TIMES_ACTIVITY_RATIO', 'PROFIT_TIMES_RATE'] } },
          },
        },
        filing_period: { enum: ['YEARLY_BY_31_JAN', 'QUARTERLY_END_OF_NEXT_MONTH', 'QUARTERLY', 'MONTHLY_BY_20TH'] },
        annual_settlement: { enum: ['NONE', 'PROFIT_METHOD_ONLY', 'REQUIRED'] },
      },
    },
  },
} as const;
