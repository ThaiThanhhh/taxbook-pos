
import 'reflect-metadata';

import { randomUUID } from 'node:crypto';

import {
  afterAll,
  beforeAll,
  describe,
  expect,
  it,
} from '@jest/globals';

import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { sign } from 'jsonwebtoken';

import { Database } from '../../common/database';
import { LedgerAuthGuard } from '../../common/http';

import { LedgerService } from '../ledger/ledger.service';

import { SalesSyncController } from './sales-sync.controller';
import { SalesService } from './sales.service';
import { SalesRepository } from './sales.repository';
import { SalesPostingService } from './sales-posting.service';
import { SalesLedgerAdapter } from './sales-ledger.adapter';
import { SalesAccountingContextService } from './sales-accounting-context.service';
import { SalesOfflineRoutingService } from './sales-offline-routing.service';
import { SalesSyncReviewRepository } from './sales-sync-review.repository';

const describeWithDatabase = process.env.DATABASE_URL
  ? describe
  : describe.skip;

describeWithDatabase(
  'Sales Sync API - PostgreSQL Integration',
  () => {
    let database: Database | undefined;
    let app: INestApplication | undefined;
    let baseUrl: string;

    let fixtureCreated = false;

    const householdId = randomUUID();
    const deviceId = `integration-${randomUUID()}`;
    const periodId = randomUUID();
    const paramId = randomUUID();

    const previousSecret = process.env.JWT_SECRET;

    const secret =
      'sales-integration-test-secret-at-least-32-characters';

    function makeSale(
      localSeq: number,
      createdAt: string,
    ) {
      return {
        client_op_id: randomUUID(),
        local_seq: localSeq,
        client_created_at: createdAt,

        items: [
          {
            product_id: 'test-product',
            qty: 2,
            unit_price_vnd: 45000,
          },
        ],

        discount_vnd: 0,

        payments: [
          {
            method: 'CASH',
            amount_vnd: 90000,
          },
        ],
      };
    }

    function token() {
      return sign(
        {
          household_id: householdId,
          role: 'OWNER',
        },
        secret,
        {
          algorithm: 'HS256',
          issuer:
            process.env.JWT_ISSUER ?? 'taxbook-pos',
          audience:
            process.env.JWT_AUDIENCE ??
            'taxbook-pos-api',
          expiresIn: '5m',
        },
      );
    }

    async function post(sales: unknown[]) {
      return fetch(
        `${baseUrl}/api/v1/sync/sales`,
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${token()}`,
          },
          body: JSON.stringify({
            device_id: deviceId,
            sales,
          }),
        },
      );
    }

    beforeAll(async () => {
      // 1. Kiểm tra database sandbox.
      const rawUrl = process.env.DATABASE_URL;

      if (!rawUrl) {
        throw new Error('Thiếu DATABASE_URL');
      }

      const url = new URL(rawUrl);

      if (
        !['postgres:', 'postgresql:'].includes(
          url.protocol,
        ) ||
        !['localhost', '127.0.0.1'].includes(
          url.hostname,
        ) ||
        url.pathname !== '/taxbook_sales_test'
      ) {
        throw new Error(
          'Integration Test chỉ được chạy trên sandbox',
        );
      }

      database = new Database();

      const check = await database.query<{
        db: string;
      }>(
        'SELECT current_database() AS db',
      );

      if (
        check.rows[0]?.db !== 'taxbook_sales_test'
      ) {
        throw new Error(
          'Database thực tế không phải sandbox',
        );
      }

      // 2. Tạo cấu hình riêng cho hộ kiểm thử.
      await database.query(
        `INSERT INTO public.sales_accounting_config (
           household_id,
           sector_code,
           time_zone
         )
         VALUES ($1, $2, $3)`,
        [
          householdId,
          'GOODS_DISTRIBUTION',
          'Asia/Ho_Chi_Minh',
        ],
      );

      fixtureCreated = true;

      process.env.JWT_SECRET = secret;

      // 3. Khởi tạo các service thật.
      const moduleRef =
        await Test.createTestingModule({
          controllers: [SalesSyncController],

          providers: [
            {
              provide: Database,
              useValue: database,
            },

            LedgerAuthGuard,
            LedgerService,
            SalesService,
            SalesRepository,
            SalesPostingService,
            SalesLedgerAdapter,
            SalesAccountingContextService,
            SalesOfflineRoutingService,
            SalesSyncReviewRepository,
          ],
        }).compile();

      app = moduleRef.createNestApplication();

      app.setGlobalPrefix('api/v1');

      await app.listen(0, '127.0.0.1');

      baseUrl = await app.getUrl();
    }, 20000);

    // Kiểm tra trạng thái thực tế trong PostgreSQL.
    async function expectDatabaseState(
      expectedReviews: number,
      clientOpId: string,
    ) {
      if (!database) {
        throw new Error('Database chưa khởi tạo');
      }

      const reviews = await database.query<{
        total: number;
      }>(
        `SELECT COUNT(*)::int AS total
         FROM public.sales_sync_review
         WHERE household_id = $1
           AND client_op_id = $2`,
        [householdId, clientOpId],
      );

      expect(reviews.rows[0]?.total).toBe(
        expectedReviews,
      );

      const sales = await database.query<{
        total: number;
      }>(
        `SELECT COUNT(*)::int AS total
         FROM public.sales
         WHERE household_id = $1`,
        [householdId],
      );

      expect(sales.rows[0]?.total).toBe(0);

      const ledger = await database.query<{
        total: number;
      }>(
        `SELECT COUNT(*)::int AS total
         FROM public.ledger_entry
         WHERE household_id = $1`,
        [householdId],
      );

      expect(ledger.rows[0]?.total).toBe(0);
    }

    it(
      'Đơn khác ngày được lưu Review và chống trùng',
      async () => {
        // Tạo đơn cách thời điểm hiện tại 48 giờ.
        const sale = makeSale(
          1,
          new Date(
            Date.now() - 48 * 60 * 60 * 1000,
          ).toISOString(),
        );

        const firstResponse = await post([sale]);

        expect(firstResponse.status).toBe(200);

        const firstBody = await firstResponse.json();

        expect(firstBody.results[0]).toMatchObject({
          client_op_id: sale.client_op_id,
          status: 'PENDING_REVIEW',
          reason: 'CROSS_DAY',
          duplicate: false,
        });

        const reviewId =
          firstBody.results[0].review_id;

        expect(reviewId).toBeTruthy();

        await expectDatabaseState(
          1,
          sale.client_op_id,
        );

        // Gửi lại đúng đơn hàng.
        const secondResponse = await post([sale]);

        expect(secondResponse.status).toBe(200);

        const secondBody =
          await secondResponse.json();

        expect(secondBody.results[0]).toMatchObject({
          review_id: reviewId,
          status: 'PENDING_REVIEW',
          reason: 'CROSS_DAY',
          duplicate: true,
        });

        // Cùng mã nhưng thay đổi dữ liệu đơn.
        // Tổng thanh toán vẫn hợp lệ để kiểm tra
        // đúng lỗi chống trùng.
        const changedSale = {
          ...sale,
          items: [
            {
              product_id: 'test-product',
              qty: 2,
              unit_price_vnd: 50000,
            },
          ],
          payments: [
            {
              method: 'CASH',
              amount_vnd: 100000,
            },
          ],
        };

        const conflictResponse = await post([
          changedSale,
        ]);

        expect(conflictResponse.status).toBe(200);

        const conflictBody =
          await conflictResponse.json();

        expect(conflictBody.results[0]).toMatchObject({
          status: 'REJECTED',
          error: {
            error: {
              code: 'CONFLICT',
            },
          },
        });

        // Sau ba request vẫn chỉ có một Review.
        // Không có Sales và không có Ledger.
        await expectDatabaseState(
          1,
          sale.client_op_id,
        );
      },
      20000,
    );

    it(
      'Đơn tương lai phải chờ đối soát và không ghi Ledger',
      async () => {
        const sale = makeSale(
          2,
          new Date(
            Date.now() + 48 * 60 * 60 * 1000,
          ).toISOString(),
        );

        const response = await post([sale]);

        expect(response.status).toBe(200);

        const body = await response.json();

        expect(body.results[0]).toMatchObject({
          client_op_id: sale.client_op_id,
          status: 'PENDING_REVIEW',
          reason: 'FUTURE_TIME',
          duplicate: false,
        });

        await expectDatabaseState(
          1,
          sale.client_op_id,
        );
      },
      20000,
    );

it(
  'Kỳ CONFIRMED phải rollback Sales và chuyển sang CLOSED_PERIOD',
  async () => {
    if (!database) {
      throw new Error('Database chưa khởi tạo');
    }

    // Tạo khoảng thời gian bao phủ ngày hiện tại.
    const startDate = new Date(
      Date.now() - 48 * 60 * 60 * 1000,
    ).toISOString().slice(0, 10);

    const endDate = new Date(
      Date.now() + 48 * 60 * 60 * 1000,
    ).toISOString().slice(0, 10);

    // Tạo kỳ kế toán đã khóa trên sandbox.
    await database.transaction(async (client) => {
      const check = await client.query<{ db: string }>(
        'SELECT current_database() AS db',
      );

      if (check.rows[0]?.db !== 'taxbook_sales_test') {
        throw new Error('Không được ghi ngoài sandbox');
      }

      // Khóa theo household giống cơ chế của Ledger.
      await client.query(
        `INSERT INTO ledger_household_lock (household_id)
         VALUES ($1)
         ON CONFLICT DO NOTHING`,
        [householdId],
      );

      await client.query(
        `SELECT household_id
         FROM ledger_household_lock
         WHERE household_id = $1
         FOR UPDATE`,
        [householdId],
      );

      // Tạo bộ tham số thuế chỉ dùng cho kiểm thử.
      await client.query(
        `INSERT INTO public.tax_param_set (
           id,
           version,
           effective_from,
           status,
           approved_by,
           payload
         )
         VALUES (
           $1, $2, $3,
           'APPROVED',
           'test-reviewer',
           '{}'::jsonb
         )`,
        [
          paramId,
          `sales-test-${paramId}`,
          startDate,
        ],
      );

      // Tạo kỳ kế toán CONFIRMED.
      await client.query(
        `INSERT INTO public.tax_period (
           id,
           household_id,
           label,
           start_date,
           end_date,
           status,
           param_set_id,
           vat_vnd,
           pit_vnd
         )
         VALUES (
           $1, $2, $3, $4, $5,
           'CONFIRMED',
           $6, 0, 0
         )`,
        [
          periodId,
          householdId,
          `sales-period-${periodId}`,
          startDate,
          endDate,
          paramId,
        ],
      );
    });

    // Tạo đơn cùng ngày để đi vào luồng ghi Ledger.
    const sale = makeSale(
      3,
      new Date().toISOString(),
    );

    const response = await post([sale]);

    expect(response.status).toBe(200);

    const body = await response.json();

    expect(body.results).toHaveLength(1);

    expect(body.results[0]).toMatchObject({
      client_op_id: sale.client_op_id,
      status: 'PENDING_REVIEW',
      reason: 'CLOSED_PERIOD',
      duplicate: false,
    });

    const reviewId = body.results[0].review_id;

    expect(reviewId).toBeTruthy();

    // Kiểm tra không có Sales hoặc Ledger được lưu.
    await expectDatabaseState(
      1,
      sale.client_op_id,
    );

    // Xác nhận lý do đối soát trong PostgreSQL thật.
    const review = await database.query(
      `SELECT id, status, reason
       FROM public.sales_sync_review
       WHERE household_id = $1
         AND client_op_id = $2`,
      [householdId, sale.client_op_id],
    );

    expect(review.rows).toHaveLength(1);

    expect(review.rows[0]).toMatchObject({
      id: reviewId,
      status: 'PENDING_REVIEW',
      reason: 'CLOSED_PERIOD',
    });

    // Gửi lại đơn để kiểm tra chống trùng.
    const retryResponse = await post([sale]);

    expect(retryResponse.status).toBe(200);

    const retryBody = await retryResponse.json();

    expect(retryBody.results[0]).toMatchObject({
      review_id: reviewId,
      status: 'PENDING_REVIEW',
      reason: 'CLOSED_PERIOD',
      duplicate: true,
    });

    await expectDatabaseState(
      1,
      sale.client_op_id,
    );
  },
  20000,
);

    afterAll(async () => {
      try {
        if (database && fixtureCreated) {
          await database.transaction(
            async (client) => {
              const check = await client.query<{
                db: string;
              }>(
                'SELECT current_database() AS db',
              );

              if (
                check.rows[0]?.db !==
                'taxbook_sales_test'
              ) {
                throw new Error(
                  'Không được dọn dữ liệu ngoài sandbox',
                );
              }

              // Chỉ dọn dữ liệu của household
              // ngẫu nhiên do file test này tạo.
              await client.query(
                `DELETE FROM public.ledger_entry
                 WHERE household_id = $1`,
                [householdId],
              );

              await client.query(
                `DELETE FROM public.payments
                 WHERE sale_id IN (
                   SELECT id FROM public.sales
                   WHERE household_id = $1
                 )`,
                [householdId],
              );

              await client.query(
                `DELETE FROM public.sale_items
                 WHERE sale_id IN (
                   SELECT id FROM public.sales
                   WHERE household_id = $1
                 )`,
                [householdId],
              );

              await client.query(
                `DELETE FROM public.sales
                 WHERE household_id = $1`,
                [householdId],
              );

              await client.query(
                `DELETE FROM public.sales_sync_review
                 WHERE household_id = $1`,
                [householdId],
              );

// Xóa kỳ kế toán do bài test tạo.
await client.query(
  `DELETE FROM public.tax_period
   WHERE household_id = $1
     AND id = $2`,
  [householdId, periodId],
);

// Xóa bộ tham số thuế kiểm thử.
await client.query(
  `DELETE FROM public.tax_param_set
   WHERE id = $1`,
  [paramId],
);

// Dọn bản ghi khóa của household kiểm thử.
await client.query(
  `DELETE FROM public.ledger_household_lock
   WHERE household_id = $1`,
  [householdId],
);

              await client.query(
                `DELETE FROM public.sales_accounting_config
                 WHERE household_id = $1`,
                [householdId],
              );
            },
          );
        }
      } finally {
        try {
          if (app) {
            await app.close();
          } else if (database) {
            await database.onModuleDestroy();
          }
        } finally {
          if (previousSecret === undefined) {
            delete process.env.JWT_SECRET;
          } else {
            process.env.JWT_SECRET =
              previousSecret;
          }
        }
      }
    }, 20000);
  },
);
