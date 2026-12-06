
import { randomUUID } from 'node:crypto';
import {
  afterAll,
  beforeAll,
  describe,
  expect,
  it,
} from '@jest/globals';
import { ConflictException } from '@nestjs/common';

import { Database } from '../../common/database';
import {
  PaymentMethod,
  type SyncSaleDto,
} from './dto/sync-sales.dto';
import { SalesSyncReviewRepository } from './sales-sync-review.repository';
const describeWithDatabase = process.env.DATABASE_URL
  ? describe
  : describe.skip;

describeWithDatabase('SalesSyncReviewRepository - PostgreSQL Integration', () => {
  let database: Database | undefined;
  let sandboxVerified = false;

  const householdId = `review-test-${randomUUID()}`;
  const deviceId = `device-${randomUUID()}`;

  const sale: SyncSaleDto = {
    client_op_id: randomUUID(),
    local_seq: 1,
    client_created_at: '2026-11-29T16:50:00.000Z',
    items: [
      {
        product_id: 'test-product',
        qty: 1,
        unit_price_vnd: 90000,
      },
    ],
    payments: [
      {
        method: PaymentMethod.CASH,
        amount_vnd: 90000,
      },
    ],
  };

  beforeAll(async () => {
    // Không được sử dụng database chính.
    const rawUrl = process.env.DATABASE_URL;

    if (!rawUrl) {
      throw new Error('Thiếu DATABASE_URL');
    }

    const url = new URL(rawUrl);

    if (
      !['postgresql:', 'postgres:'].includes(url.protocol) ||
      !['127.0.0.1', 'localhost'].includes(url.hostname) ||
      url.pathname !== '/taxbook_sales_test'
    ) {
      throw new Error('Test chỉ được chạy trên sandbox');
    }

    database = new Database();

    const result = await database.query<{ db: string }>(
      'SELECT current_database() AS db',
    );

    if (result.rows[0]?.db !== 'taxbook_sales_test') {
      throw new Error('Kết nối sai database');
    }

    const table = await database.query<{
      name: string | null;
    }>(
      "SELECT to_regclass('public.sales_sync_review')::text AS name",
    );

    if (!table.rows[0]?.name) {
      throw new Error('Chưa có bảng sales_sync_review');
    }

    sandboxVerified = true;
  });

  afterAll(async () => {
    try {
      // Chỉ dọn dữ liệu do bài test này tạo ra.
      if (sandboxVerified && database) {
        await database.query(
          `DELETE FROM public.sales_sync_review
           WHERE household_id = $1
             AND client_op_id = $2`,
          [householdId, sale.client_op_id],
        );
      }
    } finally {
      if (database) {
        await database.onModuleDestroy();
      }
    }
  });

 it('Lưu, chống trùng và phát hiện xung đột trên PostgreSQL', async () => {
    if (!database) {
      throw new Error('Database chưa khởi tạo');
    }

    const repository = new SalesSyncReviewRepository(database);

    // Mỗi lần chạy test sử dụng mã đơn và thiết bị mới.
    const concurrentSale: SyncSaleDto = {
      ...sale,
      client_op_id: randomUUID(),
    };

    const concurrentDeviceId = `device-${randomUUID()}`;

    try {
      // 1. Xác nhận chưa có đơn trước khi thử đồng thời.
      const before = await database.query<{ total: string }>(
        `SELECT COUNT(*)::text AS total
         FROM public.sales_sync_review
         WHERE household_id = $1
           AND (
             client_op_id = $2
             OR (device_id = $3 AND local_seq = $4)
           )`,
        [
          householdId,
          concurrentSale.client_op_id,
          concurrentDeviceId,
          concurrentSale.local_seq,
        ],
      );

      expect(before.rows[0]?.total).toBe('0');

      // 2. Hai yêu cầu đồng thời gửi cùng một đơn.
      const [first, second] = await Promise.all([
        repository.savePending(
          householdId,
          concurrentDeviceId,
          concurrentSale,
          'CROSS_DAY',
        ),
        repository.savePending(
          householdId,
          concurrentDeviceId,
          concurrentSale,
          'CROSS_DAY',
        ),
      ]);

      // Hai yêu cầu phải nhận cùng một review_id.
      expect(first.review_id).toBe(second.review_id);

      // Chính xác một lần tạo mới và một lần nhận diện trùng.
      expect(
        [first.duplicate, second.duplicate].filter(
          (value) => value === false,
        ),
      ).toHaveLength(1);

      expect(
        [first.duplicate, second.duplicate].filter(
          (value) => value === true,
        ),
      ).toHaveLength(1);

      expect(first.status).toBe('PENDING_REVIEW');
      expect(second.status).toBe('PENDING_REVIEW');

      expect(first.reason).toBe('CROSS_DAY');
      expect(second.reason).toBe('CROSS_DAY');

      // 3. Flutter gửi lại đơn đang chờ đối soát.
      const found = await repository.findExistingReview(
        householdId,
        concurrentDeviceId,
        concurrentSale,
      );

      expect(found).toEqual({
        review_id: first.review_id,
        status: 'PENDING_REVIEW',
        reason: 'CROSS_DAY',
        duplicate: true,
      });

      // 4. Đơn chưa từng được lưu phải trả về null.
      const notFound = await repository.findExistingReview(
        householdId,
        concurrentDeviceId,
        {
          ...concurrentSale,
          client_op_id: randomUUID(),
          local_seq: concurrentSale.local_seq + 1,
        },
      );

      expect(notFound).toBeNull();

      // 5. Cùng mã đơn nhưng nội dung khác phải bị từ chối.
      await expect(
        repository.findExistingReview(
          householdId,
          concurrentDeviceId,
          {
            ...concurrentSale,
            discount_vnd: 1000,
          },
        ),
      ).rejects.toThrow(ConflictException);
      // 3. Cùng mã đơn nhưng payload thay đổi: phải từ chối.
      await expect(
        repository.savePending(
          householdId,
          concurrentDeviceId,
          {
            ...concurrentSale,
            discount_vnd: 1000,
          },
          'CROSS_DAY',
        ),
      ).rejects.toThrow(ConflictException);

      // 4. PostgreSQL chỉ được lưu một bản ghi.
      const count = await database.query<{ total: string }>(
        `SELECT COUNT(*)::text AS total
         FROM public.sales_sync_review
         WHERE household_id = $1
           AND client_op_id = $2`,
        [householdId, concurrentSale.client_op_id],
      );

      expect(count.rows[0]?.total).toBe('1');
    } finally {
      // Chỉ xóa bản ghi do chính bài test này tạo.
      await database.query(
        `DELETE FROM public.sales_sync_review
         WHERE household_id = $1
           AND client_op_id = $2`,
        [householdId, concurrentSale.client_op_id],
      );
    }
  }, 20000);
});
