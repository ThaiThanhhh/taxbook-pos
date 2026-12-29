import Ajv2020, { AnySchema } from 'ajv/dist/2020';
import addFormats from 'ajv-formats';
import { INDUSTRY_GROUPS, parseV2TaxParameter, TaxCalculationPolicy, V2TaxParameter } from './tax-parameter-config';

type JsonObject = Record<string, unknown>;

const sourceSchema: AnySchema = {
  $schema: 'https://json-schema.org/draft/2020-12/schema',
  type: 'object',
  required: ['schema_version', 'status', 'version', 'effective_from', 'effective_to', 'threshold_vnd', 'sectors', 'rates', 'pit_methods', 'brackets', 'deductible_expense', 'rounding', 'legal_basis', 'decisions', 'open_questions'],
  properties: {
    schema_version: { const: 2 },
    status: { const: 'DRAFT_UNVERIFIED' },
    version: { type: 'string', minLength: 1 },
    effective_from: { type: 'string', format: 'date' },
    effective_to: { type: ['string', 'null'], format: 'date' },
    threshold_vnd: { type: 'integer', minimum: 0, maximum: Number.MAX_SAFE_INTEGER },
    sectors: {
      type: 'object',
      required: ['GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'],
      properties: Object.fromEntries(['GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'].map(group => [group, {
        type: 'object', required: ['vat', 'pit_ratio'],
        properties: { vat: { type: 'number', minimum: 0, maximum: 1 }, pit_ratio: { type: 'number', minimum: 0, maximum: 1 },
          vat_exempt_activities: { type: 'array', uniqueItems: true, items: { type: 'string', minLength: 1 } } },
      }])),
    },
    rates: { type: 'object', minProperties: 6 },
    pit_methods: { type: 'object', required: ['NONE', 'RATIO_OVER_THRESHOLD', 'PROFIT_15', 'PROFIT_17', 'PROFIT_20'] },
    brackets: { type: 'array', minItems: 4, maxItems: 4, items: {
      type: 'object', required: ['id', 'revenue_from_exclusive', 'revenue_to_inclusive', 'vat', 'pit', 'filing', 'annual_settlement'],
      properties: {
        id: { enum: ['B0', 'B1', 'B2', 'B3'] },
        revenue_from_exclusive: { type: ['integer', 'null'], minimum: 0, maximum: Number.MAX_SAFE_INTEGER },
        revenue_to_inclusive: { type: ['integer', 'null'], minimum: 0, maximum: Number.MAX_SAFE_INTEGER },
        vat: { enum: ['NONE', 'RATIO_REVENUE'] },
        pit: { type: 'array', minItems: 1, items: { type: 'string' } },
        filing: { enum: ['ANNUAL_REVENUE_NOTICE', 'QUARTERLY', 'MONTHLY'] },
        annual_settlement: { type: ['boolean', 'string'] },
      },
    } },
    deductible_expense: { type: 'object', required: ['cash_limit_vnd'], properties: { cash_limit_vnd: { type: 'integer', minimum: 0, maximum: Number.MAX_SAFE_INTEGER } } },
    rounding: { type: 'object', required: ['mode'], properties: { mode: { enum: ['FLOOR', 'HALF_UP'] } } },
    legal_basis: { type: 'array', minItems: 1, items: { type: 'object', required: ['doc', 'use', 'verified'], properties: { doc: { type: 'string' }, use: { type: 'string' }, verified: { type: 'boolean' } } } },
    decisions: { type: 'array', minItems: 1, items: { type: 'object', required: ['id', 'status'] } },
    open_questions: { type: 'array', items: { type: 'string' } },
  },
};
const sourceAjv = new Ajv2020({ allErrors: true, strict: false });
addFormats(sourceAjv, ['date']);
const validateSource = sourceAjv.compile(sourceSchema);

function object(value: unknown, field: string): JsonObject {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error(`${field} must be an object`);
  return value as JsonObject;
}

function text(value: unknown, field: string): string {
  if (typeof value !== 'string' || value.trim() === '') throw new Error(`${field} must be a non-empty string`);
  return value;
}

function array(value: unknown, field: string): unknown[] {
  if (!Array.isArray(value)) throw new Error(`${field} must be an array`);
  return value;
}

function finiteRate(value: unknown, field: string): number {
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0 || value > 1) {
    throw new Error(`${field} must be a decimal rate from 0 through 1`);
  }
  return value;
}

/** Converts Ngoc Thai's source v2 draft JSON into the engine's strict v2 shape.
 * The source object is never promoted to APPROVED; the normalised result stays draft-only.
 */
export function adaptBaTaxParameterV2(source: unknown): V2TaxParameter {
  const raw = object(source, 'BA tax parameter');
  if (!validateSource(raw)) {
    const errors = validateSource.errors?.map(error => `${error.instancePath || '/'} ${error.message}`).join('; ');
    throw new Error(`Invalid BA v2 tax parameter schema: ${errors ?? 'invalid source object'}`);
  }
  if (raw.schema_version !== 2) throw new Error('BA tax parameter schema_version must be 2');
  if (raw.status !== 'DRAFT_UNVERIFIED') throw new Error('BA tax parameter adapter accepts draft input only');
  const sectors = object(raw.sectors, 'sectors');
  const rates = object(raw.rates, 'rates');
  const methods = object(raw.pit_methods, 'pit_methods');
  const bracketSources = array(raw.brackets, 'brackets').map((item, index) => object(item, `brackets[${index}]`));
  const sectorNames: readonly string[] = INDUSTRY_GROUPS;
  if (sectorNames.some(name => !sectors[name] || !rates[name])) throw new Error('BA v2 source must define all six industry groups');
  if (bracketSources.length !== 4 || ['B0', 'B1', 'B2', 'B3'].some(code => !bracketSources.some(bracket => bracket.id === code))) {
    throw new Error('BA v2 source must define B0, B1, B2 and B3 exactly once');
  }

  const industryGroups: Record<string, { vat_rate: number | null; pit_ratio: number }> = {};
  const activityCodes: Record<string, { industry_group: string; vat_rate_override?: number }> = {};
  for (const name of sectorNames) {
    const sector = object(sectors[name], `sectors.${name}`);
    const rate = object(rates[name], `rates.${name}`);
    const vatRate = finiteRate(rate.vat, `rates.${name}.vat`);
    const pitRate = finiteRate(rate.pit_ratio, `rates.${name}.pit_ratio`);
    industryGroups[name] = { vat_rate: vatRate, pit_ratio: pitRate };
    for (const activity of array(sector.vat_exempt_activities ?? [], `sectors.${name}.vat_exempt_activities`)) {
      const code = text(activity, `sectors.${name}.vat_exempt_activities[]`);
      activityCodes[code] = { industry_group: name, vat_rate_override: 0 };
    }
  }
  for (const [name, rateValue] of Object.entries(rates)) {
    if (!sectorNames.includes(name)) throw new Error(`Unknown BA rate group: ${name}`);
    const rate = object(rateValue, `rates.${name}`);
    const sector = object(sectors[name], `sectors.${name}`);
    if (finiteRate(rate.vat, `rates.${name}.vat`) !== finiteRate(sector.vat, `sectors.${name}.vat`) ||
        finiteRate(rate.pit_ratio, `rates.${name}.pit_ratio`) !== finiteRate(sector.pit_ratio, `sectors.${name}.pit_ratio`)) {
      throw new Error(`Duplicate BA rates disagree with sectors.${name}`);
    }
  }

  const brackets = bracketSources.map((bracket, index) => {
    const code = text(bracket.id, `brackets[${index}].id`);
    const lower = bracket.revenue_from_exclusive;
    const upper = bracket.revenue_to_inclusive;
    const vatKind = bracket.vat;
    const pit = array(bracket.pit, `brackets.${code}.pit`).map(item => text(item, `brackets.${code}.pit[]`));
    let pitFormula: JsonObject;
    if (pit.length === 1 && pit[0] === 'NONE') pitFormula = { method: 'NONE' };
    else if (pit.includes('RATIO_OVER_THRESHOLD') && pit.includes('PROFIT_15')) {
      const income = object(methods.PROFIT_15, 'pit_methods.PROFIT_15');
      pitFormula = {
        method: 'CHOICE', threshold_ref: 'annual_exemption_threshold_vnd',
        rate_ref: 'industry_groups.pit_ratio', profit_rate: finiteRate(income.rate, 'pit_methods.PROFIT_15.rate'),
        alternatives: ['EXCESS_REVENUE_TIMES_ACTIVITY_RATIO', 'PROFIT_TIMES_RATE'],
      };
    } else {
      const incomeName = pit.find(item => item.startsWith('PROFIT_'));
      if (!incomeName) throw new Error(`Unsupported BA PIT method in ${code}`);
      const income = object(methods[incomeName], `pit_methods.${incomeName}`);
      pitFormula = { method: 'PROFIT_TIMES_RATE', rate: finiteRate(income.rate, `pit_methods.${incomeName}.rate`) };
    }
    if (vatKind !== 'NONE' && vatKind !== 'RATIO_REVENUE') throw new Error(`Unsupported BA VAT method in ${code}`);
    const filing = text(bracket.filing, `brackets.${code}.filing`);
    const filingPeriod = filing === 'ANNUAL_REVENUE_NOTICE' ? 'YEARLY_BY_31_JAN' :
      filing === 'QUARTERLY' ? 'QUARTERLY' : filing === 'MONTHLY' ? 'MONTHLY_BY_20TH' : undefined;
    if (!filingPeriod) throw new Error(`Unsupported BA filing period in ${code}`);
    const settlement = bracket.annual_settlement === false ? 'NONE' :
      bracket.annual_settlement === 'ONLY_IF_PROFIT_METHOD' ? 'PROFIT_METHOD_ONLY' :
        bracket.annual_settlement === true ? 'REQUIRED' : undefined;
    if (!settlement) throw new Error(`Unsupported BA annual settlement in ${code}`);
    return {
      code,
      revenue_min_vnd: lower === null ? 0 : Number(lower),
      revenue_min_inclusive: lower === null,
      revenue_max_vnd: upper === null ? null : Number(upper),
      revenue_max_inclusive: true,
      vat_formula: { method: vatKind === 'NONE' ? 'NONE' : 'REVENUE_TIMES_ACTIVITY_RATE', ...(vatKind === 'NONE' ? {} : { base: 'FULL_REVENUE' }) },
      pit_formula: pitFormula,
      filing_period: filingPeriod,
      annual_settlement: settlement,
    };
  });

  const legalBasis = array(raw.legal_basis, 'legal_basis').map((item, index) => {
    const entry = object(item, `legal_basis[${index}]`);
    const verified = entry.verified === true ? 'verified=true' : 'verified=false';
    return `${text(entry.doc, `legal_basis[${index}].doc`)} — ${text(entry.use, `legal_basis[${index}].use`)} (${verified})`;
  });
  const cashLimit = object(raw.deductible_expense, 'deductible_expense');
  const sourceDecisions = array(raw.decisions, 'decisions').map(item => {
    const decision = object(item, 'decisions[]');
    return `${text(decision.id, 'decisions[].id')}: ${text(decision.status, 'decisions[].status')}`;
  });
  const questions = array(raw.open_questions, 'open_questions').map((item, index) => text(item, `open_questions[${index}]`));
  const version = text(raw.version, 'version');
  const transition = object(raw.mid_year_crossing, 'mid_year_crossing');
  const allocation = object(methods.RATIO_OVER_THRESHOLD, 'pit_methods.RATIO_OVER_THRESHOLD').deduction_allocation;
  const currentPeriodVat = transition.vat_rule === 'CURRENT_PERIOD_FROM_CROSSING';
  const legacyVat = transition.vat_rule === 'CUMULATIVE_CATCH_UP';
  if (!(currentPeriodVat && transition.pit_rule === 'CUMULATIVE_MINUS_DECLARED') &&
      !(legacyVat && transition.pit_rule === 'CUMULATIVE_CATCH_UP')) {
    throw new Error('Unsupported BA mid-year VAT/PIT policy');
  }
  let thresholdAllocation: TaxCalculationPolicy['threshold_allocation'];
  if (allocation === 'HIGHEST_PIT_RATE_FIRST') {
    thresholdAllocation = allocation;
    if (sectorNames.some((name, index) => object(sectors[name], name).order !== index + 1)) {
      throw new Error('BA sector order differs from the configured threshold allocation order');
    }
  } else if (allocation === 'PROPORTIONAL_TO_REVENUE') {
    thresholdAllocation = 'PRO_RATA_NET_REVENUE';
  } else {
    throw new Error('Unsupported BA threshold allocation');
  }
  const rental = raw.real_estate_rental === undefined ? undefined : object(raw.real_estate_rental, 'real_estate_rental');
  if (rental) {
    if (rental.engine_scope !== 'OUT_OF_SCOPE_WHEN_MIXED_OR_OVER_3B' || rental.profit_method_allowed !== false ||
        rental.offset_with_other_sectors !== false || rental.vat !== industryGroups.RENTAL_AGENT.vat_rate ||
        industryGroups.RENTAL_AGENT.pit_ratio !== 0.05) {
      throw new Error('Unsupported BA real estate rental policy');
    }
    activityCodes.PROPERTY_RENTAL = { industry_group: 'RENTAL_AGENT' };
  }
  const lecturerReview = raw.lecturer_review === undefined ? undefined : object(raw.lecturer_review, 'lecturer_review');
  if (lecturerReview && lecturerReview.scope !== 'COURSE_EVALUATION_ONLY') {
    throw new Error('BA lecturer review must be limited to course evaluation');
  }
  const normalized = {
    schema_version: 2,
    version,
    status: 'DRAFT_UNVERIFIED',
    effective_from: text(raw.effective_from, 'effective_from'),
    effective_to: raw.effective_to === null ? null : text(raw.effective_to, 'effective_to'),
    annual_exemption_threshold_vnd: Number(raw.threshold_vnd),
    industry_groups: industryGroups,
    activity_codes: activityCodes,
    brackets,
    legal_basis: legalBasis,
    calculation_policy: {
      status: 'DRAFT_UNVERIFIED',
      rounding: object(raw.rounding, 'rounding').mode,
      threshold_transition: 'RECOMPUTE_YTD_SUBTRACT_DECLARED',
      threshold_allocation: thresholdAllocation,
      ...(currentPeriodVat ? { vat_transition: 'CURRENT_PERIOD_FROM_CROSSING' } : {}),
      ...(rental ? { real_estate_rental_scope: 'PURE_UP_TO_RATIO_BRACKET' } : {}),
      unallocated_revenue: raw.unsplit_revenue_rule === 'HIGHEST_RATE_SECTOR' ? 'HIGHEST_CONFIGURED_RATE' : 'REJECT',
      unallocated_expense: 'REJECT',
      negative_profit: 'FLOOR_ZERO',
      negative_revenue: 'FLOOR_ZERO',
      null_vat: 'REJECT',
      deductible_expense: {
        require_business_related: true,
        require_documentation: true,
        non_cash_threshold_vnd: Number(cashLimit.cash_limit_vnd),
      },
    },
    fixture_context: {
      source_document: `Ngọc Thái BA branch ${version} JSON; source commit ${currentPeriodVat ? '40f3f69d790340057eb4ce8d19f140f237c94db3' : 'e9ca2dce5dae1f1ad01130d82ffa8f7a076a7cc9'}; DRAFT_UNVERIFIED`,
      verified: false,
      ...(lecturerReview ? { lecturer_review: {
        scope: lecturerReview.scope,
        recorded_at: text(lecturerReview.recorded_at, 'lecturer_review.recorded_at'),
        result: text(lecturerReview.result, 'lecturer_review.result'),
      } } : {}),
      assumptions: [
        `BA decisions: ${sourceDecisions.join('; ')}. PROPOSED decisions remain draft policy only.`,
        ...questions.map(question => `Open BA question: ${question}`),
        'Unallocated expense is rejected because the BA source does not define an allocation rule.',
        'HIGHEST_RATE_SECTOR is applied only among active classified sectors, ordered by max(configured VAT, ratio PIT); ties are deterministic by sector code.',
      ],
    },
  };
  return parseV2TaxParameter(normalized);
}
