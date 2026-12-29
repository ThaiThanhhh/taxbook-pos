import { ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { isUUID } from 'class-validator';
import { Database, type SqlClient } from '../../common/database';
import { invalid } from '../../common/http';
import { InventoryRepository } from '../catalog/inventory.repository';
import { InvoiceOutboxRepository } from '../invoice/invoice-outbox.repository';
import { assertOpen, hash, lockHousehold } from '../ledger/helpers';
import type { SaleRefundPosting } from '../ledger/sales-ledger.contract';
import { LedgerService } from '../ledger/ledger.service';
import { parseFullRefund, type FullRefundRequest } from './dto/full-refund.dto';
import { SandboxRefundPayout } from './sandbox-refund-payout';
import { lockSalesSyncHousehold } from './sales-cross-table.guard';
import { assessSaleTime } from './sales-offline-time.policy';
import { verifyOriginalSalePosting } from './sales-original-posting';
import { SalesRefundRepository } from './sales-refund.repository';

@Injectable()
export class SalesRefundService {
  constructor(
    private readonly database: Database,
    private readonly repository: SalesRefundRepository,
    private readonly payout: SandboxRefundPayout,
    private readonly inventory: InventoryRepository,
    private readonly outbox: InvoiceOutboxRepository,
    private readonly ledger: LedgerService,
  ) {}

  async list(household: string, saleId: string) {
    const sale = await this.database.query('SELECT 1 FROM public.sales WHERE household_id=$1 AND id=$2', [household, saleId]);
    if (!sale.rows.length) throw new NotFoundException('Sale not found');
    return { items: await this.repository.list(household, saleId) };
  }

  async detail(household: string, saleId: string, refundId: string) {
    if (!isUUID(refundId)) invalid('refund_id', 'Expected a UUID');
    const [refund] = await this.repository.list(household, saleId, refundId);
    if (!refund) throw new NotFoundException('Refund not found');
    return refund;
  }

  async create(household: string, saleId: string, inputKey: string, body: unknown) {
    const { key, request } = parseFullRefund(inputKey, body);
    const fingerprint = hash({ sale_id: saleId, ...request });
    return this.database.transaction(async (client) => {
      await lockSalesSyncHousehold(client, household);
      const args = [household, saleId];
      const { rows: [sale] } = await client.query<{
        status: string; total: string; posting_version: number | null; day: string | null;
      }>(
        `SELECT status, total_vnd::text AS total, posting_version, posting_entry_date::text AS day
         FROM public.sales WHERE household_id=$1 AND id=$2 FOR UPDATE`, args,
      );
      if (!sale) throw new NotFoundException('Sale not found');
      const { rows: [previous] } = await client.query<{ sale_id: string; request_fingerprint: string }>(
        'SELECT sale_id, request_fingerprint FROM public.sales_full_refunds WHERE household_id=$1 AND request_key=$2',
        [household, key],
      );
      if (previous) {
        if (previous.sale_id !== saleId || previous.request_fingerprint !== fingerprint || sale.status !== 'REFUNDED') {
          throw new ConflictException('Refund key reused with different input or inconsistent state');
        }
        return (await this.repository.list(household, saleId, undefined, client))[0];
      }
      if (sale.status !== 'SYNCED') throw new ConflictException('Sale not eligible for refund');
      if (BigInt(request.amount_vnd) !== BigInt(sale.total)) {
        throw new ConflictException('Only a full refund of the verified paid balance is supported');
      }
      const { rows: [job] } = await client.query<{ status: string; attempts: number }>(
        'SELECT status,attempts FROM public.invoice_outbox WHERE household_id=$1 AND sale_id=$2 FOR UPDATE', args,
      );
      const invoice = await client.query('SELECT 1 FROM public.invoices WHERE sale_id=$1 LIMIT 1', [saleId]);
      if (invoice.rows.length || job && (job.status !== 'PENDING' || job.attempts !== 0)) {
        throw new ConflictException('Invoice already submitted or requires reconciliation');
      }
      await lockHousehold(client, household);
      const prior = await client.query('SELECT 1 FROM public.ledger_sale_refund WHERE household_id=$1 AND sale_id=$2 LIMIT 1', args);
      if (prior.rows.length) throw new ConflictException('Existing Ledger refund requires reconciliation');
      const { originals, revenue, payments } = await verifyOriginalSalePosting(client, household, saleId, sale);
      if (sale.posting_version !== 2 && !/^[0-9a-f]{64}$/.test(revenue[0].note ?? '')) {
        throw new ConflictException('Original legacy projection cannot be verified');
      }
      const reversed = await client.query(
        "SELECT 1 FROM public.ledger_entry WHERE household_id=$1 AND ref_type='SALE_REVERSAL' AND ref_id=ANY($2::text[]) LIMIT 1",
        [household, originals.map((row) => row.id)],
      );
      if (reversed.rows.length) throw new ConflictException('Sale already reversed');
      const { rows: [config] } = await client.query<{ time_zone: string }>(
        'SELECT time_zone FROM public.sales_accounting_config WHERE household_id=$1', [household],
      );
      if (config?.time_zone !== 'Asia/Ho_Chi_Minh' && config?.time_zone !== 'UTC') {
        throw new ConflictException('Household accounting timezone is unavailable');
      }
      const acceptedAt = new Date();
      const { serverDate } = assessSaleTime(acceptedAt.toISOString(), acceptedAt, config.time_zone);
      if (serverDate < revenue[0].day) throw new ConflictException('Refund date precedes the original posting');
      await assertOpen(client, household, serverDate);
      const restock = await this.resolveReturns(client, household, saleId, request.returned_items);
      const refundId = randomUUID();
      const payoutByMethod = new Map<SaleRefundPosting['payments'][number]['method'], number>();
      for (const payment of payments) {
        if (Number(payment.amount) > 0) {
          payoutByMethod.set(payment.method, (payoutByMethod.get(payment.method) ?? 0) + Number(payment.amount));
        }
      }
      const posting: SaleRefundPosting = {
        refund_id: refundId, sale_id: saleId, entry_date: serverDate,
        amount_vnd: request.amount_vnd, reason: request.reason,
        sector_amounts: revenue.filter((row) => Number(row.amount) > 0)
          .map((row) => ({ sector_code: row.category!, amount_vnd: Number(row.amount) }))
          .sort((a, b) => a.sector_code.localeCompare(b.sector_code)),
        payments: Array.from(payoutByMethod, ([method, amount_vnd]) => ({ method, amount_vnd }))
          .sort((a, b) => a.method.localeCompare(b.method)),
      };
      const confirmation = this.payout.confirm(refundId, acceptedAt);
      await this.repository.save(client, household, key, fingerprint, posting, request.returned_items, confirmation);
      const ledgerResult = await this.ledger.refundSale(household, posting, client);
      if (ledgerResult.duplicate) throw new ConflictException('New refund already has a Ledger posting');
      await this.inventory.returnRefundedItems(household, refundId, restock, client);
      if (job) await this.outbox.suppressUnsent(household, saleId, client);
      await client.query("UPDATE public.sales SET status='REFUNDED' WHERE household_id=$1 AND id=$2", args);
      return (await this.repository.list(household, saleId, refundId, client))[0];
    });
  }

  private async resolveReturns(client: SqlClient, household: string, saleId: string, requested: FullRefundRequest['returned_items']) {
    if (!requested.length) return [];
    const { rows: lines } = await client.query<{ line_no: number; product_id: string; qty: number }>(
      'SELECT line_no,product_id,qty FROM public.sale_items WHERE sale_id=$1', [saleId],
    );
    const { rows: movements } = await client.query<{ product_id: string; quantity: string }>(
      `SELECT product_id,(-quantity_delta)::text AS quantity FROM public.inventory_movements
       WHERE household_id=$1 AND reference_id=$2 AND movement_type='SALE_OUT'`, [household, saleId],
    );
    const soldByLine = new Map(lines.map((line) => [line.line_no, line]));
    const deducted = new Map(movements.map((row) => [row.product_id, BigInt(row.quantity)]));
    const soldByProduct = new Map<string, bigint>();
    const toStock = new Map<string, number>();
    for (const line of lines) {
      soldByProduct.set(line.product_id, (soldByProduct.get(line.product_id) ?? 0n) + BigInt(line.qty));
    }
    for (const item of requested) {
      const original = soldByLine.get(item.line_no);
      if (!original || item.qty > original.qty) invalid('returned_items', 'Return exceeds original sale line');
      const originalDeduction = deducted.get(original.product_id);
      if (originalDeduction === undefined) continue;
      if (originalDeduction !== soldByProduct.get(original.product_id)) {
        throw new ConflictException('Original stock deduction cannot be verified');
      }
      toStock.set(original.product_id, (toStock.get(original.product_id) ?? 0) + item.qty);
    }
    return Array.from(toStock, ([product_id, qty]) => ({ product_id, qty }))
      .sort((a, b) => a.product_id.localeCompare(b.product_id));
  }
}
