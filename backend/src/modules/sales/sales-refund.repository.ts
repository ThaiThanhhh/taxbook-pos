import { Injectable } from '@nestjs/common';
import { Database, type SqlClient } from '../../common/database';
import type { SaleRefundPosting } from '../ledger/sales-ledger.contract';
import type { FullRefundRequest } from './dto/full-refund.dto';
import type { SandboxRefundPayout } from './sandbox-refund-payout';

export interface RefundRecord {
  refund_id: string;
  sale_id: string;
  status: 'REFUNDED';
  amount_vnd: number;
  entry_date: string;
  reason: string;
  sector_amounts: SaleRefundPosting['sector_amounts'];
  payments: SaleRefundPosting['payments'];
  returned_items: FullRefundRequest['returned_items'];
  confirmation: ReturnType<SandboxRefundPayout['confirm']>;
}

@Injectable()
export class SalesRefundRepository {
  constructor(private readonly database: Database) {}

  async list(household: string, saleId: string, refundId?: string, client: SqlClient = this.database) {
    const { rows } = await client.query<RefundRecord>(
      `SELECT r.refund_id, r.sale_id, 'REFUNDED' AS status, r.amount_vnd::float8, r.entry_date::text,
        r.reason, r.sector_amounts, r.returned_items,
        jsonb_build_object('kind',r.confirmation_kind,'reference',r.confirmation_reference,
          'confirmed_at',r.confirmed_at) AS confirmation,
        (SELECT jsonb_agg(jsonb_build_object('method',p.method,'amount_vnd',p.amount_vnd) ORDER BY p.method)
         FROM public.sales_refund_payments p WHERE p.refund_id=r.refund_id) AS payments
       FROM public.sales_full_refunds r WHERE r.household_id=$1 AND r.sale_id=$2
         AND ($3::uuid IS NULL OR r.refund_id=$3)`, [household, saleId, refundId ?? null],
    );
    return rows;
  }

  async save(
    client: SqlClient,
    household: string,
    key: string,
    fingerprint: string,
    posting: SaleRefundPosting,
    returnedItems: FullRefundRequest['returned_items'],
    confirmation: ReturnType<SandboxRefundPayout['confirm']>,
  ) {
    await client.query(
      `INSERT INTO public.sales_full_refunds
       (refund_id, household_id, sale_id, request_key, request_fingerprint, amount_vnd, entry_date,
        reason, sector_amounts, returned_items, confirmation_kind, confirmation_reference, confirmed_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9::jsonb,$10::jsonb,$11,$12,$13)`,
      [posting.refund_id, household, posting.sale_id, key, fingerprint, posting.amount_vnd, posting.entry_date,
        posting.reason, JSON.stringify(posting.sector_amounts), JSON.stringify(returnedItems),
        confirmation.kind, confirmation.reference, confirmation.confirmed_at],
    );
    for (const payment of posting.payments) {
      await client.query(
        'INSERT INTO public.sales_refund_payments (refund_id,method,amount_vnd) VALUES ($1,$2,$3)',
        [posting.refund_id, payment.method, payment.amount_vnd],
      );
    }
  }
}
