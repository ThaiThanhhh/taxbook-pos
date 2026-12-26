import { assertNoSyncIdentity, lockAndCheckCrossTable, lockSalesSyncHousehold } from './sales-cross-table.guard';
import {
  BadRequestException,
  ConflictException,
  Injectable,
  ServiceUnavailableException,
} from '@nestjs/common';

import { isUUID } from 'class-validator';
import { Database, type SqlClient } from '../../common/database';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import { prepareVersionedRevenue, salesRequestFingerprint, validateSalesContract } from './sales-versioned-contract';

export type SyncReviewReason =
  | 'CROSS_DAY'
  | 'FUTURE_TIME'
  | 'INVALID_TIME'
  | 'CLOSED_PERIOD'
  | 'SECTOR_POSTING_UNSUPPORTED'
  | 'SECTOR_SNAPSHOT_UNVERIFIED';

function reviewPayload(sale: SyncSaleDto): string {
  return JSON.stringify(sale.posting_version === 1 ? { ...sale, posting_version: undefined } : sale);
}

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

  /**
   * Internal preflight for one explicitly selected review. The caller owns the
   * transaction. No accept, status transition or posting is performed here.
   */
  async prepareVersionedRetry(
    client: SqlClient,
    householdId: string,
    reviewId: string,
    expectedFingerprint: string,
  ) {
    if (!householdId.trim() || !isUUID(reviewId) || !/^[0-9a-f]{64}$/.test(expectedFingerprint)) {
      throw new BadRequestException('Household, review ID and request fingerprint are required');
    }
    await lockSalesSyncHousehold(client, householdId);
    const result = await client.query<{
      device_id: string;
      client_op_id: string;
      local_seq: number;
      status: string;
      posting_version: number | null;
      request_fingerprint: string | null;
      sale_payload: SyncSaleDto;
    }>(
      `SELECT device_id, client_op_id, local_seq, status, posting_version,
              request_fingerprint, sale_payload
       FROM public.sales_sync_review
       WHERE household_id = $1 AND id = $2
       FOR UPDATE`,
      [householdId, reviewId],
    );
    const review = result.rows[0];
    if (!review) return null;

    const sale = review.sale_payload;
    if (review.status !== 'PENDING_REVIEW' || review.posting_version !== 2 ||
        review.request_fingerprint !== expectedFingerprint ||
        (salesRequestFingerprint(sale) !== expectedFingerprint &&
          salesRequestFingerprint(sale, true) !== expectedFingerprint) ||
        review.client_op_id !== sale.client_op_id.toLowerCase() ||
        review.local_seq !== sale.local_seq) {
      throw new ConflictException('Review is no longer a matching pending version 2 request');
    }
    validateSalesContract(sale);
    await assertNoSyncIdentity(
      client, householdId, review.device_id, review.client_op_id, review.local_seq, 'sales',
    );
    const projection = await prepareVersionedRevenue(client, householdId, sale);
    if (!projection) return { kind: 'SNAPSHOT_UNVERIFIED' as const };

    // The original stored payload and fingerprint are left untouched. Any future
    // acceptance must recheck business date and Ledger capability under this lock.
    return {
      kind: 'READY_FOR_POSTING_CHECKS' as const,
      reviewId,
      householdId,
      deviceId: review.device_id,
      requestFingerprint: expectedFingerprint,
      sale,
      projection,
    };
  }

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

    validateSalesContract(sale);
    const payload = reviewPayload(sale);
    const fingerprint = salesRequestFingerprint(sale);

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


      const projection = fingerprint && reason === 'SECTOR_POSTING_UNSUPPORTED'
        ? await prepareVersionedRevenue(client, householdId, sale) : null;
      const reviewReason = fingerprint && reason === 'SECTOR_POSTING_UNSUPPORTED'
        ? projection ? 'SECTOR_POSTING_UNSUPPORTED' : 'SECTOR_SNAPSHOT_UNVERIFIED'
        : reason;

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
           reason,
           posting_version,
           request_fingerprint,
           revenue_projection
         )
         VALUES ($1, $2, $3, $4, $5::jsonb, $6, $7, $8, $9::jsonb)
         ON CONFLICT DO NOTHING
         RETURNING id, status, reason`,
        [
          householdId,
          sale.client_op_id,
          deviceId,
          sale.local_seq,
          payload,
          reviewReason,
          fingerprint ? 2 : null,
          fingerprint,
          projection ? JSON.stringify(projection) : null,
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
           ((request_fingerprint IS NOT DISTINCT FROM $6::text OR request_fingerprint = $7::text)
            AND ($6::text IS NOT NULL OR sale_payload = $5::jsonb)) AS payload_matches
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
          fingerprint,
          salesRequestFingerprint(sale, true),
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
        previous.client_op_id !== (fingerprint ? sale.client_op_id.toLowerCase() : sale.client_op_id) ||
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

    const fingerprint = salesRequestFingerprint(sale);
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
           ((request_fingerprint IS NOT DISTINCT FROM $6::text OR request_fingerprint = $7::text)
            AND ($6::text IS NOT NULL OR sale_payload = $5::jsonb)) AS payload_matches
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
          reviewPayload(sale),
          fingerprint,
          salesRequestFingerprint(sale, true),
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
        existing.client_op_id !== (fingerprint ? sale.client_op_id.toLowerCase() : sale.client_op_id) ||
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
