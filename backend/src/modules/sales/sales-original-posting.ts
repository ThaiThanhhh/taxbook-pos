import { ConflictException } from '@nestjs/common';
import type { SqlClient } from '../../common/database';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import { assertVersionedLedgerReplay } from './sales-versioned-replay';

export interface OriginalEntry {
  id: string;
  book: string;
  type: string;
  category: string | null;
  day: string;
  amount: string;
  note?: string | null;
  ref_type: string;
}

export async function verifyOriginalSalePosting(
  client: SqlClient,
  household: string,
  saleId: string,
  sale: { total: string; posting_version: number | null; day: string | null },
) {
  const args = [household, saleId];
  const { rows: originals } = await client.query<OriginalEntry>(
    `SELECT id, book, type, category, entry_date::text AS day, amount_vnd::text AS amount, ref_type, note
      FROM public.ledger_entry WHERE household_id=$1 AND ref_id=$2
      AND (ref_type IN ('SALE','SALE_PAYMENT') OR starts_with(ref_type, 'SALE_PAYMENT:') OR ref_type LIKE 'SALE_SECTOR:%')`, args,
  );
  const { rows: payments } = await client.query<{
    method: SyncSaleDto['payments'][number]['method']; amount: string; reference: string | null;
  }>('SELECT method, amount_vnd::text AS amount, reference FROM public.payments WHERE sale_id=$1', [saleId]);
  const revenue = originals.filter((row) => row.type === 'REVENUE' && row.ref_type !== 'SALE_PAYMENT');
  const cash = payments.filter((row) => row.method === 'CASH').reduce((sum, row) => sum + BigInt(row.amount), 0n);
  const bank = payments.filter((row) => row.method !== 'CASH').reduce((sum, row) => sum + BigInt(row.amount), 0n);
  const paid = new Map([['CASH', cash], ['BANK', bank]]);
  if (!payments.length || cash + bank !== BigInt(sale.total)) {
    throw new ConflictException('Original payment total does not match sale');
  }
  if (sale.posting_version !== 2) {
    // Earlier Ledger projections stored multiple sectors before Sales persisted posting_version.
    const validRevenue = revenue.length > 0 &&
      revenue.reduce((sum, row) => sum + BigInt(row.amount), 0n) === BigInt(sale.total) &&
      new Set(revenue.map((row) => row.category)).size === revenue.length &&
      revenue.every((row) => row.category && row.ref_type ===
        (revenue.length === 1 ? 'SALE' : `SALE_SECTOR:${row.category}`));
    const validPayments = [...paid].every(([book, total]) => {
      const booked = originals.filter((row) => row.type === book);
      if (total === 0n) return booked.length === 0;
      const byRef = new Map(booked.map((row) => [row.ref_type, row]));
      if (booked.length === 1) {
        return BigInt(byRef.get('SALE_PAYMENT')?.amount ?? '-1') === total;
      }
      const source = payments.filter((row) =>
        (row.method === 'CASH' ? 'CASH' : 'BANK') === book && BigInt(row.amount) > 0n);
      if (source.length !== booked.length) return false;
      const actual = booked.map((row) => row.amount).sort();
      const expected = source.map((row) => row.amount).sort();
      return actual.every((amount, index) => amount === expected[index]) &&
        booked.every((_, index) => byRef.has(index === 0 ? 'SALE_PAYMENT' : `SALE_PAYMENT:${index + 1}`));
    });
    if (!validRevenue || !validPayments || originals.some((row) =>
      row.book !== row.type || row.day !== revenue[0].day || BigInt(row.amount) < 0n ||
      !['REVENUE', 'CASH', 'BANK'].includes(row.type))) {
      throw new ConflictException('Original sale postings are incomplete or inconsistent');
    }
  }
  if (sale.posting_version === 2) {
    const { rows: items } = await client.query('SELECT 1 FROM public.sale_items WHERE sale_id=$1', [saleId]);
    await assertVersionedLedgerReplay(client, household, saleId, sale.day, {
      items,
      payments: payments.map((row) => ({
        method: row.method, amount_vnd: Number(row.amount), reference: row.reference ?? undefined,
      })),
    });
  }
  return { originals, revenue, payments };
}
