import { ConflictException, ForbiddenException } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import type { SqlClient } from '../../common/database';
import { invalid, type Principal } from '../../common/http';
import { idempotent, lockHousehold, money } from '../ledger/helpers';
import type { ExpenseTaxDetails } from '../ledger/dto';
import { INDUSTRY_GROUPS, type V2TaxParameter } from './tax-parameter-config';
import type { ExpenseEvent, PitMethod, RevenueEvent, TaxEngineV2Input } from './tax-engine-v2';

type FilingPeriod = 'MONTH' | 'QUARTER' | 'YEAR';
type Range = { start_date: string; end_date: string };
export type PriorDeclarationInput = { tax_year: number; filing_period: FilingPeriod;
  revenue_by_sector: Record<string, number>; eligible_expense_vnd: number;
  vat_declared_vnd: number; pit_declared_vnd: number; declaration_reference?: string; declaration_image_url?: string;
  period_number: number };

export function filingRange(year: number, period: FilingPeriod, number: number) {
  const months = { MONTH: 1, QUARTER: 3, YEAR: 12 }[period];
  if (!months || !Number.isInteger(number) || number < 1 || number > 12 / months) invalid('period_number', 'Invalid number for filing period');
  const month = (number - 1) * months;
  const padded = String(number).padStart(2, '0');
  return { start_date: new Date(Date.UTC(year, month, 1)).toISOString().slice(0, 10),
    end_date: new Date(Date.UTC(year, month + months, 0)).toISOString().slice(0, 10),
    period_label: period === 'YEAR' ? String(year) : period === 'QUARTER' ? `${year}-Q${number}` : `${year}-${padded}` };
}

/** The quarter that crosses 50 billion remains quarterly. Later periods in that year are monthly. */
export function filingPeriodsThrough(year: number, end: string, upperQuarterlyVnd: bigint, revenueThrough: (day: string) => bigint, startsMonthly = false) {
  const periods: Array<ReturnType<typeof filingRange> & { cadence: 'MONTH' | 'QUARTER' }> = [];
  let monthly = startsMonthly;
  for (let month = 1; month <= 12;) {
    const cadence = monthly ? 'MONTH' : 'QUARTER';
    const range = filingRange(year, cadence, monthly ? month : Math.ceil(month / 3));
    if (range.start_date > end) break;
    periods.push({ ...range, cadence });
    if (range.end_date <= end && revenueThrough(range.end_date) > upperQuarterlyVnd) monthly = true;
    month += cadence === 'MONTH' ? 1 : 3;
  }
  return periods;
}

function unavailable(message: string, details: object[] = []): never {
  throw new ConflictException({ code: 'TAX_INPUT_UNAVAILABLE', message, details });
}

export async function importPriorDeclaration(client: SqlClient, user: Principal, input: PriorDeclarationInput, key: string) {
  if (user.role !== 'OWNER' && user.role !== 'ACCOUNTANT') throw new ForbiddenException();
  if (!user.sub) invalid('actor', 'A named account is required to import a declaration');
  const household = user.household_id;
  const range = filingRange(input.tax_year, input.filing_period, input.period_number);
  const reference = input.declaration_reference?.trim() || null;
  const image = input.declaration_image_url?.trim() || null;
  if (!reference && !image) invalid('declaration_reference', 'Provide a declaration reference or document image');
  const revenue = Object.entries(input.revenue_by_sector);
  if (!revenue.length || revenue.some(([sector]) => !INDUSTRY_GROUPS.some(group => group === sector))) {
    invalid('revenue_by_sector', 'Supply explicitly reported revenue by recognized sector, including zero when applicable');
  }
  for (const [sector, amount] of revenue) money(amount, `revenue_by_sector.${sector}`);
  money(revenue.reduce((sum, [, amount]) => sum + amount, 0), 'revenue_by_sector');
  await lockHousehold(client, household);
  return idempotent(client, household, 'tax:prior-declaration', key, input, async () => {
    const { rows } = await client.query(`SELECT 1 FROM tax_prior_declaration d
      WHERE d.household_id=$1 AND d.start_date <= $3 AND d.end_date >= $2
      UNION ALL SELECT 1 FROM tax_period p WHERE p.household_id=$1 AND p.start_date <= $3 AND p.end_date >= $2
        AND (p.status='CONFIRMED' OR EXISTS (SELECT 1 FROM tax_demo_confirmation c WHERE c.household_id=p.household_id AND c.period_id=p.id))
      UNION ALL SELECT 1 FROM ledger_entry e WHERE e.household_id=$1 AND e.entry_date BETWEEN $2 AND $3
        AND e.type IN ('REVENUE','EXPENSE') LIMIT 1`, [household, range.start_date, range.end_date]);
    if (rows.length) throw new ConflictException({ code: 'TAX_PERIOD_OVERLAP', message: 'This declaration overlaps recorded Ledger activity or another declaration' });
    const { rows: [saved] } = await client.query(`INSERT INTO tax_prior_declaration
      (id,household_id,start_date,end_date,filing_period,period_label,revenue_by_sector,eligible_expense_vnd,
       vat_declared_vnd,pit_declared_vnd,declaration_reference,declaration_image_url,declared_by,actor_role)
      VALUES ($1,$2,$3,$4,$5,$6,$7::jsonb,$8,$9,$10,$11,$12,$13,$14)
      RETURNING id,period_label,start_date::text,end_date::text,created_at::text`,
    [randomUUID(), household, range.start_date, range.end_date, input.filing_period, range.period_label,
      JSON.stringify(input.revenue_by_sector), input.eligible_expense_vnd, input.vat_declared_vnd, input.pit_declared_vnd,
      reference, image, user.sub, user.role]);
    await client.query('UPDATE ledger_household_lock SET ledger_revision=ledger_revision+1 WHERE household_id=$1', [household]);
    return { ...saved, official: false };
  });
}

type Declaration = Range & { period_label: string; vat: string | null; pit: string | null;
  revenue?: Record<string, number>; expense?: string; method: string | null };
const nextDay = (day: string) => new Date(Date.parse(day) + 86_400_000).toISOString().slice(0, 10);

function covers(range: Range, declarations: Declaration[]) {
  let next = range.start_date;
  for (const declaration of declarations) {
    if (declaration.end_date < next) continue;
    if (declaration.start_date > next) return false;
    next = nextDay(declaration.end_date);
    if (next > range.end_date) return true;
  }
  return false;
}

export async function readDeclarationInputs(client: SqlClient, household: string, period: Range, method: PitMethod, parameter: V2TaxParameter) {
  const year = Number(period.end_date.slice(0, 4));
  const since = `${year}-01-01`;
  const periodVat = parameter.calculation_policy.vat_transition === 'CURRENT_PERIOD_FROM_CROSSING';
  const wholeYear = periodVat && period.start_date === since && period.end_date === `${year}-12-31`;
  const { rows: declared } = await client.query<Declaration>(`SELECT d.start_date::text,d.end_date::text,d.period_label,
    d.vat_declared_vnd::text AS vat,d.pit_declared_vnd::text AS pit,
    d.revenue_by_sector AS revenue,d.eligible_expense_vnd::text AS expense,NULL::text AS method
    FROM tax_prior_declaration d WHERE d.household_id=$1 AND d.end_date >= $2 AND d.start_date <= $3
    UNION ALL
    SELECT p.start_date::text,p.end_date::text,p.label,
      CASE WHEN c.id IS NULL THEN p.vat_vnd::text ELSE COALESCE(c.response->'calculation'->>'vat_due_vnd',c.response->'calculation'->>'vat_vnd') END,
      CASE WHEN c.id IS NULL THEN p.pit_vnd::text ELSE COALESCE(c.response->'calculation'->>'pit_due_vnd',c.response->'calculation'->>'pit_vnd') END,
      NULL::jsonb,NULL::text,c.response->'calculation'->>'pit_method'
    FROM tax_period p LEFT JOIN tax_demo_confirmation c ON c.household_id=p.household_id AND c.period_id=p.id
    WHERE p.household_id=$1 AND p.end_date >= $2 AND p.start_date <= $3
      AND (p.status='CONFIRMED' OR c.id IS NOT NULL)
    ORDER BY 1,2`, [household, since, period.end_date]);
  let priorEnd = '';
  let vat = 0;
  let pit = 0;
  let historicalExpense = 0;
  const opening = new Map<string, number>();
  for (const row of declared) {
    if (row.start_date < since || row.start_date <= priorEnd || (wholeYear ? row.end_date > period.end_date : row.end_date >= period.start_date)) {
      unavailable('Declared periods overlap or cross the calculation boundary', [{ period_label: row.period_label }]);
    }
    if (row.vat === null || row.pit === null) unavailable('Declared amounts are missing', [{ period_label: row.period_label }]);
    priorEnd = row.end_date;
    vat = money(vat + Number(row.vat), 'previously_declared_vat_vnd', true);
    pit = money(pit + Number(row.pit), 'previously_declared_pit_vnd', true);
    historicalExpense = money(historicalExpense + Number(row.expense ?? 0), 'eligible_expense_vnd');
    for (const [sector, amount] of Object.entries(row.revenue ?? {})) {
      opening.set(sector, money((opening.get(sector) ?? 0) + amount, 'ledger.revenue'));
    }
  }
  const { rows: ledger } = await client.query<{ category: string | null; day: string; amount: string }>(
    `SELECT category,entry_date::text AS day,SUM(amount_vnd)::text AS amount
     FROM ledger_entry WHERE household_id=$1 AND type='REVENUE' AND entry_date BETWEEN $2 AND $3
     GROUP BY category,entry_date ORDER BY entry_date,category`, [household, since, period.end_date]);
  const revenueThrough = (end: string) => ledger.filter(row => row.day <= end)
    .reduce((sum, row) => sum + BigInt(row.amount), 0n) +
    declared.filter(row => row.end_date <= end).reduce((sum, row) =>
      Object.values(row.revenue ?? {}).reduce((total, amount) => total + BigInt(amount), sum), 0n);
  const threshold = BigInt(parameter.annual_exemption_threshold_vnd);
  const settlement = wholeYear && revenueThrough(period.end_date) > threshold;
  const upperQuarterly = parameter.brackets.find(bracket => bracket.code === 'B2')?.revenue_max_vnd as number;
  const legacyMonthly = period.start_date.slice(0, 7) === period.end_date.slice(0, 7);
  // Read the last known method per year. Only a filing ending on December
  // 31 can establish the prior annual bracket for the next year.
  const { rows: history } = periodVat ? await client.query<{
    tax_year: number; end_date: string; bracket: string; method: string;
  }>(`
    SELECT DISTINCT ON (EXTRACT(YEAR FROM p.end_date)) EXTRACT(YEAR FROM p.end_date)::int AS tax_year,
      p.end_date::text, c.response->'calculation'->>'bracket_code' AS bracket,
      c.response->'calculation'->>'pit_method' AS method
      FROM tax_demo_confirmation c JOIN tax_period p ON p.id=c.period_id AND p.household_id=c.household_id
      WHERE p.household_id=$1 AND p.end_date >= make_date($2-2,1,1) AND p.end_date < make_date($2,1,1)
        AND c.response->'calculation'->>'pit_method' IN ('RATIO','INCOME')
      ORDER BY EXTRACT(YEAR FROM p.end_date), p.end_date DESC`, [household, year]) : { rows: [] };
  const priorYear = history.find(item => item.tax_year === year - 1);
  const priorYearBracket = priorYear?.bracket === 'B2' && priorYear.end_date === `${year - 1}-12-31` ? 'B2' : undefined;
  const priorChoice = priorYear?.bracket === 'B1' && priorYear.method === 'INCOME';
  const secondYearOfIncomeChoice = priorChoice && !history.some(item => item.tax_year === year - 2 && item.method === 'INCOME');
  const startsMonthly = priorYear?.bracket === 'B3' && priorYear.end_date === `${year - 1}-12-31`;
  const schedule = periodVat
    ? filingPeriodsThrough(year, period.end_date, BigInt(upperQuarterly), revenueThrough, startsMonthly)
    : Array.from({ length: legacyMonthly ? 12 : 4 }, (_, index) => filingRange(year, legacyMonthly ? 'MONTH' : 'QUARTER', index + 1));
  const priorSchedule = schedule.filter(range => settlement || range.start_date < period.start_date);
  const crossedBefore = periodVat && priorSchedule.some(range => range.end_date < period.start_date && revenueThrough(range.end_date) > threshold);
  const currentRange = schedule.find(range => range.start_date === period.start_date && range.end_date === period.end_date);
  if (periodVat && !currentRange && !wholeYear) {
    const expected = schedule.find(range => range.start_date <= period.end_date && range.end_date >= period.end_date);
    throw new ConflictException({ code: 'PARAMETER_MISMATCH',
      message: 'Use the complete filing period required by the sandbox policy',
      details: expected ? [{ period_label: expected.period_label, start_date: expected.start_date, end_date: expected.end_date }] : [] });
  }
  if (settlement && method !== 'INCOME') invalid('pit_method', 'Annual settlement uses the income method');
  const priorMethods = new Set(declared.map(row => row.method).filter(method => method === 'RATIO' || method === 'INCOME'));
  const ratioCeiling = parameter.brackets.find(bracket => bracket.code === 'B1')?.revenue_max_vnd as number;
  if (settlement && priorMethods.has('RATIO') && revenueThrough(period.end_date) <= BigInt(ratioCeiling)) {
    invalid('pit_method', 'A household staying in the ratio bracket does not file annual PIT settlement');
  }
  if (periodVat && !wholeYear && (priorMethods.size > 1 || (priorMethods.size && !priorMethods.has(method)))) {
    throw new ConflictException({ code: 'PARAMETER_MISMATCH', message: 'Keep the previously confirmed PIT method for the rest of this year' });
  }
  const missing = [];
  let pastThreshold = false;
  for (const range of priorSchedule) {
    const end = settlement || range.end_date < period.start_date ? range.end_date
      : new Date(Date.parse(period.start_date) - 86_400_000).toISOString().slice(0, 10);
    const above = revenueThrough(end) > threshold;
    if ((above || (periodVat && pastThreshold)) &&
        !covers({ start_date: range.start_date, end_date: end }, declared)) missing.push({ period_label: range.period_label });
    pastThreshold ||= above;
  }
  if (missing.length) unavailable(`Missing declared tax for ${missing.map(item => item.period_label).join(', ')}`, missing);
  const current: RevenueEvent[] = [];
  for (const [index, row] of ledger.entries()) {
    const value = money(Number(row.amount), 'ledger.revenue', true);
    if (row.day >= period.start_date) {
      current.push({ id: String(index), activity_code: row.category ?? undefined,
        amount_vnd: Math.abs(value), kind: value < 0 ? 'REFUND' : 'SALE' });
    } else {
      if (!row.category && value) unavailable('Opening Ledger revenue must have a recorded sector');
      if (row.category) opening.set(row.category, money((opening.get(row.category) ?? 0) + value, 'ledger.revenue', true));
    }
  }
  if ([...opening.values()].some(value => value < 0)) unavailable('Opening Ledger revenue must be nonnegative by sector');
  const expenses = method === 'INCOME' ? await readExpenseInputs(client, household, since, period.end_date, parameter) : null;
  const input: TaxEngineV2Input = { as_of: period.end_date, pit_method: method, ytd_revenue_by_activity: Object.fromEntries(opening),
    ytd_eligible_expense_by_activity: {}, period_revenue_events: current,
    period_expenses: expenses?.events ?? [],
    ...(crossedBefore ? { vat_threshold_crossed_before_period: true } : {}),
    ...(settlement ? { annual_pit_settlement: true } : {}),
    ...(periodVat && !wholeYear && priorMethods.has('RATIO') ? { retain_ratio_for_year: true } : {}),
    ...(!wholeYear && priorYearBracket ? { prior_year_bracket: priorYearBracket } : {}),
    ...(!wholeYear && secondYearOfIncomeChoice ? { retain_income_for_year: true } : {}),
    previously_declared_vat_vnd: vat, previously_declared_pit_vnd: pit,
    unallocated_eligible_expense_ytd_vnd: method === 'INCOME' ? money(historicalExpense + (expenses?.unallocated ?? 0)) : 0 };
  return { input, expense_review: expenses?.review };
}

async function readExpenseInputs(client: SqlClient, household: string, from: string, to: string, parameter: V2TaxParameter) {
  const { rows } = await client.query<{ id: string; amount: string; tax_details: ExpenseTaxDetails | null; image_url: string | null; payment: string | null }>(`
    WITH expenses AS (
      SELECT ref_id,SUM(amount_vnd)::text AS amount FROM ledger_entry WHERE household_id=$1
        AND entry_date BETWEEN $2 AND $3 AND type='EXPENSE' GROUP BY ref_id HAVING SUM(amount_vnd)>0
    )
    SELECT x.ref_id AS id,x.amount,e.tax_details,e.image_url,
      (SELECT p.type FROM ledger_entry p WHERE p.household_id=$1 AND p.ref_id=x.ref_id AND p.ref_type='EXPENSE_PAYMENT') AS payment
    FROM expenses x LEFT JOIN expense e ON e.household_id=$1 AND e.id::text=x.ref_id ORDER BY x.ref_id`, [household, from, to]);
  const events: ExpenseEvent[] = [];
  const exclusions: { id: string; reason: string; needs_information: boolean; amount_vnd: number }[] = [];
  let unallocated = 0;
  let total = 0;
  for (const row of rows) {
    const amount = money(Number(row.amount));
    const d = row.tax_details;
    const evidence = Boolean(d?.document_number?.trim() || d?.document_image_url?.trim() || row.image_url?.trim());
    const reason = d?.business_related === false ? 'NOT_BUSINESS_RELATED'
      : d?.expense_kind && d.expense_kind !== 'ORDINARY' ? d.expense_kind
      : d?.document_type === 'NONE' ? 'MISSING_DOCUMENTATION'
      : row.payment === 'CASH' && amount >= parameter.calculation_policy.deductible_expense.non_cash_threshold_vnd
        ? 'CASH_AT_OR_ABOVE_NON_CASH_THRESHOLD'
        : !d?.business_related || !d.document_type || !d.expense_kind || !evidence || !row.payment ? 'NEEDS_INFORMATION' : null;
    if (reason) {
      total = money(total + amount);
      exclusions.push({ id: row.id, reason, needs_information: reason === 'NEEDS_INFORMATION', amount_vnd: amount });
    } else if (d?.sector_code) {
      events.push({ id: row.id, activity_code: d.sector_code, amount_vnd: amount, business_related: true,
        documented: true, payment_method: row.payment === 'CASH' ? 'CASH' : 'NON_CASH', status: 'POSTED' });
    } else unallocated = money(unallocated + amount);
  }
  return { events, unallocated, review: { excluded_expenses: exclusions, excluded_expense_total_vnd: total,
    needs_information_count: exclusions.filter(row => row.needs_information).length,
    warnings: rows.length ? [] : ['NO_RECORDED_EXPENSES'] } };
}
