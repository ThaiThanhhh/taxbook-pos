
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
import type { SyncSaleDto } from './dto/sync-sales.dto';
import { SalesRepository } from './sales.repository';
import { SalesSyncReviewRepository } from './sales-sync-review.repository';
const describeWithDatabase = process.env.DATABASE_URL
  ? describe
  : describe.skip;

describeWithDatabase('Sales vs Review - PostgreSQL Concurrency', () => {
  let database: Database | undefined;
  let sandboxVerified = false;

  const householdId = `cross-table-${randomUUID()}`;
  const deviceId = `device-${randomUUID()}`;

  const sale = {
    client_op_id: randomUUID(),
    local_seq: 1,
    client_created_at: new Date().toISOString(),
    items: [
      {
        product_id: 'test-product',
        qty: 1,
        unit_price_vnd: 90000,
      },
    ],
    payments: [
      {
        method: 'CASH',
        amount_vnd: 90000,
      },
    ],
  } as SyncSaleDto;

  beforeAll(async () => {
    const rawUrl = process.env.DATABASE_URL;

    if (!rawUrl) {
      throw new Error('Thiếu DATABASE_URL');
    }

    const url = new URL(rawUrl);

    if (
      !['postgres:', 'postgresql:'].includes(url.protocol) ||
      !['localhost', '127.0.0.1'].includes(url.hostname) ||
      url.pathname !== '/taxbook_sales_test'
    ) {
      throw new Error('Chỉ được test trên PostgreSQL sandbox');
    }

    database = new Database();

    const result = await database.query<{ db: string }>(
      'SELECT current_database() AS db',
    );

    if (result.rows[0]?.db !== 'taxbook_sales_test') {
      throw new Error('Database thực tế không phải sandbox');
    }

    const tables = await database.query<{
      sales: string | null;
      review: string | null;
    }>(
      `SELECT
         to_regclass('public.sales')::text AS sales,
         to_regclass('public.sales_sync_review')::text AS review`,
    );

    if (!tables.rows[0]?.sales || !tables.rows[0]?.review) {
      throw new Error('Thiếu bảng Sales hoặc Review');
    }

    sandboxVerified = true;
  });

  afterAll(async () => {
    if (!database) return;

    try {
      if (sandboxVerified) {
        // Chỉ dọn dữ liệu thử nghiệm do test tạo.
        await database.transaction(async (client) => {
          const db = await client.query<{ db: string }>(
            'SELECT current_database() AS db',
          );

          if (db.rows[0]?.db !== 'taxbook_sales_test') {
            throw new Error('Không được dọn dữ liệu ngoài sandbox');
          }

          const sales = await client.query<{ id: string }>(
            `SELECT id FROM public.sales
             WHERE household_id = $1
               AND client_op_id = $2`,
            [householdId, sale.client_op_id],
          );

          for (const row of sales.rows) {
            await client.query(
              'DELETE FROM public.payments WHERE sale_id = $1',
              [row.id],
            );

            await client.query(
              'DELETE FROM public.sale_items WHERE sale_id = $1',
              [row.id],
            );

            await client.query(
              'DELETE FROM public.sales WHERE id = $1',
              [row.id],
            );
          }

          await client.query(
            `DELETE FROM public.sales_sync_review
             WHERE household_id = $1
               AND client_op_id = $2`,
            [householdId, sale.client_op_id],
          );
        });
      }
    } finally {
      await database.onModuleDestroy();
    }
  });

  it('Hai luồng ghi đồng thời chỉ một luồng thành công', async () => {
    if (!database) {
      throw new Error('Database chưa khởi tạo');
    }

    const salesRepository = new SalesRepository(database);
    const reviewRepository =
      new SalesSyncReviewRepository(database);

    // Hai luồng cố ghi CÙNG một đơn vào hai bảng.
    const [salesResult, reviewResult] = await Promise.allSettled([
      salesRepository.createSale(
        householdId,
        deviceId,
        sale,
        {
          totalVnd: 90000,
          discountVnd: 0,
        },
      ),
      reviewRepository.savePending(
        householdId,
        deviceId,
        sale,
        'CROSS_DAY',
      ),
    ]);

    // Chỉ một luồng được phép hoàn thành.
    expect(
      [salesResult.status, reviewResult.status].sort(),
    ).toEqual(['fulfilled', 'rejected']);

    // Luồng bị chặn phải nhận ConflictException.
    const rejected = [salesResult, reviewResult].find(
      (result) => result.status === 'rejected',
    );

    if (!rejected || rejected.status !== 'rejected') {
      throw new Error('Không tìm thấy yêu cầu bị từ chối');
    }

    expect(rejected.reason).toBeInstanceOf(ConflictException);

    // Kiểm tra dữ liệu thật trong PostgreSQL.
    const counts = await database.query<{
      sales_count: number;
      review_count: number;
    }>(
      `SELECT
         (
           SELECT COUNT(*)::int
           FROM public.sales
           WHERE household_id = $1
             AND client_op_id = $2
         ) AS sales_count,
         (
           SELECT COUNT(*)::int
           FROM public.sales_sync_review
           WHERE household_id = $1
             AND client_op_id = $2
         ) AS review_count`,
      [householdId, sale.client_op_id],
    );

    const { sales_count, review_count } = counts.rows[0];

    // Chỉ được có một bản ghi trên tổng hai bảng.
    expect(sales_count + review_count).toBe(1);

    // Không bao giờ cùng tồn tại ở cả hai bảng.
    expect(sales_count === 1 && review_count === 1).toBe(false);
  }, 20000);
});
