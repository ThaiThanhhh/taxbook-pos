import { INDUSTRY_GROUPS } from './tax-parameter-config';

export type BigMap = Record<string, bigint>;
const MAX_SAFE = BigInt(Number.MAX_SAFE_INTEGER);

export function amount(value: unknown, field: string, signed = false): bigint {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || (!signed && value < 0)) {
    throw new Error(`${field} must be a ${signed ? 'safe integer' : 'non-negative safe integer'} VND amount`);
  }
  return BigInt(value);
}
export function output(value: bigint, field: string, signed = false): number {
  if (value > MAX_SAFE || value < (signed ? -MAX_SAFE : 0n)) throw new Error(`${field} exceeds safe integer VND range`);
  return Number(value);
}
export function add(map: BigMap, key: string, value: bigint) { map[key] = (map[key] ?? 0n) + value; }
export function newMap(): BigMap { return Object.fromEntries(INDUSTRY_GROUPS.map(group => [group, 0n])); }

function rational(rate: number): [bigint, bigint] {
  if (!Number.isFinite(rate) || rate < 0 || rate > 1) throw new Error('Invalid configured tax rate');
  const [mantissa, exponentText = '0'] = rate.toString().toLowerCase().split('e');
  const decimals = mantissa.split('.')[1]?.length ?? 0;
  const exponent = Number(exponentText) - decimals;
  let numerator = BigInt(mantissa.replace('.', ''));
  let denominator = 1n;
  if (exponent >= 0) numerator *= 10n ** BigInt(exponent);
  else denominator = 10n ** BigInt(-exponent);
  return [numerator, denominator];
}

/** Multiply integer VND by a decimal config rate without floating-point money math. */
export function multiplyRate(base: bigint, rate: number, rounding: 'FLOOR' | 'HALF_UP'): bigint {
  const [numerator, denominator] = rational(rate);
  const product = base * numerator;
  if (product >= 0n) return (product + (rounding === 'HALF_UP' ? denominator / 2n : 0n)) / denominator;
  return rounding === 'HALF_UP'
    ? -((-product + denominator / 2n) / denominator)
    : -((-product + denominator - 1n) / denominator);
}

/** Integer largest-remainder allocation; signed allocations sum back exactly. */
export function allocateProRataVnd(totalVnd: number, weights: Readonly<Record<string, number>>): Record<string, number> {
  const total = amount(totalVnd, 'allocation total', true);
  const names = Object.keys(weights).sort();
  const positiveWeights = names.map(name => amount(weights[name], `${name} weight`));
  const denominator = positiveWeights.reduce((sum, value) => sum + value, 0n);
  if (total === 0n) return Object.fromEntries(names.map(name => [name, 0]));
  if (denominator === 0n) throw new Error('Cannot allocate without positive weights');
  const magnitude = total < 0n ? -total : total;
  const parts = names.map((name, index) => {
    const product = magnitude * positiveWeights[index];
    return { name, base: product / denominator, remainder: product % denominator };
  });
  let left = magnitude - parts.reduce((sum, part) => sum + part.base, 0n);
  const order = [...parts].sort((a, b) => a.remainder === b.remainder ? a.name.localeCompare(b.name) : a.remainder > b.remainder ? -1 : 1);
  for (let index = 0; left > 0n; index++, left--) order[index].base++;
  const sign = total < 0n ? -1n : 1n;
  return Object.fromEntries(parts.map(part => [part.name, output(part.base * sign, `${part.name} allocation`, true)]));
}
