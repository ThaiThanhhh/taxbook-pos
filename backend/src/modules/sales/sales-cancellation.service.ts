import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { isUUID } from 'class-validator';
import { Database, type SqlClient } from '../../common/database';
import { InventoryRepository } from '../catalog/inventory.repository';
import { InvoiceOutboxRepository } from '../invoice/invoice-outbox.repository';
import { assertOpen, lockHousehold } from '../ledger/helpers';
import { LedgerService } from '../ledger/ledger.service';
import { lockSalesSyncHousehold } from './sales-cross-table.guard';
import { SalesService } from './sales.service';
import { verifyOriginalSalePosting, type OriginalEntry } from './sales-original-posting';

@Injectable()
export class SalesCancellationService {
  constructor(
    private readonly database: Database,
    private readonly inventory: InventoryRepository,
    private readonly outbox: InvoiceOutboxRepository,
    private readonly ledger: LedgerService,
    private readonly sales: SalesService,
  ) {}

  async cancel(household: string, saleId: string, key: string, body: unknown) {
    const reason = (body as { reason?: unknown } | null)?.reason;
    if (typeof key !== 'string' || !isUUID(key) ||
        typeof reason !== 'string' || !reason.trim() || reason.length > 500) {
      throw new BadRequestException('A UUID Idempotency-Key and a reason of 1–500 characters are required');
    }
    const requestKey = key.toLowerCase();
    const cancellationReason = reason.trim();
    await this.database.transaction(async (client) => {
      await lockSalesSyncHousehold(client, household);
      // Invoice completion and enqueue also lock sale before outbox.
      const args = [household, saleId];
      const { rows: [sale] } = await client.query<{
        status: string; total: string; posting_version: number | null; day: string | null;
      }>(
        'SELECT status, total_vnd::text AS total, posting_version, posting_entry_date::text AS day FROM public.sales WHERE household_id=$1 AND id=$2 FOR UPDATE',
        args,
      );
      if (!sale) throw new NotFoundException('Sale not found');
      const { rows: [job] } = await client.query<{ status: string; attempts: number }>(
        'SELECT status, attempts FROM public.invoice_outbox WHERE household_id=$1 AND sale_id=$2 FOR UPDATE', args,
      );
      const { rows: [event] } = await client.query<{ sale_id: string; request_key: string; reason: string }>(
        'SELECT sale_id, request_key::text, reason FROM public.sales_cancellations WHERE household_id=$1 AND (request_key=$3 OR sale_id=$2) ORDER BY (request_key=$3) DESC LIMIT 1',
        [...args, requestKey],
      );
      if (event && (event.sale_id !== saleId || event.request_key !== requestKey || event.reason !== cancellationReason)) {
        throw new ConflictException('Sale already canceled or idempotency key reused with different input');
      }
      if (sale.status !== (event ? 'CANCELED' : 'SYNCED')) {
        throw new ConflictException('Sale is not in a cancellable state');
      }
      const invoice = await client.query('SELECT 1 FROM public.invoices WHERE sale_id=$1 LIMIT 1', [saleId]);
      const allowedJob = !job || job.attempts === 0 && job.status === (event ? 'SUPPRESSED' : 'PENDING');
      if (invoice.rows.length || !allowedJob) {
        throw new ConflictException('Invoice already submitted or requires reconciliation');
      }
      await lockHousehold(client, household);
      const refund = await client.query('SELECT 1 FROM public.ledger_sale_refund WHERE household_id=$1 AND sale_id=$2 LIMIT 1', args);
      if (refund.rows.length) throw new ConflictException('Sale already has a refund');

      const { originals, revenue } = await verifyOriginalSalePosting(client, household, saleId, sale);
      if (!event) {
        await assertOpen(client, household, revenue[0].day);
        const reversal = await this.ledger.reverseSale(household, saleId, cancellationReason, client);
        if (reversal.duplicate && originals.some((row) => BigInt(row.amount) !== 0n)) {
          throw new ConflictException('Sale already has a Ledger reversal');
        }
        await this.inventory.returnCanceledSale(household, saleId, client);
        if (job) {
          await this.outbox.suppressUnsent(household, saleId, client);
        }
        await client.query(
          'INSERT INTO public.sales_cancellations (household_id,sale_id,request_key,reason) VALUES ($1,$2,$3,$4)',
          [...args, requestKey, cancellationReason],
        );
        await client.query("UPDATE public.sales SET status='CANCELED' WHERE household_id=$1 AND id=$2", args);
      }
      await this.verifyEffects(client, household, saleId, originals, cancellationReason);
    });
    return this.sales.findById(household, saleId);
  }

  private async verifyEffects(client: SqlClient, household: string, saleId: string, originals: OriginalEntry[], reason: string) {
    const { rows: reversals } = await client.query<OriginalEntry & { ref_id: string; note: string }>(
      `SELECT book, type, category, entry_date::text AS day, amount_vnd::text AS amount, ref_id, note
       FROM public.ledger_entry WHERE household_id=$1 AND ref_type='SALE_REVERSAL' AND ref_id=ANY($2::text[])`,
      [household, originals.map((row) => row.id)],
    );
    const expected = new Map(originals.filter((row) => BigInt(row.amount) !== 0n).map((row) => [row.id, row]));
    if (expected.size !== reversals.length) throw new ConflictException('Sale reversal set is incomplete');
    for (const row of reversals) {
      const source = expected.get(row.ref_id);
      if (!source || source.book !== row.book || source.type !== row.type || source.category !== row.category ||
          source.day !== row.day || BigInt(source.amount) !== -BigInt(row.amount) || row.note !== reason) {
        throw new ConflictException('Sale reversal differs from original posting');
      }
      expected.delete(row.ref_id);
    }
    const unmatched = await client.query(
      `SELECT product_id FROM public.inventory_movements WHERE household_id=$1 AND reference_id=$2
         AND movement_type IN ('SALE_OUT','SALE_RETURN')
       GROUP BY product_id HAVING COUNT(*) <> 2 OR SUM(quantity_delta) <> 0`, [household, saleId],
    );
    if (unmatched.rows.length) throw new ConflictException('Sale inventory return is incomplete or inconsistent');
  }
}
