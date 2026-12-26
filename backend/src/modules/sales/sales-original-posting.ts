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
  if (sale.posting_version !== 2 && (!revenue.length || revenue.reduce((sum, row) => sum + BigInt(row.amount), 0n) !== BigInt(sale.total) ||
      originals.some((row) => row.book !== row.type || row.day !== revenue[0].day || BigInt(row.amount) < 0n ||
        (row.type === 'REVENUE' ? row.ref_type === 'SALE_PAYMENT' || !row.category :
          row.ref_type !== 'SALE_PAYMENT' || BigInt(row.amount) === 0n || paid.get(row.type) !== BigInt(row.amount))) ||
      originals.length !== revenue.length + [...paid.values()].filter((amount) => amount > 0n).length ||
      new Set(originals.map((row) => `${row.ref_type}/${row.type}`)).size !== originals.length ||
      (revenue.length !== 1 || revenue[0].ref_type !== 'SALE'))) {
    throw new ConflictException('Original sale postings are incomplete or inconsistent');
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
