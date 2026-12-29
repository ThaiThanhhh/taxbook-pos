import { loadBaDraftSource } from './tax-ba-source';
import { reminderDate } from './reminder-schedule';

type FilingCalendar = {
  period: 'YEAR' | 'QUARTER' | 'MONTH';
  deadline_rule: { month_offset_from_period_end: number; day: number | 'LAST_DAY_OF_MONTH' };
  form?: string;
};
type FilingCalendarConfig = {
  ANNUAL_REVENUE_NOTICE: FilingCalendar;
  QUARTERLY: FilingCalendar;
  MONTHLY: FilingCalendar;
  ANNUAL_SETTLEMENT: FilingCalendar;
  holiday_shift: 'NEXT_WORKING_DAY';
  reminder_days_before: number[];
};
type FilingKey = 'ANNUAL_REVENUE_NOTICE' | 'QUARTERLY' | 'MONTHLY' | 'ANNUAL_SETTLEMENT';
type BaTaxConfig = {
  schema_version: number;
  status: string;
  version: string;
  threshold_vnd: number;
  brackets: Array<{ id: string; revenue_from_exclusive: number | null; revenue_to_inclusive: number | null;
    filing: FilingKey; filing_form: string; annual_settlement: boolean | 'ONLY_IF_PROFIT_METHOD'; settlement_form?: string; pit: string[] }>;
  filing_calendar: FilingCalendarConfig;
  pit_method_rules: { default_in_B1: string };
  mid_year_crossing: { warning_ratios: number[] };
};

export interface DraftFilingReminderPlan {
  policy_version: string;
  bracket_code: string;
  pit_method: string;
  official: false;
  delivered: false;
  filing: { kind: 'FILING' | 'ANNUAL_SETTLEMENT'; filing_period: 'MONTH' | 'QUARTER' | 'YEAR'; period_label: string;
    due_on: string; days_before: number[]; reminder_dates: string[]; form: string }[];
}

function isoDate(value: string): Date {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) throw new RangeError('periodEnd must be an ISO calendar date');
  const result = new Date(`${value}T00:00:00.000Z`);
  if (!Number.isFinite(result.getTime()) || result.toISOString().slice(0, 10) !== value) throw new RangeError('periodEnd is not a valid calendar date');
  return result;
}

function lastDayOfMonth(year: number, monthIndex: number): number {
  return new Date(Date.UTC(year, monthIndex + 1, 0)).getUTCDate();
}

function deadline(periodEnd: string, rule: FilingCalendar['deadline_rule'], holidays: readonly string[], shift: FilingCalendarConfig['holiday_shift']): string {
  const end = isoDate(periodEnd);
  const firstTargetMonth = new Date(Date.UTC(end.getUTCFullYear(), end.getUTCMonth() + rule.month_offset_from_period_end, 1));
  const year = firstTargetMonth.getUTCFullYear();
  const month = firstTargetMonth.getUTCMonth();
  const day = rule.day === 'LAST_DAY_OF_MONTH' ? lastDayOfMonth(year, month) : rule.day;
  const raw = new Date(Date.UTC(year, month, day)).toISOString().slice(0, 10);
  return shift === 'NEXT_WORKING_DAY'
    ? reminderDate(raw, 0, holidays, 'NEXT_CONFIGURED_BUSINESS_DAY') : raw;
}

/** Read only the demo alert policy from the same pinned BA draft file used for deadlines. */
export function baV2ThresholdPolicy(parameterVersion?: string) {
  const { config } = loadBaDraftSource<BaTaxConfig>(parameterVersion);
  const boundaries = config.brackets
    .map(bracket => bracket.revenue_to_inclusive)
    .filter((value): value is number => value !== null);
  return {
    policy_version: config.version,
    threshold_vnd: config.threshold_vnd,
    threshold_ratios_percent: config.mid_year_crossing.warning_ratios.map(value => value * 100),
    bracket_boundaries_vnd: boundaries.map(value => value + 1),
  };
}

/** Builds sandbox filing/reminder dates from the BA v2 draft policy and explicit holiday fixture. */
export function buildDraftFilingReminderPlan(input: {
  annualRevenueVnd: number;
  periodEnd: string;
  pitMethod?: 'RATIO' | 'INCOME';
  holidays?: readonly string[];
  parameterVersion?: string;
  filingCadence?: 'QUARTER' | 'MONTH';
  retainedRatio?: boolean;
}): DraftFilingReminderPlan {
  if (!Number.isSafeInteger(input.annualRevenueVnd) || input.annualRevenueVnd < 0) throw new RangeError('annualRevenueVnd must be a non-negative safe integer VND');
  const end = isoDate(input.periodEnd);
  const { config } = loadBaDraftSource<BaTaxConfig>(input.parameterVersion);
  const bracket = config.brackets.find(item =>
    (item.revenue_from_exclusive === null || input.annualRevenueVnd > item.revenue_from_exclusive) &&
    (item.revenue_to_inclusive === null || input.annualRevenueVnd <= item.revenue_to_inclusive));
  if (!bracket) throw new RangeError('No BA v2 revenue bracket matched');
  const pitMethod = bracket.id === 'B0' ? 'NONE'
    : (bracket.id === 'B1' && input.pitMethod === 'RATIO') || input.retainedRatio ? 'RATIO_OVER_THRESHOLD'
      : bracket.id === 'B1' && input.pitMethod === undefined ? config.pit_method_rules.default_in_B1
        : bracket.pit.find(method => method.startsWith('PROFIT_')) ?? bracket.pit[0];
  const calendar = config.filing_calendar;
  const filingKey = bracket.id === 'B0' ? bracket.filing
    : input.filingCadence === 'QUARTER' ? 'QUARTERLY'
      : input.filingCadence === 'MONTH' ? 'MONTHLY' : bracket.filing;
  const filingRule = calendar[filingKey];
  if (!filingRule) throw new Error(`BA filing calendar is missing ${bracket.filing}`);
  const dueOn = deadline(input.periodEnd, filingRule.deadline_rule, input.holidays ?? [], calendar.holiday_shift);
  const year = end.getUTCFullYear();
  let periodLabel: string;
  if (filingRule.period === 'YEAR') {
    if (end.getUTCMonth() !== 11 || end.getUTCDate() !== 31) throw new RangeError('Annual notice requires a December 31 period end');
    periodLabel = String(year);
  } else if (filingRule.period === 'QUARTER') {
    const month = end.getUTCMonth() + 1;
    if (![3, 6, 9, 12].includes(month) || end.getUTCDate() !== lastDayOfMonth(year, month - 1)) throw new RangeError('Quarterly filing requires a calendar quarter end');
    periodLabel = `${year}-Q${Math.ceil(month / 3)}`;
  } else {
    if (end.getUTCDate() !== lastDayOfMonth(year, end.getUTCMonth())) throw new RangeError('Monthly filing requires a calendar month end');
    periodLabel = `${year}-${String(end.getUTCMonth() + 1).padStart(2, '0')}`;
  }
  const offsets = [...calendar.reminder_days_before].sort((left, right) => right - left);
  const buildItem = (kind: 'FILING' | 'ANNUAL_SETTLEMENT', filingPeriod: 'MONTH' | 'QUARTER' | 'YEAR', label: string,
    date: string, form: string) => ({ kind, filing_period: filingPeriod, period_label: label, due_on: date, days_before: offsets,
    reminder_dates: offsets.map(offset => reminderDate(date, offset)), form });
  const filing = [buildItem('FILING', filingRule.period, periodLabel, dueOn, bracket.filing_form)];
  const profitMethod = pitMethod.startsWith('PROFIT_');
  if (bracket.annual_settlement === true || (bracket.annual_settlement === 'ONLY_IF_PROFIT_METHOD' && profitMethod)) {
    const settlement = calendar.ANNUAL_SETTLEMENT;
    if (!settlement) throw new Error('BA filing calendar is missing ANNUAL_SETTLEMENT');
    filing.push(buildItem('ANNUAL_SETTLEMENT', 'YEAR', `${year}-SETTLEMENT`, deadline(`${year}-12-31`, settlement.deadline_rule, input.holidays ?? [], calendar.holiday_shift),
      settlement.form ?? bracket.settlement_form ?? '02/CNKD-TNCN-QTT'));
  }
  return { policy_version: config.version, bracket_code: bracket.id, pit_method: pitMethod,
    official: false, delivered: false, filing };
}
