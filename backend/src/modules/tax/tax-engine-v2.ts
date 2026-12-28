import { date } from '../ledger/helpers';
import { INDUSTRY_GROUPS, V2TaxParameter } from './tax-parameter-config';
import { add, allocateProRataVnd, amount, BigMap, multiplyRate, newMap, output } from './tax-engine-v2.money';

export type RevenueEventKind = 'SALE' | 'DISCOUNT' | 'REFUND' | 'CANCELLATION';
export type PitMethod = 'RATIO' | 'INCOME';

export interface RevenueEvent {
  id: string;
  activity_code?: string;
  kind: RevenueEventKind;
  amount_vnd: number;
  reverses_id?: string;
}
export interface ExpenseEvent {
  id: string;
  activity_code?: string;
  amount_vnd: number;
  business_related: boolean;
  documented: boolean;
  payment_method: 'CASH' | 'NON_CASH';
  status: 'POSTED' | 'CANCELLED';
}
export interface TaxEngineV2Input {
  as_of: string;
  pit_method: PitMethod;
  ytd_revenue_by_activity: Readonly<Record<string, number>>;
  ytd_eligible_expense_by_activity: Readonly<Record<string, number>>;
  unallocated_eligible_expense_ytd_vnd?: number;
  opening_loss_carryforward_by_activity?: Readonly<Record<string, number>>;
  period_revenue_events: readonly RevenueEvent[];
  period_expenses: readonly ExpenseEvent[];
  vat_threshold_crossed_before_period?: boolean;
  retain_ratio_for_year?: boolean;
  retain_income_for_year?: boolean;
  annual_pit_settlement?: boolean;
  prior_year_bracket?: 'B2';
  previously_declared_vat_vnd: number;
  previously_declared_pit_vnd: number;
}
export interface ActivityTaxLine {
  industry_group: string;
  revenue_ytd_vnd: number;
  period_revenue_vnd: number;
  eligible_expense_ytd_vnd: number;
  allocated_threshold_vnd: number;
  vat_period_vnd?: number | null;
  vat_ytd_vnd: number | null;
  pit_base_ytd_vnd: number | null;
  pit_ytd_vnd: number | null;
  loss_ytd_vnd: number;
  loss_carryforward_vnd: number;
}
export interface TaxEngineV2Result {
  parameter_version: string;
  status: 'DRAFT_UNVERIFIED';
  official: false;
  bracket_code: string;
  pit_method: PitMethod | 'NONE';
  revenue_ytd_vnd: number;
  eligible_expense_ytd_vnd: number;
  unallocated_eligible_expense_ytd_vnd?: number;
  annual_pit_settlement?: true;
  vat_threshold_crossed_before_period?: true;
  vat_period_vnd?: number | null;
  vat_ytd_vnd: number | null;
  pit_ytd_vnd: number;
  previously_declared_vat_vnd: number;
  previously_declared_pit_vnd: number;
  vat_due_vnd: number | null;
  pit_due_vnd: number;
  activity_lines: ActivityTaxLine[];
  vat_unspecified_groups: string[];
  excluded_expense_ids: Array<{ id: string; reason: string }>;
  assumptions: string[];
}

function groupFor(parameter: V2TaxParameter, code: string): string {
  if (Object.hasOwn(parameter.industry_groups, code)) return code;
  const group = parameter.activity_codes[code]?.industry_group;
  if (!group) throw new Error(`Unknown tax activity code: ${code}`);
  return group;
}

function allocateUnallocated(parameter: V2TaxParameter, policy: string, total: bigint, weights: BigMap, field: string): BigMap {
  const result = newMap();
  if (total === 0n) return result;
  if (policy === 'REJECT') throw new Error(`${field} has no activity code`);
  if (policy === 'MAP_TO_OTHER') { add(result, 'OTHER', total); return result; }
  if (policy === 'HIGHEST_CONFIGURED_RATE') {
    const active = INDUSTRY_GROUPS.filter(group => weights[group] > 0n);
    if (active.length === 0) throw new Error(`${field} cannot select a highest-rate sector without classified activity`);
    active.sort((left, right) => {
      const leftRate = Math.max(parameter.industry_groups[left].vat_rate ?? 0, parameter.industry_groups[left].pit_ratio);
      const rightRate = Math.max(parameter.industry_groups[right].vat_rate ?? 0, parameter.industry_groups[right].pit_ratio);
      return rightRate - leftRate || left.localeCompare(right);
    });
    result[active[0]] = total;
    return result;
  }
  const eligible = Object.fromEntries(Object.entries(weights).map(([key, value]) => [key, value > 0n ? output(value, `${key} weight`) : 0]));
  const allocations = allocateProRataVnd(output(total, `${field} total`, true), eligible);
  for (const [key, value] of Object.entries(allocations)) add(result, key, BigInt(value));
  return result;
}

function bracketFor(parameter: V2TaxParameter, revenue: bigint): Record<string, unknown> {
  const sorted = [...parameter.brackets].sort((a, b) => Number(a.revenue_min_vnd) - Number(b.revenue_min_vnd));
  const found = sorted.find(bracket => {
    const minimum = BigInt(bracket.revenue_min_vnd as number);
    const maximum = bracket.revenue_max_vnd === null ? null : BigInt(bracket.revenue_max_vnd as number);
    const aboveMin = bracket.revenue_min_inclusive === true ? revenue >= minimum : revenue > minimum;
    const belowMax = maximum === null || (bracket.revenue_max_inclusive === true ? revenue <= maximum : revenue < maximum);
    return aboveMin && belowMax;
  });
  if (!found) throw new Error('Annual revenue is outside configured tax brackets');
  return found;
}

function thresholdShares(parameter: V2TaxParameter, revenue: BigMap, threshold: bigint): BigMap {
  const positive = Object.fromEntries(INDUSTRY_GROUPS.map(group => [group, revenue[group] > 0n ? output(revenue[group], `${group} revenue`) : 0]));
  const active = INDUSTRY_GROUPS.filter(group => positive[group] > 0);
  if (parameter.calculation_policy.threshold_allocation === 'REJECT_MULTI_ACTIVITY' && active.length > 1) {
    throw new Error('Threshold allocation across multiple activities is not configured');
  }
  const allocation = parameter.calculation_policy.threshold_allocation;
  if (allocation === 'LOWEST_ACTIVITY_CODE_FIRST' || allocation === 'HIGHEST_PIT_RATE_FIRST') {
    const ordered = allocation === 'LOWEST_ACTIVITY_CODE_FIRST' ? active.sort() : active.sort((a, b) =>
      parameter.industry_groups[b].pit_ratio - parameter.industry_groups[a].pit_ratio ||
      positive[b] - positive[a]);
    let remaining = threshold;
    const result = newMap();
    for (const group of ordered) {
      const share = revenue[group] < remaining ? revenue[group] : remaining;
      result[group] = share; remaining -= share;
      if (remaining <= 0n) break;
    }
    return result;
  }
  if (parameter.calculation_policy.threshold_allocation === 'REJECT_MULTI_ACTIVITY') {
    const result = newMap();
    if (active[0]) result[active[0]] = threshold;
    return result;
  }
  return Object.fromEntries(Object.entries(allocateProRataVnd(output(threshold, 'threshold share'), positive)).map(([key, value]) => [key, BigInt(value)]));
}

function eligibleExpenses(parameter: V2TaxParameter, events: readonly ExpenseEvent[]) {
  const totalByGroup = newMap();
  let unallocated = 0n;
  const excluded: Array<{ id: string; reason: string }> = [];
  const ids = new Set<string>();
  for (const expense of events) {
    if (!expense.id || ids.has(expense.id)) throw new Error('Duplicate or missing expense id');
    ids.add(expense.id);
    const expenseAmount = amount(expense.amount_vnd, `${expense.id}.amount_vnd`);
    let reason: string | undefined;
    if (expense.status === 'CANCELLED') reason = 'CANCELLED';
    else if (parameter.calculation_policy.deductible_expense.require_business_related && !expense.business_related) reason = 'NOT_BUSINESS_RELATED';
    else if (parameter.calculation_policy.deductible_expense.require_documentation && !expense.documented) reason = 'MISSING_DOCUMENTATION';
    else if (expenseAmount >= BigInt(parameter.calculation_policy.deductible_expense.non_cash_threshold_vnd) && expense.payment_method !== 'NON_CASH') reason = 'CASH_AT_OR_ABOVE_NON_CASH_THRESHOLD';
    if (reason) { excluded.push({ id: expense.id, reason }); continue; }
    if (expense.activity_code) add(totalByGroup, groupFor(parameter, expense.activity_code), expenseAmount);
    else unallocated += expenseAmount;
  }
  return { totalByGroup, unallocated, excluded };
}

function validatePeriod(parameter: V2TaxParameter, asOf: string) {
  date(asOf, 'as_of');
  if (asOf < parameter.effective_from || (parameter.effective_to !== null && asOf > parameter.effective_to)) {
    throw new Error(`Tax parameter ${parameter.version} is not effective on ${asOf}`);
  }
}

/** Draft-only cumulative engine. It never invokes the existing official tax API. */
export function calculateDraftTaxV2(parameter: V2TaxParameter, input: TaxEngineV2Input): TaxEngineV2Result {
  if (parameter.status !== 'DRAFT_UNVERIFIED' || parameter.calculation_policy.status !== 'DRAFT_UNVERIFIED') {
    throw new Error('Tax Engine v2 fixture must remain DRAFT_UNVERIFIED');
  }
  validatePeriod(parameter, input.as_of);
  const declaredVat = amount(input.previously_declared_vat_vnd, 'previously_declared_vat_vnd', true);
  const declaredPit = amount(input.previously_declared_pit_vnd, 'previously_declared_pit_vnd', true);
  const currentPeriodVat = parameter.calculation_policy.vat_transition === 'CURRENT_PERIOD_FROM_CROSSING';
  const revenueByGroup = newMap();
  const activityNetRevenue = new Map<string, bigint>();
  const trackActivity = (code: string, value: bigint) =>
    activityNetRevenue.set(code, (activityNetRevenue.get(code) ?? 0n) + value);
  const periodRevenueByGroup = newMap();
  const grossWeights = newMap();
  const vatBaseByGroupAndRate = new Map<string, { group: string; rate: number | null; amount: bigint }>();
  const addVatBase = (group: string, activityCode: string, value: bigint) => {
    const override = parameter.activity_codes[activityCode]?.vat_rate_override;
    const rate = override === undefined ? parameter.industry_groups[group as keyof typeof parameter.industry_groups].vat_rate : override;
    const key = `${group}:${rate === null ? 'null' : rate}`;
    const previous = vatBaseByGroupAndRate.get(key);
    vatBaseByGroupAndRate.set(key, { group, rate, amount: (previous?.amount ?? 0n) + value });
  };
  const eventIds = new Set<string>();
  const cancelledSales = new Set<string>();
  const saleEvents = new Map<string, bigint>();
  let unallocatedRevenue = 0n;

  for (const [activity, value] of Object.entries(input.ytd_revenue_by_activity)) {
    const previous = amount(value, `${activity}.ytd_revenue_vnd`);
    const group = groupFor(parameter, activity);
    add(revenueByGroup, group, previous);
    trackActivity(activity, previous);
    if (!currentPeriodVat) addVatBase(group, activity, previous);
    if (previous > 0n) add(grossWeights, group, previous);
  }
  for (const event of input.period_revenue_events) {
    if (!event.id || eventIds.has(event.id)) throw new Error('Duplicate or missing revenue event id');
    eventIds.add(event.id);
    const value = amount(event.amount_vnd, `${event.id}.amount_vnd`);
    let signed = value;
    if (event.kind !== 'SALE') signed = -value;
    if (event.kind === 'CANCELLATION') {
      if (!event.reverses_id) throw new Error(`Cancellation ${event.id} must reference its original transaction`);
      if (cancelledSales.has(event.reverses_id)) throw new Error(`Transaction ${event.reverses_id} was cancelled more than once`);
      cancelledSales.add(event.reverses_id);
      const saleAmount = saleEvents.get(event.reverses_id);
      if (saleAmount !== undefined && value > saleAmount) throw new Error(`Cancellation ${event.id} exceeds original sale`);
    }
    if (event.kind === 'SALE') saleEvents.set(event.id, value);
    if (event.activity_code) {
      const group = groupFor(parameter, event.activity_code);
      add(periodRevenueByGroup, group, signed);
      trackActivity(event.activity_code, signed);
      addVatBase(group, event.activity_code, signed);
      if (event.kind === 'SALE') add(grossWeights, group, value);
    } else {
      unallocatedRevenue += signed;
    }
  }
  const unallocatedByGroup = allocateUnallocated(parameter, parameter.calculation_policy.unallocated_revenue, unallocatedRevenue, grossWeights, 'Unallocated revenue');
  for (const [group, value] of Object.entries(unallocatedByGroup)) {
    add(periodRevenueByGroup, group, value);
    addVatBase(group, group, value);
  }
  for (const group of INDUSTRY_GROUPS) add(revenueByGroup, group, periodRevenueByGroup[group]);
  if (parameter.calculation_policy.negative_revenue === 'FLOOR_ZERO') {
    for (const group of INDUSTRY_GROUPS) if (revenueByGroup[group] < 0n) revenueByGroup[group] = 0n;
  }

  const expenseResult = eligibleExpenses(parameter, input.period_expenses);
  const expenseWeights = Object.fromEntries(INDUSTRY_GROUPS.map(group => [group,
    revenueByGroup[group] > 0n ? output(revenueByGroup[group], `${group} revenue`) : 0]));
  const allocatedUnassignedExpense = allocateUnallocated(parameter, parameter.calculation_policy.unallocated_expense,
    expenseResult.unallocated, Object.fromEntries(INDUSTRY_GROUPS.map(group => [group, BigInt(expenseWeights[group])])), 'Unallocated expense');
  for (const [group, value] of Object.entries(allocatedUnassignedExpense)) add(expenseResult.totalByGroup, group, value);
  const eligibleYtdExpense = newMap();
  for (const [activity, value] of Object.entries(input.ytd_eligible_expense_by_activity)) {
    add(eligibleYtdExpense, groupFor(parameter, activity), amount(value, `${activity}.ytd_eligible_expense_vnd`));
  }
  for (const group of INDUSTRY_GROUPS) add(eligibleYtdExpense, group, expenseResult.totalByGroup[group]);

  const totalRevenue = INDUSTRY_GROUPS.reduce((sum, group) => sum + revenueByGroup[group], 0n);
  const unallocatedEligibleExpense = amount(input.unallocated_eligible_expense_ytd_vnd ?? 0, 'unallocated eligible expense');
  const totalExpense = INDUSTRY_GROUPS.reduce((sum, group) => sum + eligibleYtdExpense[group], unallocatedEligibleExpense);
  const bracket = bracketFor(parameter, totalRevenue);
  const bracketCode = String(bracket.code);
  if (parameter.calculation_policy.real_estate_rental_scope) {
    if (activityNetRevenue.get('RENTAL_AGENT')) {
      throw new Error('RENTAL_AGENT requires an activity code distinguishing property rental from agency revenue');
    }
    if (activityNetRevenue.get('PROPERTY_RENTAL')) {
      const mixed = [...activityNetRevenue].some(([code, net]) => code !== 'PROPERTY_RENTAL' && net !== 0n);
      if (mixed || unallocatedRevenue !== 0n || !['B0', 'B1'].includes(bracketCode)) {
        throw new Error('Mixed property rental or property rental above the ratio bracket is outside sandbox scope');
      }
      if (input.pit_method !== 'RATIO') throw new Error('Property rental requires ratio PIT');
    }
  }
  const vatFormula = bracket.vat_formula as Record<string, unknown>;
  const pitFormula = bracket.pit_formula as Record<string, unknown>;
  const vatLines = newMap();
  const vatUnspecified: string[] = [];
  if (!input.annual_pit_settlement &&
      (vatFormula.method === 'REVENUE_TIMES_ACTIVITY_RATE' || (currentPeriodVat && input.vat_threshold_crossed_before_period))) {
    for (const group of INDUSTRY_GROUPS) vatLines[group] = 0n;
    for (const { group, rate, amount: rawBase } of vatBaseByGroupAndRate.values()) {
      const base = parameter.calculation_policy.negative_revenue === 'FLOOR_ZERO' && rawBase < 0n ? 0n : rawBase;
      if (rate === null) {
        if (base !== 0n && parameter.calculation_policy.null_vat === 'REJECT') throw new Error(`VAT rate is unspecified for ${group}`);
        if (base !== 0n && !vatUnspecified.includes(group)) vatUnspecified.push(group);
      } else vatLines[group] += multiplyRate(base, rate, parameter.calculation_policy.rounding);
    }
  }
  const vatKnownTotal = INDUSTRY_GROUPS.reduce((sum, group) => sum + vatLines[group], 0n);
  const vatDue = vatUnspecified.length ? null : output(
    currentPeriodVat ? vatKnownTotal : vatKnownTotal - declaredVat, 'VAT due', true);
  const vatTotal = vatUnspecified.length ? null : output(
    currentPeriodVat ? declaredVat + vatKnownTotal : vatKnownTotal, 'VAT total', true);

  let pitMethod: PitMethod | 'NONE' = 'NONE';
  let thresholdByGroup = newMap();
  const pitLines = newMap();
  const profitBases = newMap();
  const lossByGroup = newMap();
  const carryForward = newMap();
  let householdIncomePit = 0n;
  if (pitFormula.method !== 'NONE') {
    if (input.retain_income_for_year && input.pit_method !== 'INCOME') {
      throw new Error('Keep the elected income PIT method for two consecutive years');
    }
    if (input.prior_year_bracket) {
      if (input.pit_method !== 'INCOME') throw new Error('Prior-year annual bracket requires income PIT');
      pitMethod = 'INCOME';
    } else if (pitFormula.method === 'CHOICE') {
      const alternatives = pitFormula.alternatives as string[];
      if (input.pit_method === 'RATIO' && !alternatives.includes('EXCESS_REVENUE_TIMES_ACTIVITY_RATIO')) throw new Error('Ratio PIT is not configured in this bracket');
      if (input.pit_method === 'INCOME' && !alternatives.includes('PROFIT_TIMES_RATE')) throw new Error('Income PIT is not configured in this bracket');
      pitMethod = input.pit_method;
    } else if (pitFormula.method === 'EXCESS_REVENUE_TIMES_ACTIVITY_RATIO') {
      if (input.pit_method !== 'RATIO') throw new Error('This bracket requires ratio PIT');
      pitMethod = 'RATIO';
    } else if (pitFormula.method === 'PROFIT_TIMES_RATE') {
      if (currentPeriodVat && input.retain_ratio_for_year && input.pit_method === 'RATIO') {
        pitMethod = 'RATIO';
      } else {
        if (input.pit_method !== 'INCOME') throw new Error('This bracket requires income PIT');
        pitMethod = 'INCOME';
      }
    }
    if (pitMethod === 'RATIO') {
      thresholdByGroup = thresholdShares(parameter, revenueByGroup, BigInt(parameter.annual_exemption_threshold_vnd));
      for (const group of INDUSTRY_GROUPS) {
        const base = revenueByGroup[group] - thresholdByGroup[group];
        const rate = parameter.industry_groups[group].pit_ratio;
        pitLines[group] = multiplyRate(base > 0n || parameter.calculation_policy.negative_revenue === 'REPORT_CREDIT' ? base : 0n,
          rate, parameter.calculation_policy.rounding);
        profitBases[group] = base > 0n ? base : 0n;
      }
    } else if (pitMethod === 'INCOME') {
      let consumedLoss = 0n;
      for (const [activity, value] of Object.entries(input.opening_loss_carryforward_by_activity ?? {})) {
        add(carryForward, groupFor(parameter, activity), amount(value, `${activity}.loss_carryforward_vnd`));
      }
      for (const group of INDUSTRY_GROUPS) {
        const beforeCarry = revenueByGroup[group] - eligibleYtdExpense[group];
        lossByGroup[group] = beforeCarry < 0n ? -beforeCarry : 0n;
        if (parameter.calculation_policy.negative_profit === 'CARRY_FORWARD_WITHIN_ACTIVITY') {
          if (beforeCarry > 0n) consumedLoss += beforeCarry < carryForward[group] ? beforeCarry : carryForward[group];
          carryForward[group] = beforeCarry < 0n ? carryForward[group] - beforeCarry :
            (carryForward[group] > beforeCarry ? carryForward[group] - beforeCarry : 0n);
        } else {
          carryForward[group] = 0n;
        }
      }
      const currentRate = pitFormula.method === 'CHOICE' ? pitFormula.profit_rate : pitFormula.rate;
      if (typeof currentRate !== 'number') throw new Error(`PIT profit rate missing for ${bracketCode}`);
      const priorFormula = parameter.brackets.find(item => item.code === input.prior_year_bracket)?.pit_formula as
        Record<string, unknown> | undefined;
      const configuredRate = typeof priorFormula?.rate === 'number' ? Math.max(currentRate, priorFormula.rate) : currentRate;
      const base = totalRevenue - totalExpense - consumedLoss;
      householdIncomePit = multiplyRate(base > 0n ? base : 0n, configuredRate, parameter.calculation_policy.rounding);
    }
  }
  const pitTotal = pitMethod === 'INCOME' ? householdIncomePit : INDUSTRY_GROUPS.reduce((sum, group) => sum + pitLines[group], 0n);
  const pitDue = output(pitTotal - declaredPit, 'PIT due', true);
  const lines = INDUSTRY_GROUPS.map(group => ({
    industry_group: group,
    revenue_ytd_vnd: output(revenueByGroup[group], `${group} revenue`, true),
    period_revenue_vnd: output(periodRevenueByGroup[group], `${group} period revenue`, true),
    eligible_expense_ytd_vnd: output(eligibleYtdExpense[group], `${group} expense`),
    allocated_threshold_vnd: output(thresholdByGroup[group], `${group} threshold`),
    ...(currentPeriodVat ? { vat_period_vnd: vatUnspecified.includes(group) ? null : output(vatLines[group], `${group} period VAT`, true) } : {}),
    // Prior declarations contain only household totals, so a sector YTD total cannot be reconstructed.
    vat_ytd_vnd: vatUnspecified.includes(group) || input.annual_pit_settlement || (currentPeriodVat && declaredVat !== 0n)
      ? null : output(vatLines[group], `${group} VAT`, true),
    pit_base_ytd_vnd: pitMethod === 'INCOME' ? null : output(profitBases[group], `${group} PIT base`),
    pit_ytd_vnd: pitMethod === 'INCOME' ? null : output(pitLines[group], `${group} PIT`, true),
    loss_ytd_vnd: output(lossByGroup[group], `${group} loss`),
    loss_carryforward_vnd: output(carryForward[group], `${group} loss`),
  }));
  const assumptions = (parameter.fixture_context?.assumptions as string[] | undefined) ?? ['Draft calculation policy supplied by caller'];
  return {
    parameter_version: parameter.version, status: 'DRAFT_UNVERIFIED', official: false,
    bracket_code: bracketCode, pit_method: pitMethod,
    revenue_ytd_vnd: output(totalRevenue, 'YTD revenue', true),
    eligible_expense_ytd_vnd: output(totalExpense, 'YTD eligible expense'),
    ...(unallocatedEligibleExpense ? { unallocated_eligible_expense_ytd_vnd: output(unallocatedEligibleExpense, 'household eligible expense') } : {}),
    ...(currentPeriodVat ? { vat_period_vnd: vatDue } : {}),
    ...(input.annual_pit_settlement ? { annual_pit_settlement: true as const } : {}),
    ...(input.vat_threshold_crossed_before_period ? { vat_threshold_crossed_before_period: true as const } : {}),
    vat_ytd_vnd: vatTotal, pit_ytd_vnd: output(pitTotal, 'PIT total', true),
    previously_declared_vat_vnd: output(declaredVat, 'previously declared VAT', true),
    previously_declared_pit_vnd: output(declaredPit, 'previously declared PIT', true),
    vat_due_vnd: vatDue, pit_due_vnd: pitDue, activity_lines: lines,
    vat_unspecified_groups: vatUnspecified, excluded_expense_ids: expenseResult.excluded, assumptions,
  };
}
