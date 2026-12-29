import { lockAndCheckCrossTable } from './sales-cross-table.guard';
import {
  ConflictException,
  Injectable,
  ServiceUnavailableException,
} from '@nestjs/common';

import {
  Database,
  type SqlClient,
} from '../../common/database';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import {
  assertAcceptedSaleContract, canonicalSalePayments, isVersionedPostingSector,
  prepareVersionedRevenue, SalesSnapshotReview, salesRequestFingerprint,
  validateSalesContract, versionedPostingEnabled, type VersionedRevenueAllocation,
} from './sales-versioned-contract';
import { assertVersionedLedgerReplay } from './sales-versioned-replay';

interface SaleAmounts {
  totalVnd: number;
  discountVnd: number;
}

@Injectable()
export class SalesRepository {
  constructor(private readonly database: Database) {}

  // Kiểm tra đơn đã đồng bộ trước khi lấy cấu hình kế toán.
  // Chỉ được truy vấn database sandbox.
  async findExistingForSync(
    householdId: string,
    deviceId: string,
    sale: SyncSaleDto,
  ) {
    let url: URL;

    try {
      url = new URL(process.env.DATABASE_URL ?? '');
    } catch {
      throw new ServiceUnavailableException(
        'Cấu hình database không hợp lệ',
      );
    }

    if (
      !['postgresql:', 'postgres:'].includes(url.protocol) ||
      !['localhost', '127.0.0.1'].includes(url.hostname) ||
      url.pathname !== '/taxbook_sales_test'
    ) {
      throw new ServiceUnavailableException(
        'Chỉ được kiểm tra Sales trong database sandbox',
      );
    }

    const db = await this.database.query<{ db: string }>(
      'SELECT current_database() AS db',
    );

    if (db.rows[0]?.db !== 'taxbook_sales_test') {
      throw new ServiceUnavailableException(
        'Database thực tế không phải sandbox',
      );
    }

    const result = await this.database.query<{
      id: string;
      device_id: string;
      local_seq: number;
      status: string;
      request_fingerprint: string | null;
      posting_entry_date: string | null;
    }>(
      `SELECT id, device_id, local_seq, status, request_fingerprint, posting_entry_date::text
       FROM public.sales
       WHERE household_id = $1
         AND client_op_id = $2
       LIMIT 1`,
      [householdId, sale.client_op_id],
    );

    const existing = result.rows[0];

    if (!existing) {
      return null;
    }

    if (
      existing.device_id !== deviceId ||
      Number(existing.local_seq) !== sale.local_seq
    ) {
      throw new ConflictException(
        'client_op_id không khớp thiết bị hoặc thứ tự đơn',
      );
    }

    assertAcceptedSaleContract(existing.request_fingerprint, sale);
    if (sale.posting_version === 2) {
      await assertVersionedLedgerReplay(this.database, householdId, existing.id, existing.posting_entry_date, sale);
    }

    return {
      sale_id: existing.id,
      status: existing.status,
      duplicate: true as const,
    };
  }



  // Lấy chi tiết đơn bán thuộc đúng hộ kinh doanh
  async findById(householdId: string, saleId: string) {
    const result = await this.database.query<{
      id: string;
      client_op_id: string;
      device_id: string;
      local_seq: number;
      tmp_number: string | null;
      total_vnd: string;
      discount_vnd: string;
      status: string;
      client_created_at: Date;
      created_at: Date;
      items: Array<{
        product_id: string;
        qty: number;
        unit_price_vnd: string;
        line_total_vnd: string;
      }>;
      payments: Array<{
        method: string;
        amount_vnd: string;
        reference: string | null;
      }>;
    }>(
      `SELECT
         s.id,
         s.client_op_id,
         s.device_id,
         s.local_seq,
         s.tmp_number,
         s.total_vnd::text AS total_vnd,
         s.discount_vnd::text AS discount_vnd,
         s.status,
         s.client_created_at,
         s.created_at,

         COALESCE((
           SELECT jsonb_agg(
             jsonb_build_object(
               'product_id', si.product_id,
               'qty', si.qty,
               'unit_price_vnd', si.unit_price_vnd::text,
               'line_total_vnd', si.line_total_vnd::text
             )
             ORDER BY si.line_no
           )
           FROM sale_items si
           WHERE si.sale_id = s.id
         ), '[]'::jsonb) AS items,

         COALESCE((
           SELECT jsonb_agg(
             jsonb_build_object(
               'method', p.method,
               'amount_vnd', p.amount_vnd::text,
               'reference', p.reference
             )
             ORDER BY p.created_at, p.id
           )
           FROM payments p
           WHERE p.sale_id = s.id
         ), '[]'::jsonb) AS payments

       FROM sales s
       WHERE s.id = $1
         AND s.household_id = $2
       LIMIT 1`,
      [saleId, householdId],
    );

    const sale = result.rows[0];

    if (!sale) {
      return null;
    }

    // Chỉ chuyển BIGINT thành number khi còn trong giới hạn an toàn
    const toSafeMoney = (value: string): number => {
      const amount = Number(value);

      if (!Number.isSafeInteger(amount) || amount < 0) {
        throw new Error('Số tiền vượt giới hạn an toàn');
      }

      return amount;
    };

    return {
      ...sale,
      total_vnd: toSafeMoney(sale.total_vnd),
      discount_vnd: toSafeMoney(sale.discount_vnd),
      items: sale.items.map((item) => ({
        ...item,
        unit_price_vnd: toSafeMoney(item.unit_price_vnd),
        line_total_vnd: toSafeMoney(item.line_total_vnd),
      })),
      payments: sale.payments.map((payment) => ({
        ...payment,
        amount_vnd: toSafeMoney(payment.amount_vnd),
      })),
    };
  }



  // Lưu một giao dịch bán trong transaction

async createSale(
  householdId: string,
  deviceId: string,
  sale: SyncSaleDto,
  amounts: SaleAmounts,
  onAccepted?: (
    client: SqlClient,
    saleId: string,
    projection?: VersionedRevenueAllocation,
  ) => Promise<void>,
  versionedEntryDate?: string,
) {

    validateSalesContract(sale);
    const versioned = sale.posting_version === 2;
    if (versioned && (!versionedPostingEnabled() || !versionedEntryDate || !onAccepted)) {
      throw new ConflictException('Version 2 sales cannot be posted at this checkpoint');
    }
    return this.database.transaction(async (client) => {
      // Khóa transaction theo hộ kinh doanh.
      // Kiểm tra đơn chưa tồn tại trong bảng chờ đối soát.
      await lockAndCheckCrossTable(
        client,
        householdId,
        deviceId,
        sale.client_op_id,
        sale.local_seq,
        'sales_sync_review',
      );

      // 1. Lưu thông tin đơn bán

      const inserted = await client.query<{ id: string }>(
        `INSERT INTO sales (
           household_id,
           client_op_id,
           device_id,
           local_seq,
           tmp_number,
           total_vnd,
           discount_vnd,
           status,
           client_created_at${versioned ? ', posting_version, request_fingerprint, posting_entry_date, posting_payment_layout' : ''}
         )
         VALUES ($1, $2, $3, $4, $5, $6, $7, 'SYNCED', $8${versioned ? ", 2, $9, $10, 'SPLIT'" : ''})
         ON CONFLICT DO NOTHING
         RETURNING id`,
        [
          householdId,
          sale.client_op_id,
          deviceId,
          sale.local_seq,
          sale.tmp_number ?? null,
          amounts.totalVnd.toString(),
          amounts.discountVnd.toString(),
          sale.client_created_at,
          ...(versioned ? [salesRequestFingerprint(sale), versionedEntryDate] : []),
        ],
      );


      // 2. Xử lý trường hợp đơn đã tồn tại
      if (inserted.rows.length === 0) {
        const existing = await client.query<{
          id: string;
          device_id: string;
          local_seq: number;
          status: string;
          request_fingerprint: string | null;
          posting_entry_date: string | null;
        }>(
          `SELECT id, device_id, local_seq, status, request_fingerprint, posting_entry_date::text
           FROM sales
           WHERE client_op_id = $1
             AND household_id = $2`,
          [sale.client_op_id, householdId],
        );

        const previousSale = existing.rows[0];

        if (previousSale) {
          if (
            previousSale.device_id !== deviceId ||
            previousSale.local_seq !== sale.local_seq
          ) {
            throw new ConflictException(
              'client_op_id không khớp thiết bị hoặc thứ tự đơn',
            );
          }

          assertAcceptedSaleContract(previousSale.request_fingerprint, sale);
          if (versioned) {
            await assertVersionedLedgerReplay(
              client, householdId, previousSale.id, previousSale.posting_entry_date, sale,
            );
          }
          return {
            sale_id: previousSale.id,
            status: previousSale.status,
            duplicate: true,
          };
        }

        throw new ConflictException(
          'Thiết bị đã sử dụng local_seq này cho đơn khác',
        );
      }

      const saleId = inserted.rows[0].id;
      let projection: VersionedRevenueAllocation | undefined;
      if (versioned) {
        const prepared = await prepareVersionedRevenue(client, householdId, sale);
        if (!prepared) throw new SalesSnapshotReview('SECTOR_SNAPSHOT_UNVERIFIED');
        if (prepared.revenue_by_sector.some(({ sector_code }) => !isVersionedPostingSector(sector_code))) {
          throw new SalesSnapshotReview('SECTOR_POSTING_UNSUPPORTED');
        }
        projection = prepared;
      }

      // 3. Lưu các sản phẩm trong đơn
      for (let index = 0; index < sale.items.length; index++) {
        const item = sale.items[index];
        const snapshot = projection?.lines[index];

        await client.query(
          `INSERT INTO sale_items (
             sale_id,
             line_no,
             product_id,
             qty,
             unit_price_vnd${snapshot ? ', sector_code_snapshot, product_version_snapshot, allocated_discount_vnd, net_revenue_vnd' : ''}
           )
           VALUES ($1, $2, $3, $4, $5${snapshot ? ', $6, $7, $8, $9' : ''})`,
          [
            saleId,
            index + 1,
            item.product_id,
            item.qty,
            item.unit_price_vnd.toString(),
            ...(snapshot ? [
              snapshot.sector_code_snapshot, snapshot.product_version_snapshot,
              snapshot.allocated_discount_vnd, snapshot.net_revenue_vnd,
            ] : []),
          ],
        );
      }

      // 4. Lưu các khoản thanh toán
      for (const payment of versioned ? canonicalSalePayments(sale.payments) : sale.payments) {
        await client.query(
          `INSERT INTO payments (
             sale_id,
             method,
             amount_vnd,
             reference
           )
           VALUES ($1, $2, $3, $4)`,
          [
            saleId,
            payment.method,
            payment.amount_vnd.toString(),
            payment.reference ?? null,
          ],
        );
      }


// 5. Gọi xử lý bổ sung trong cùng transaction
// Sau này sẽ dùng để ghi nhận doanh thu Ledger.
if (onAccepted) {
  if (projection) await onAccepted(client, saleId, projection);
  else await onAccepted(client, saleId);
}

// 6. Hoàn tất giao dịch
return {
  sale_id: saleId,
  status: 'SYNCED',
  duplicate: false,
};

    });
  }
}
