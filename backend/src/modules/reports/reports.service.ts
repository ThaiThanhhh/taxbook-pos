import { Injectable } from '@nestjs/common';
import { Database } from '../../common/database';
import { invalid } from '../../common/http';
import { date, money } from '../ledger/helpers';

interface SaleItemRow {
  sale_id: string;
  discount_vnd: string;
  product_id: string;
  name: string;
  line_no: number;
  qty: number;
  gross_vnd: string;
}

const safeInteger = (value: string, field: string, signed = false) => {
  const exact = BigInt(value);
  if (
    exact > BigInt(Number.MAX_SAFE_INTEGER) ||
    exact < BigInt(signed ? Number.MIN_SAFE_INTEGER : 0)
  ) {
    invalid(field, 'Aggregate exceeds safe integer VND range');
  }
  return money(Number(exact), field, signed);
};

function validateRange(from: string, to: string) {
  date(from, 'from');
  date(to, 'to');
  if (from > to) invalid('to', 'Must be on or after from');
}

/** Pro-rata discount allocation is a demo assumption, not an approved accounting rule. */
export function allocateDiscount(
  items: Array<{ line_no: number; gross_vnd: bigint }>,
  discount: bigint,
) {
  if (discount < 0n) throw new Error('Discount cannot be negative');
  const grossTotal = items.reduce((sum, item) => sum + item.gross_vnd, 0n);
  if (discount > grossTotal) throw new Error('Discount exceeds sale line total');
  if (grossTotal === 0n) {
    if (discount !== 0n) throw new Error('Cannot allocate discount to zero-value lines');
    return items.map(() => 0n);
  }

  const shares = items.map((item) => {
    const numerator = discount * item.gross_vnd;
    return {
      allocation: numerator / grossTotal,
      remainder: numerator % grossTotal,
      line_no: item.line_no,
    };
  });
  let remaining = discount - shares.reduce((sum, share) => sum + share.allocation, 0n);
  const order = shares
    .map((share, index) => ({ ...share, index }))
    .sort((a, b) =>
      a.remainder === b.remainder
        ? a.line_no - b.line_no
        : a.remainder > b.remainder
          ? -1
          : 1,
    );
  for (const share of order) {
    if (remaining === 0n) break;
    shares[share.index].allocation += 1n;
    remaining -= 1n;
  }
  if (remaining !== 0n) throw new Error('Discount allocation did not balance');
  return shares.map((share) => share.allocation);
}

@Injectable()
export class ReportsService {
  constructor(private readonly database: Database) {}

  async dailyProfit(household: string, day: string) {
    date(day, 'date');
    const result = await this.database.query<{
      revenue_vnd: string;
      expense_vnd: string;
    }>(
      "SELECT COALESCE(SUM(amount_vnd) FILTER (WHERE type='REVENUE'),0)::text AS revenue_vnd, " +
        "COALESCE(SUM(amount_vnd) FILTER (WHERE type='EXPENSE'),0)::text AS expense_vnd " +
        'FROM ledger_entry WHERE household_id=$1 AND entry_date=$2::date ' +
        "AND type IN ('REVENUE','EXPENSE')",
      [household, day],
    );
    const revenue = safeInteger(result.rows[0].revenue_vnd, 'revenue_vnd', true);
    const expense = safeInteger(result.rows[0].expense_vnd, 'expense_vnd', true);
    return {
      date: day,
      revenue_vnd: revenue,
      expense_vnd: expense,
      profit_vnd: money(revenue - expense, 'profit_vnd', true),
    };
  }

  async topProducts(household: string, from: string, to: string, limit: number) {
    validateRange(from, to);
    if (!Number.isInteger(limit) || limit < 1 || limit > 50) {
      invalid('limit', 'Expected an integer from 1 through 50');
    }
    const result = await this.database.query<SaleItemRow>(
      'SELECT s.id AS sale_id, s.discount_vnd::text AS discount_vnd, ' +
        'si.product_id, COALESCE(p.name, si.product_id) AS name, ' +
        'si.line_no, si.qty, si.line_total_vnd::text AS gross_vnd ' +
        'FROM sales s JOIN sale_items si ON si.sale_id=s.id ' +
        'LEFT JOIN products p ON p.id=si.product_id AND p.household_id=s.household_id ' +
      "WHERE s.household_id=$1 AND s.status IN ('SYNCED','INVOICED') " +
        "AND (s.client_created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date " +
        'BETWEEN $2::date AND $3::date ORDER BY s.id, si.line_no',
      [household, from, to],
    );

    const bySale = new Map<string, SaleItemRow[]>();
    for (const row of result.rows) {
      const items = bySale.get(row.sale_id) ?? [];
      items.push(row);
      bySale.set(row.sale_id, items);
    }
    const totals = new Map<string, { name: string; qty: bigint; revenue: bigint }>();
    for (const items of bySale.values()) {
      const allocations = allocateDiscount(
        items.map((item) => ({ line_no: item.line_no, gross_vnd: BigInt(item.gross_vnd) })),
        BigInt(items[0].discount_vnd),
      );
      items.forEach((item, index) => {
        const current = totals.get(item.product_id) ?? {
          name: item.name,
          qty: 0n,
          revenue: 0n,
        };
        current.qty += BigInt(item.qty);
        current.revenue += BigInt(item.gross_vnd) - allocations[index];
        totals.set(item.product_id, current);
      });
    }
    const items = [...totals.entries()]
      .map(([product_id, value]) => ({
        product_id,
        name: value.name,
        qty: safeInteger(value.qty.toString(), 'qty'),
        revenue_vnd: safeInteger(value.revenue.toString(), 'revenue_vnd'),
      }))
      .sort(
        (a, b) =>
          b.revenue_vnd - a.revenue_vnd || a.product_id.localeCompare(b.product_id),
      )
      .slice(0, limit);
    return { items };
  }

  async cashflow(household: string, from: string, to: string) {
    validateRange(from, to);
    const result = await this.database.query<{
      date: string;
      inflow_vnd: string;
      outflow_vnd: string;
      cash_inflow_vnd: string;
      cash_outflow_vnd: string;
      bank_inflow_vnd: string;
      bank_outflow_vnd: string;
    }>(`WITH flows AS (
      SELECT e.entry_date,e.type,e.amount_vnd,
        CASE WHEN e.type <> 'BANK' THEN 0
          WHEN e.ref_type='EXPENSE_PAYMENT' THEN e.amount_vnd
          WHEN (e.ref_type='SALE_PAYMENT' OR starts_with(e.ref_type,'SALE_PAYMENT:') OR e.ref_type='SALE_REVERSAL')
            AND e.category='QR_TRANSFER' THEN e.amount_vnd
          WHEN e.ref_type='SALE_PAYMENT' AND e.category IS NULL THEN COALESCE((
            SELECT SUM(p.amount_vnd) FILTER (WHERE p.method='QR_TRANSFER')
            FROM sales s JOIN payments p ON p.sale_id=s.id
            WHERE s.household_id=e.household_id AND s.id=e.ref_id AND p.method IN ('QR_TRANSFER','CARD')
            HAVING SUM(p.amount_vnd)=e.amount_vnd
          ),0)
          WHEN e.ref_type='SALE_REFUND_PAYMENT' THEN COALESCE((
            SELECT -SUM((payment->>'amount_vnd')::bigint)
            FROM ledger_sale_refund r CROSS JOIN LATERAL jsonb_array_elements(r.payments) payment
            WHERE r.household_id=e.household_id AND r.refund_id=e.ref_id AND payment->>'method'='QR_TRANSFER'
          ),0)
          ELSE 0 END AS bank_amount
      FROM ledger_entry e WHERE e.household_id=$1 AND e.entry_date BETWEEN $2::date AND $3::date
        AND e.type IN ('CASH','BANK')
    )
    SELECT entry_date::text AS date,
      COALESCE(SUM(amount_vnd) FILTER (WHERE amount_vnd>0),0)::text AS inflow_vnd,
      COALESCE(SUM(-amount_vnd) FILTER (WHERE amount_vnd<0),0)::text AS outflow_vnd,
      COALESCE(SUM(amount_vnd) FILTER (WHERE type='CASH' AND amount_vnd>0),0)::text AS cash_inflow_vnd,
      COALESCE(SUM(-amount_vnd) FILTER (WHERE type='CASH' AND amount_vnd<0),0)::text AS cash_outflow_vnd,
      COALESCE(SUM(bank_amount) FILTER (WHERE bank_amount>0),0)::text AS bank_inflow_vnd,
      COALESCE(SUM(-bank_amount) FILTER (WHERE bank_amount<0),0)::text AS bank_outflow_vnd
    FROM flows GROUP BY entry_date ORDER BY entry_date`, [household, from, to]);
    return {
      items: result.rows.map(row => ({
        date: row.date,
        inflow_vnd: safeInteger(row.inflow_vnd, 'inflow_vnd'),
        outflow_vnd: safeInteger(row.outflow_vnd, 'outflow_vnd'),
        cash_inflow_vnd: safeInteger(row.cash_inflow_vnd, 'cash_inflow_vnd'),
        cash_outflow_vnd: safeInteger(row.cash_outflow_vnd, 'cash_outflow_vnd'),
        bank_inflow_vnd: safeInteger(row.bank_inflow_vnd, 'bank_inflow_vnd'),
        bank_outflow_vnd: safeInteger(row.bank_outflow_vnd, 'bank_outflow_vnd'),
        other_inflow_vnd: safeInteger(String(BigInt(row.inflow_vnd) - BigInt(row.cash_inflow_vnd) - BigInt(row.bank_inflow_vnd)), 'other_inflow_vnd'),
        other_outflow_vnd: safeInteger(String(BigInt(row.outflow_vnd) - BigInt(row.cash_outflow_vnd) - BigInt(row.bank_outflow_vnd)), 'other_outflow_vnd'),
      })),
    };
  }
}
