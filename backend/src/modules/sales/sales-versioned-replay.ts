import { ConflictException } from '@nestjs/common';
import type { SqlClient } from '../../common/database';
import { hash } from '../ledger/helpers';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import { toLedgerSectorPosting } from './sales-ledger-v2.contract';
import { canonicalSalePayments, isVersionedPostingSector } from './sales-versioned-contract';

/** Verify originals only. Reversals and refunds are separate append-only events. */
export async function assertVersionedLedgerReplay(
  client: SqlClient,
  householdId: string,
  saleId: string,
  entryDate: string | null,
  sale: Pick<SyncSaleDto, 'payments'> & { items: readonly unknown[] },
): Promise<void> {
  const fail = () => new ConflictException('Stored version 2 posting is incomplete or inconsistent');
  if (!entryDate) throw fail();
  const { rows: sectors } = await client.query<{
    sector_code: string; amount: string; lines: number; layout: string | null;
  }>(
    `SELECT i.sector_code_snapshot AS sector_code, SUM(i.net_revenue_vnd)::text AS amount,
            COUNT(*)::int AS lines, s.posting_payment_layout AS layout
     FROM public.sale_items i JOIN public.sales s ON s.id = i.sale_id
     WHERE s.household_id = $1 AND s.id = $2
     GROUP BY i.sector_code_snapshot, s.posting_payment_layout`,
    [householdId, saleId],
  );
  if (sectors.reduce((sum, sector) => sum + sector.lines, 0) !== sale.items.length ||
      !sectors.length || sectors.some((sector) => !isVersionedPostingSector(sector.sector_code))) throw fail();

  const revenue = sectors.map((row) => ({ sector_code: row.sector_code, amount_vnd: Number(row.amount) }))
    .sort((a, b) => a.sector_code < b.sector_code ? -1 : a.sector_code > b.sector_code ? 1 : 0);
  const payments = canonicalSalePayments(sale.payments).map(({ method, amount_vnd }) => ({ method, amount_vnd }));
  const total = payments.reduce((sum, payment) => sum + payment.amount_vnd, 0);
  if (revenue.some((row) => !Number.isSafeInteger(row.amount_vnd)) ||
      revenue.reduce((sum, row) => sum + row.amount_vnd, 0) !== total) throw fail();
  const fingerprint = hash(toLedgerSectorPosting({
    posting_version: 2, sale_id: saleId, entry_date: entryDate, total_vnd: total,
    revenue_by_sector: revenue, payments,
  }));
  const expected = new Map<string, { category: string | null; amount: string; note: string | null }>();
  for (const sector of revenue) {
    const ref = revenue.length === 1 ? 'SALE' : `SALE_SECTOR:${sector.sector_code}`;
    expected.set(`${ref}/REVENUE`, {
      category: sector.sector_code, amount: String(sector.amount_vnd), note: fingerprint,
    });
  }
  for (const kind of ['CASH', 'BANK']) {
    const positive = payments.filter((p) => (p.method === 'CASH' ? 'CASH' : 'BANK') === kind && p.amount_vnd > 0);
    const amounts = sectors[0].layout === 'SPLIT' ? positive.map((p) => p.amount_vnd)
      : [positive.reduce((sum, p) => sum + p.amount_vnd, 0)].filter((amount) => amount > 0);
    for (const [index, paid] of amounts.entries()) {
      const ref = index === 0 ? 'SALE_PAYMENT' : `SALE_PAYMENT:${index + 1}`;
      expected.set(`${ref}/${kind}`, { category: sectors[0].layout === 'SPLIT' ? positive[index].method : null, amount: String(paid), note: null });
    }
  }
  const { rows } = await client.query<{
    ref_type: string; type: string; book: string; day: string;
    category: string | null; amount: string; note: string | null;
  }>(
    `SELECT ref_type, type, book, entry_date::text AS day, category, amount_vnd::text AS amount, note
     FROM public.ledger_entry WHERE household_id = $1 AND ref_id = $2
       AND (ref_type IN ('SALE', 'SALE_PAYMENT') OR starts_with(ref_type, 'SALE_PAYMENT:') OR ref_type LIKE 'SALE_SECTOR:%')`,
    [householdId, saleId],
  );
  if (rows.length !== expected.size) throw fail();
  for (const row of rows) {
    const key = `${row.ref_type}/${row.type}`;
    const wanted = expected.get(key);
    if (!wanted || row.book !== row.type || row.day !== entryDate ||
        (row.category !== wanted.category && (row.type === 'REVENUE' || row.category !== null)) || row.amount !== wanted.amount || row.note !== wanted.note) throw fail();
    expected.delete(key);
  }
}
