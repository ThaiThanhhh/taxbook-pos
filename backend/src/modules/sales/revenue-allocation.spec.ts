import { expect, it } from '@jest/globals';
import { allocateSalesRevenue, type RevenueAllocationLine } from './revenue-allocation';

const line = (
  line_no: number, gross_vnd: number, sector_code = 'SERVICE',
): RevenueAllocationLine => ({ line_no, gross_vnd, sector_code });

it('uses line number to break equal remainders and sorts both outputs', () => {
  const input = [line(3, 10), line(2, 10, 'GOODS_DISTRIBUTION'), line(1, 10)];
  const result = allocateSalesRevenue(input, 1);
  expect(allocateSalesRevenue([...input].reverse(), 1)).toEqual(result);
  expect(result.lines.map((row) => row.allocated_discount_vnd)).toEqual([1, 0, 0]);
  expect(result.revenue_by_sector).toEqual([
    { sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 10 },
    { sector_code: 'SERVICE', amount_vnd: 19 },
  ]);
  expect(result.order_total_vnd).toBe(29);
});

it('awards the remainder to the largest fractional share before line number', () => {
  expect(allocateSalesRevenue([line(1, 1), line(2, 3)], 1)
    .lines.map((row) => row.allocated_discount_vnd)).toEqual([0, 1]);
});

it('handles zero-value lines, zero orders and full discounts', () => {
  const zero = allocateSalesRevenue([line(1, 0)], 0);
  expect(zero.lines[0]).toMatchObject({ allocated_discount_vnd: 0, net_revenue_vnd: 0 });
  const full = allocateSalesRevenue([line(1, 0), line(2, 20), line(3, 10)], 30);
  expect(full.lines.map((row) => row.allocated_discount_vnd)).toEqual([0, 20, 10]);
  expect(full.revenue_by_sector).toEqual([{ sector_code: 'SERVICE', amount_vnd: 0 }]);
});

it('keeps exact intermediate arithmetic at the safe integer limit', () => {
  const max = Number.MAX_SAFE_INTEGER;
  const result = allocateSalesRevenue([line(1, max - 2), line(2, 2)], max - 1);
  expect(result.lines.map((row) => row.allocated_discount_vnd)).toEqual([max - 3, 2]);
  expect(result.lines.map((row) => row.net_revenue_vnd)).toEqual([1, 0]);
  expect(result.order_total_vnd).toBe(1);
});

it.each([
  [[line(1, -1)], 0],
  [[line(1, 1)], -1],
  [[line(1, 1)], 2],
  [[line(1, 2)], 0.5],
  [[line(1, Number.MAX_SAFE_INTEGER + 1)], 0],
  [[line(1, Number.MAX_SAFE_INTEGER), line(2, 1)], 0],
  [[line(1, 1)], Number.MAX_SAFE_INTEGER + 1],
  [[line(1, 1), line(1, 2)], 0],
  [[line(0, 1)], 0],
] as const)('rejects invalid amounts or line numbers (%j, %j)', (items, discount) => {
  expect(() => allocateSalesRevenue(items, discount)).toThrow(RangeError);
});
