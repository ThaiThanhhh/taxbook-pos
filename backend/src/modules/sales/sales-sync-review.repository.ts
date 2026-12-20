import { lockAndCheckCrossTable } from './sales-cross-table.guard';
import {
  BadRequestException,
  ConflictException,
  Injectable,
  ServiceUnavailableException,
} from '@nestjs/common';

import { Database } from '../../common/database';
import type { SyncSaleDto } from './dto/sync-sales.dto';

export type SyncReviewReason =
  | 'CROSS_DAY'
  | 'FUTURE_TIME'
  | 'INVALID_TIME'
  | 'CLOSED_PERIOD';

interface ReviewRow {
  id: string;
  client_op_id: string;
  device_id: string;
  local_seq: number;
  status: string;
  reason: string;
  payload_matches: boolean;
}

@Injectable()
export class SalesSyncReviewRepository {
  constructor(private readonly database: Database) {}

  async savePending(
    householdId: string,
    deviceId: string,
    sale: SyncSaleDto,
    reason: SyncReviewReason,
  ) {
    if (!householdId?.trim() || !deviceId?.trim()) {
      throw new BadRequestException(
        'Thiếu thông tin hộ kinh doanh hoặc thiết bị',
      );
    }

    // Không cho phép sử dụng database chính.
    let url: URL;

    try {
      url = new URL(process.env.DATABASE_URL ?? '');
    } catch {
      throw new ServiceUnavailableException(
        'DATABASE_URL không hợp lệ',
      );
    }

    if (
      !['postgresql:', 'postgres:'].includes(url.protocol) ||
      !['127.0.0.1', 'localhost'].includes(url.hostname) ||
      url.pathname !== '/taxbook_sales_test'
    ) {
      throw new ServiceUnavailableException(
        'Chỉ được thao tác trên database sandbox',
      );
    }

    const payload = JSON.stringify(sale);

    return this.database.transaction(async (client) => {
      // Xác minh database trên chính kết nối sẽ ghi.
      const db = await client.query<{ db: string }>(
        'SELECT current_database() AS db',
      );

      if (db.rows[0]?.db !== 'taxbook_sales_test') {
        throw new ServiceUnavailableException(
          'Database thực tế không phải sandbox',
        );
      }

      // Khóa giao dịch và kiểm tra đơn bên bảng Sales.
      // Phải thực hiện trước INSERT vào bảng đối soát.
      await lockAndCheckCrossTable(
        client,
        householdId,
        deviceId,
        sale.client_op_id,
        sale.local_seq,
        'sales',
      );


      // Ghi đơn chờ đối soát nếu chưa tồn tại.
      const inserted = await client.query<{
        id: string;
        status: string;
        reason: string;
      }>(
        `INSERT INTO public.sales_sync_review (
           household_id,
           client_op_id,
           device_id,
           local_seq,
           sale_payload,
           reason
         )
         VALUES ($1, $2, $3, $4, $5::jsonb, $6)
         ON CONFLICT DO NOTHING
         RETURNING id, status, reason`,
        [
          householdId,
          sale.client_op_id,
          deviceId,
          sale.local_seq,
          payload,
          reason,
        ],
      );

      if (inserted.rows.length > 0) {
        const row = inserted.rows[0];

        return {
          review_id: row.id,
          status: row.status,
          reason: row.reason,
          duplicate: false,
        };
      }

      // Nếu trùng, tìm bản ghi cũ.
      const existing = await client.query<ReviewRow>(
        `SELECT
           id,
           client_op_id::text AS client_op_id,
           device_id,
           local_seq,
           status,
           reason,
           sale_payload = $5::jsonb AS payload_matches
         FROM public.sales_sync_review
         WHERE household_id = $1
           AND (
             client_op_id = $2
             OR (device_id = $3 AND local_seq = $4)
           )`,
        [
          householdId,
          sale.client_op_id,
          deviceId,
          sale.local_seq,
          payload,
        ],
      );

      // Không được coi hai đơn khác nhau là một.
      if (existing.rows.length !== 1) {
        throw new ConflictException(
          'Dữ liệu chống trùng không nhất quán',
        );
      }

      const previous = existing.rows[0];

      if (
        previous.client_op_id !== sale.client_op_id ||
        previous.device_id !== deviceId ||
        Number(previous.local_seq) !== sale.local_seq ||
        !previous.payload_matches
      ) {
        throw new ConflictException(
          'Đơn đồng bộ trùng mã nhưng khác dữ liệu',
        );
      }

      return {
        review_id: previous.id,
        status: previous.status,
        reason: previous.reason,
        duplicate: true,
      };
    });
  }

  async findExistingReview(
    householdId: string,
    deviceId: string,
    sale: SyncSaleDto,
  ) {
    if (!householdId?.trim() || !deviceId?.trim()) {
      throw new BadRequestException(
        'Thiếu thông tin hộ kinh doanh hoặc thiết bị',
      );
    }

    // Chỉ tra cứu database sandbox trên máy cá nhân.
    let url: URL;

    try {
      url = new URL(process.env.DATABASE_URL ?? '');
    } catch {
      throw new ServiceUnavailableException(
        'DATABASE_URL không hợp lệ',
      );
    }

    if (
      !['postgres:', 'postgresql:'].includes(url.protocol) ||
      !['localhost', '127.0.0.1'].includes(url.hostname) ||
      url.pathname !== '/taxbook_sales_test'
    ) {
      throw new ServiceUnavailableException(
        'Chỉ được tra cứu database sandbox',
      );
    }

    return this.database.transaction(async (client) => {
      const check = await client.query<{ db: string }>(
        'SELECT current_database() AS db',
      );

      if (check.rows[0]?.db !== 'taxbook_sales_test') {
        throw new ServiceUnavailableException(
          'Database thực tế không phải sandbox',
        );
      }

      const result = await client.query<ReviewRow>(
        `SELECT
           id,
           client_op_id::text AS client_op_id,
           device_id,
           local_seq,
           status,
           reason,
           sale_payload = $5::jsonb AS payload_matches
         FROM public.sales_sync_review
         WHERE household_id = $1
           AND (
             client_op_id = $2
             OR (device_id = $3 AND local_seq = $4)
           )`,
        [
          householdId,
          sale.client_op_id,
          deviceId,
          sale.local_seq,
          JSON.stringify(sale),
        ],
      );

      if (result.rows.length === 0) {
        return null;
      }

      if (result.rows.length !== 1) {
        throw new ConflictException(
          'Phát hiện nhiều bản ghi đồng bộ xung đột',
        );
      }

      const existing = result.rows[0];

      if (
        existing.client_op_id !== sale.client_op_id ||
        existing.device_id !== deviceId ||
        Number(existing.local_seq) !== sale.local_seq ||
        !existing.payload_matches
      ) {
        throw new ConflictException(
          'Đơn trùng mã nhưng khác dữ liệu',
        );
      }

      return {
        review_id: existing.id,
        status: existing.status,
        reason: existing.reason,
        duplicate: true,
      };
    });
  }
}
