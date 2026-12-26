export interface RevenueAllocationLine {
  line_no: number;
  sector_code: string;
  gross_vnd: number;
}

function assertMoney(value: number): void {
  if (!Number.isSafeInteger(value) || value < 0) {
    throw new RangeError('VND amounts must be nonnegative safe integers');
  }
}

/** Allocate order discount over exact gross VND amounts, without consulting tax rates. */
export function allocateSalesRevenue(
  items: readonly RevenueAllocationLine[],
  orderDiscountVnd: number,
) {
  assertMoney(orderDiscountVnd);
  const lineNumbers = new Set<number>();
  let subtotal = 0n;
  for (const item of items) {
    if (!Number.isSafeInteger(item.line_no) || item.line_no < 1 ||
        lineNumbers.has(item.line_no)) {
      throw new RangeError('Line numbers must be unique positive safe integers');
    }
    if (typeof item.sector_code !== 'string' || !item.sector_code.trim()) {
      throw new RangeError('Sector code is required');
    }
    lineNumbers.add(item.line_no);
    assertMoney(item.gross_vnd);
    subtotal += BigInt(item.gross_vnd);
  }
  if (subtotal > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new RangeError('Subtotal exceeds the safe integer limit');
  }
  const discount = BigInt(orderDiscountVnd);
  if (discount > subtotal) throw new RangeError('Discount exceeds subtotal');

  let remaining = discount;
  const allocations = items.map((item) => {
    const weightedDiscount = BigInt(item.gross_vnd) * discount;
    const share = subtotal === 0n ? 0n : weightedDiscount / subtotal;
    remaining -= share;
    return {
      item,
      share,
      remainder: subtotal === 0n ? 0n : weightedDiscount % subtotal,
    };
  });
  allocations.sort((a, b) => a.remainder === b.remainder
    ? a.item.line_no - b.item.line_no
    : a.remainder > b.remainder ? -1 : 1);
  for (const allocation of allocations) {
    if (remaining === 0n) break;
    allocation.share += 1n;
    remaining -= 1n;
  }

  const bySector = new Map<string, number>();
  const lines = allocations
    .sort((a, b) => a.item.line_no - b.item.line_no)
    .map(({ item, share }) => {
      const allocated_discount_vnd = Number(share);
      const net_revenue_vnd = item.gross_vnd - allocated_discount_vnd;
      bySector.set(item.sector_code, (bySector.get(item.sector_code) ?? 0) + net_revenue_vnd);
      return { ...item, allocated_discount_vnd, net_revenue_vnd };
    });

  return {
    subtotal_vnd: Number(subtotal),
    order_discount_vnd: orderDiscountVnd,
    order_total_vnd: Number(subtotal - discount),
    lines,
    revenue_by_sector: [...bySector.keys()].sort().map((sector_code) => ({
      sector_code,
      amount_vnd: bySector.get(sector_code)!,
    })),
  };
}
