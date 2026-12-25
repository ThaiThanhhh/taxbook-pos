import { InvoiceOutboxRepository } from '../invoice/invoice-outbox.repository';
import 'reflect-metadata';
import { InventoryRepository } from '../catalog/inventory.repository';
import { InventoryController } from '../catalog/inventory.controller';
import { InventoryService } from '../catalog/inventory.service';
import { ProductController } from '../catalog/product.controller';
import { ProductRepository } from '../catalog/product.repository';
import { ProductService } from '../catalog/product.service';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { salesRequestFingerprint } from './sales-versioned-contract';
import type { SyncSaleDto } from './dto/sync-sales.dto';

import {
  afterAll,
  beforeAll,
  describe,
  expect,
  it,
  jest,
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
    const acceptedHouseholdId = randomUUID();
    const reviewProductId = randomUUID();
const acceptedProductId = randomUUID();
    const deviceId = `integration-${randomUUID()}`;
    const periodId = randomUUID();
    const paramId = randomUUID();

    const previousSecret = process.env.JWT_SECRET;

    const secret =
      'sales-integration-test-secret-at-least-32-characters';

    function makeSale(
  localSeq: number,
  createdAt: string,
  productId = reviewProductId,
) {
      return {
        client_op_id: randomUUID(),
        local_seq: localSeq,
        client_created_at: createdAt,

        items: [
          {
            product_id: productId,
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

    function token(targetHouseholdId = householdId) {
      return sign(
        {
          household_id: targetHouseholdId,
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

    async function post(
  sales: unknown[],
  targetHouseholdId = householdId,
) {
  return fetch(
    `${baseUrl}/api/v1/sync/sales`,
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${token(targetHouseholdId)}`,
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
      // Tạo sản phẩm riêng cho hai household kiểm thử.
await database.transaction(async (client) => {
  await client.query(
    `INSERT INTO public.products (
       id, household_id, name, unit,
       price_vnd, sector_code
     )
     VALUES
       ($1, $2, 'Review Product', 'Cai',
        45000, 'GOODS_DISTRIBUTION'),
       ($3, $4, 'Accepted Product', 'Cai',
        45000, 'GOODS_DISTRIBUTION')`,
    [
      reviewProductId,
      householdId,
      acceptedProductId,
      acceptedHouseholdId,
    ],
  );

  const inventory = new InventoryRepository(database!);

  await inventory.stockIn(
    householdId,
    reviewProductId,
    100,
    randomUUID(),
    client,
  );

  await inventory.stockIn(
    acceptedHouseholdId,
    acceptedProductId,
    100,
    randomUUID(),
    client,
  );
});

      process.env.JWT_SECRET = secret;

      // 3. Khởi tạo các service thật.
      const moduleRef =
        await Test.createTestingModule({
          controllers: [SalesSyncController, ProductController, InventoryController],

          providers: [
            {
              provide: Database,
              useValue: database,
            },

            LedgerAuthGuard,
            ProductRepository,
            ProductService,
            InventoryService,
            LedgerService,
            SalesService,
            SalesRepository,
            SalesPostingService,
            InvoiceOutboxRepository,
InventoryRepository,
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
      const outbox = await database.query<{
  total: number;
}>(
  `SELECT COUNT(*)::int AS total
   FROM public.invoice_outbox
   WHERE household_id = $1`,
  [householdId],
);

expect(outbox.rows[0]?.total).toBe(0);
    }

    it('keeps v2 in review with a verified allocation and stable concurrent replay', async () => {
      const serviceProduct = randomUUID();
      await database!.query(
        `INSERT INTO public.products (id, household_id, name, unit, price_vnd, sector_code)
         VALUES ($1, $2, 'Service', 'item', 10, 'SERVICE')`,
        [serviceProduct, householdId],
      );
      const sale = {
        ...makeSale(80001, new Date().toISOString()),
        posting_version: 2,
        discount_vnd: 1,
        items: [reviewProductId, serviceProduct].map((product_id) => ({
          product_id, product_version: 1, qty: 1, unit_price_vnd: 10,
        })),
        payments: [{ method: 'CASH', amount_vnd: 19 }],
      };
      const [first, second] = await Promise.all([post([sale]), post([sale])]);
      expect(first.status).toBe(200);
      expect(second.status).toBe(200);
      const results = await Promise.all([first.json(), second.json()]);
      const rows = results.map((response) => response.results[0]);
      expect(rows.map((row) => row.duplicate).sort()).toEqual([false, true]);
      expect(rows[0].review_id).toBe(rows[1].review_id);
      expect(rows[0]).toMatchObject({
        status: 'PENDING_REVIEW', reason: 'SECTOR_POSTING_UNSUPPORTED',
      });
      const saved = await database!.query(
        `SELECT posting_version, request_fingerprint, revenue_projection
         FROM public.sales_sync_review WHERE household_id = $1 AND id = $2`,
        [householdId, rows[0].review_id],
      );
      expect(saved.rows[0]).toMatchObject({
        posting_version: 2,
        request_fingerprint: expect.stringMatching(/^[0-9a-f]{64}$/),
        revenue_projection: {
          order_total_vnd: 19,
          revenue_by_sector: [
            { sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 9 },
            { sector_code: 'SERVICE', amount_vnd: 10 },
          ],
          lines: [
            { sector_code_snapshot: 'GOODS_DISTRIBUTION', product_version_snapshot: 1,
              allocated_discount_vnd: 1, net_revenue_vnd: 9 },
            { sector_code_snapshot: 'SERVICE', product_version_snapshot: 1,
              allocated_discount_vnd: 0, net_revenue_vnd: 10 },
          ],
        },
      });
      await database!.query(
        `UPDATE public.products SET version = 2, sector_code = 'OTHER'
         WHERE household_id = $1 AND id = $2`, [householdId, serviceProduct],
      );
      const replay = await (await post([sale])).json();
      expect(replay.results[0]).toMatchObject({ review_id: rows[0].review_id, duplicate: true });
      const oldRevision = await (await post([{ ...sale, client_op_id: randomUUID(), local_seq: 80002 }])).json();
      expect(oldRevision.results[0]).toMatchObject({ reason: 'SECTOR_POSTING_UNSUPPORTED' });
      const conflict = await (await post([{ ...sale, tmp_number: 'changed' }])).json();
      expect(conflict.results[0]).toMatchObject({ status: 'REJECTED', error: { error: { code: 'CONFLICT' } } });
      const otherHousehold = await (await post([sale], acceptedHouseholdId)).json();
      expect(otherHousehold.results[0]).toMatchObject({
        status: 'PENDING_REVIEW', reason: 'SECTOR_SNAPSHOT_UNVERIFIED', duplicate: false,
      });
      expect(otherHousehold.results[0].review_id).not.toBe(rows[0].review_id);
      const absent = await (await post([{
        ...sale, client_op_id: randomUUID(), local_seq: 80003,
        items: [{ ...sale.items[0], product_version: 99 }, sale.items[1]],
      }])).json();
      expect(absent.results[0]).toMatchObject({ reason: 'SECTOR_SNAPSHOT_UNVERIFIED' });
      const invalidShape = await (await post([{
        ...sale, client_op_id: randomUUID(), local_seq: 80004,
        items: [{ product_id: reviewProductId, qty: 2, unit_price_vnd: 10 }],
      }])).json();
      expect(invalidShape.results[0]).toMatchObject({
        status: 'REJECTED', error: { error: { code: 'VALIDATION_FAILED' } },
      });
      expect((await post([{ ...sale, items: [{ ...sale.items[0], sector_code: 'SERVICE' }] }])).status)
        .toBe(400);
      await expectDatabaseState(1, sale.client_op_id);
      const effects = await database!.query(
        `SELECT
           (SELECT count(*)::int FROM public.payments p JOIN public.sales s ON s.id = p.sale_id
            WHERE s.household_id = $1) AS payments,
           (SELECT count(*)::int FROM public.inventory_movements WHERE household_id = $1) AS movements`,
        [householdId],
      );
      expect(effects.rows[0]).toEqual({ payments: 0, movements: 1 });
    });

    it('preflights one pending review under its household lock without accepting or changing it', async () => {
      const sale = {
        ...makeSale(81001, new Date().toISOString()),
        posting_version: 2 as const,
        items: [{ product_id: reviewProductId, product_version: 1, qty: 2, unit_price_vnd: 45000 }],
      } as SyncSaleDto;
      const response = await (await post([sale])).json();
      const reviewId: string = response.results[0].review_id;
      const fingerprint = salesRequestFingerprint(sale)!;
      const repository = app!.get(SalesSyncReviewRepository);
      const inspect = (household: string, hash: string) => database!.transaction((client) =>
        repository.prepareVersionedRetry(client, household, reviewId, hash));
      const getStored = () => database!.query(
        `SELECT status, sale_payload, request_fingerprint, revenue_projection
         FROM public.sales_sync_review WHERE household_id = $1 AND id = $2`,
        [householdId, reviewId],
      );
      const before = await getStored();
      const [a, b] = await Promise.all([inspect(householdId, fingerprint), inspect(householdId, fingerprint)]);
      expect(a).toEqual(b);
      expect(a).toMatchObject({
        kind: 'READY_FOR_POSTING_CHECKS', reviewId, householdId,
        requestFingerprint: fingerprint, sale,
        projection: { order_total_vnd: 90000 },
      });
      expect(await inspect(acceptedHouseholdId, fingerprint)).toBeNull();
      await expect(inspect(householdId, '0'.repeat(64))).rejects.toThrow('matching pending');

      const legacy = {
        ...sale, posting_version: undefined,
        items: sale.items.map(({ product_version: _revision, ...item }) => item),
      };
      const downgrade = await (await post([legacy])).json();
      expect(downgrade.results[0]).toMatchObject({
        status: 'REJECTED', error: { error: { code: 'CONFLICT' } },
      });
      const missingSale = {
        ...sale, client_op_id: randomUUID(), local_seq: 81002,
        items: [{ ...sale.items[0], product_version: 99 }],
      };
      const missing = await (await post([missingSale])).json();
      await expect(database!.transaction((client) => repository.prepareVersionedRetry(
        client, householdId, missing.results[0].review_id, salesRequestFingerprint(missingSale)!,
      ))).resolves.toEqual({ kind: 'SNAPSHOT_UNVERIFIED' });

      // Exercise the acceptance collision check in a fixture rolled back on failure.
      await expect(database!.transaction(async (client) => {
        await client.query(
          `INSERT INTO public.sales (household_id, device_id, client_op_id, local_seq,
             total_vnd, client_created_at) VALUES ($1, $2, $3, $4, 90000, $5)`,
          [householdId, deviceId, sale.client_op_id, sale.local_seq, sale.client_created_at],
        );
        return repository.prepareVersionedRetry(client, householdId, reviewId, fingerprint);
      })).rejects.toMatchObject({ status: 409 });
      expect((await getStored()).rows).toEqual(before.rows);
      await expectDatabaseState(1, sale.client_op_id);
    });

    it('replays a stored v2 acceptance before Catalog lookup and rejects changed content', async () => {
      const productId = randomUUID();
      await database!.query(
        `INSERT INTO public.products (id, household_id, name, unit, price_vnd, sector_code)
         VALUES ($1, $2, 'Replay product', 'item', 45000, 'SERVICE')`,
        [productId, householdId],
      );
      const sale = {
        ...makeSale(80006, new Date().toISOString(), productId),
        posting_version: 2,
        items: [{ product_id: productId, product_version: 1, qty: 2, unit_price_vnd: 45000 }],
      } as SyncSaleDto;
      const accepted = await database!.query<{ id: string }>(
        `INSERT INTO public.sales (household_id, device_id, client_op_id, local_seq,
           total_vnd, client_created_at, posting_version, request_fingerprint)
         VALUES ($1, $2, $3, $4, 90000, $5, 2, $6) RETURNING id`,
        [householdId, deviceId, sale.client_op_id, sale.local_seq,
          sale.client_created_at, salesRequestFingerprint(sale)],
      );
      try {
        await database!.query(
          `UPDATE public.products SET version = 2, sector_code = 'OTHER'
           WHERE household_id = $1 AND id = $2`, [householdId, productId],
        );
        const replay = await (await post([sale])).json();
        expect(replay.results[0]).toMatchObject({
          sale_id: accepted.rows[0].id, status: 'SYNCED', duplicate: true,
        });
        const changed = await (await post([{ ...sale, tmp_number: 'changed' }])).json();
        expect(changed.results[0]).toMatchObject({
          status: 'REJECTED', error: { error: { code: 'CONFLICT' } },
        });
      } finally {
        await database!.query('DELETE FROM public.sales WHERE household_id = $1 AND id = $2',
          [householdId, accepted.rows[0].id]);
      }
    });

    it('replays migration 017 and prevents mutation of persisted snapshots', async () => {
      await database!.query(await readFile('migrations/017_sales_versioned_snapshots.sql', 'utf8'));
      const rollback = new Error('Rollback snapshot test fixture');
      await expect(database!.transaction(async (client) => {
        const sale = await client.query<{ id: string }>(
          `INSERT INTO public.sales (household_id, device_id, client_op_id, local_seq,
             total_vnd, client_created_at, posting_version, request_fingerprint)
           VALUES ($1, $2, $3, 80007, 9, now(), 2, repeat('a', 64)) RETURNING id`,
          [householdId, deviceId, randomUUID()],
        );
        const saleId = sale.rows[0].id;
        await client.query(
          `INSERT INTO public.sale_items (sale_id, line_no, product_id, qty, unit_price_vnd,
             sector_code_snapshot, product_version_snapshot, allocated_discount_vnd, net_revenue_vnd)
           VALUES ($1, 1, $2, 1, 10, 'GOODS_DISTRIBUTION', 1, 1, 9)`,
          [saleId, reviewProductId],
        );
        for (const sql of [
          "UPDATE public.sale_items SET sector_code_snapshot = 'OTHER' WHERE sale_id = $1",
          'DELETE FROM public.sale_items WHERE sale_id = $1',
          "UPDATE public.sales SET request_fingerprint = repeat('b', 64) WHERE id = $1",
        ]) {
          await client.query('SAVEPOINT snapshot_mutation');
          await expect(client.query(sql, [saleId])).rejects.toThrow(/immutable/i);
          await client.query('ROLLBACK TO SAVEPOINT snapshot_mutation');
          await client.query('RELEASE SAVEPOINT snapshot_mutation');
        }
        throw rollback;
      })).rejects.toBe(rollback);
    });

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
              product_id: sale.items[0].product_id,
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

      // Dùng bản nháp chỉ để thỏa mãn khóa ngoại của kỳ. Không tạo APPROVED
      // test data: tham số đã duyệt là bất biến và không được dọn sau test.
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
           'DRAFT_UNVERIFIED',
           NULL,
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
it(
  'Đơn hợp lệ tự động tạo Outbox và không tạo trùng',
  async () => {
    if (!database) {
      throw new Error('Database chưa khởi tạo');
    }

    // Tạo cấu hình kế toán cho household kiểm thử.
    await database.query(
      `INSERT INTO public.sales_accounting_config (
         household_id,
         sector_code,
         time_zone
       )
       VALUES ($1, $2, $3)
ON CONFLICT (household_id) DO NOTHING`,
      [
        acceptedHouseholdId,
        'GOODS_DISTRIBUTION',
        'Asia/Ho_Chi_Minh',
      ],
    );

    // Tạo đơn hàng hợp lệ.
    const sale = makeSale(
  4,
  new Date().toISOString(),
  acceptedProductId,
);

    const response = await post(
      [sale],
      acceptedHouseholdId,
    );

    expect(response.status).toBe(200);

    const body = await response.json();

    expect(body.results[0]).toMatchObject({
      status: 'SYNCED',
      duplicate: false,
    });

    const saleId = body.results[0].sale_id;

    expect(saleId).toBeTruthy();

    // Kiểm tra Invoice Outbox được tạo tự động.
    const outbox = await database.query(
      `SELECT id, invoice_id, status, amount_vnd::text
       FROM public.invoice_outbox
       WHERE household_id = $1
         AND sale_id = $2`,
      [acceptedHouseholdId, saleId],
    );

    expect(outbox.rows).toHaveLength(1);

    expect(outbox.rows[0]).toMatchObject({
      status: 'PENDING',
      amount_vnd: '90000',
    });

    // Gửi lại đơn để kiểm tra chống trùng.
    const retryResponse = await post(
      [sale],
      acceptedHouseholdId,
    );

    expect(retryResponse.status).toBe(200);

    const retryBody = await retryResponse.json();

    expect(retryBody.results[0]).toMatchObject({
      sale_id: saleId,
      status: 'SYNCED',
      duplicate: true,
    });

    // Kiểm tra không tạo thêm Invoice Outbox.
    const retryOutbox = await database.query(
      `SELECT id, invoice_id
       FROM public.invoice_outbox
       WHERE household_id = $1
         AND sale_id = $2`,
      [acceptedHouseholdId, saleId],
    );

    expect(retryOutbox.rows).toHaveLength(1);

    expect(retryOutbox.rows[0]).toMatchObject({
      id: outbox.rows[0].id,
      invoice_id: outbox.rows[0].invoice_id,
    });

    // Kiểm tra Ledger không bị ghi trùng.
    const ledger = await database.query(
      `SELECT type, COUNT(*)::int AS total
       FROM public.ledger_entry
       WHERE household_id = $1
       GROUP BY type`,
      [acceptedHouseholdId],
    );

    expect(ledger.rows).toHaveLength(2);

    expect(ledger.rows).toEqual(
      expect.arrayContaining([
        { type: 'REVENUE', total: 1 },
        { type: 'CASH', total: 1 },
      ]),
    );
  },
  20000,
);
it(
  'Rollback Sales và Ledger khi tạo Outbox thất bại',
  async () => {
    if (!database || !app) {
      throw new Error('Backend chưa khởi tạo');
    }

    // Cấu hình hộ kinh doanh kiểm thử.
    await database.query(
      `INSERT INTO public.sales_accounting_config (
         household_id,
         sector_code,
         time_zone
       )
       VALUES ($1, $2, $3)
       ON CONFLICT (household_id) DO NOTHING`,
      [
        acceptedHouseholdId,
        'GOODS_DISTRIBUTION',
        'Asia/Ho_Chi_Minh',
      ],
    );

    const sale = makeSale(
  5,
  new Date().toISOString(),
  acceptedProductId,
);
const inventory = app.get(InventoryRepository);

const balanceBefore = await inventory.getBalance(
  acceptedHouseholdId,
  acceptedProductId,
);

expect(balanceBefore).not.toBeNull();
    const repository = app.get(InvoiceOutboxRepository);

    const originalEnqueue =
      repository.enqueue.bind(repository);

    let insertedSaleId = '';

    // Ghi Outbox thật rồi chủ động phát sinh lỗi.
    const enqueueSpy = jest
      .spyOn(repository, 'enqueue')
      .mockImplementationOnce(async (...args) => {
        const job = await originalEnqueue(...args);

        insertedSaleId = job.sale_id;

        throw new Error('TEST_OUTBOX_ROLLBACK');
      });

    try {
      const response = await post(
        [sale],
        acceptedHouseholdId,
      );

      expect(response.status).toBe(500);
      expect(enqueueSpy).toHaveBeenCalledTimes(1);
      expect(insertedSaleId).toBeTruthy();
    } finally {
      enqueueSpy.mockRestore();
    }

    // Kiểm tra toàn bộ dữ liệu đã được rollback.
    const result = await database.query(
      `SELECT
         (
           SELECT COUNT(*)::int
           FROM public.sales
           WHERE id = $1 AND household_id = $2
         ) AS sales,

         (
           SELECT COUNT(*)::int
           FROM public.sale_items
           WHERE sale_id = $1
         ) AS items,

         (
           SELECT COUNT(*)::int
           FROM public.payments
           WHERE sale_id = $1
         ) AS payments,

         (
           SELECT COUNT(*)::int
           FROM public.ledger_entry
           WHERE ref_id = $1 AND household_id = $2
         ) AS ledger,

         (
           SELECT COUNT(*)::int
           FROM public.invoice_outbox
           WHERE sale_id = $1
         ) AS outbox,

         (
           SELECT COUNT(*)::int
           FROM public.sales_sync_review
           WHERE household_id = $2
             AND client_op_id = $3
         ) AS reviews`,
      [
        insertedSaleId,
        acceptedHouseholdId,
        sale.client_op_id,
      ],
    );

    expect(result.rows[0]).toEqual({
      sales: 0,
      items: 0,
      payments: 0,
      ledger: 0,
      outbox: 0,
      reviews: 0,
    });
    // Tồn kho phải được khôi phục sau rollback.
const balanceAfter = await inventory.getBalance(
  acceptedHouseholdId,
  acceptedProductId,
);

expect(balanceAfter).toBe(balanceBefore);

// Không được lưu lịch sử xuất kho của đơn thất bại.
const movements = await database.query(
  `SELECT id
   FROM public.inventory_movements
   WHERE household_id = $1
     AND reference_id = $2
     AND movement_type = 'SALE_OUT'`,
  [
    acceptedHouseholdId,
    insertedSaleId,
  ],
);

expect(movements.rows).toHaveLength(0);
  },
  20000,
);
it(
  'Đơn tổng tiền bằng 0 không tạo Invoice Outbox',
  async () => {
    if (!database) {
      throw new Error('Database chưa khởi tạo');
    }

    await database.query(
      `INSERT INTO public.sales_accounting_config (
         household_id,
         sector_code,
         time_zone
       )
       VALUES ($1, $2, $3)
       ON CONFLICT (household_id) DO NOTHING`,
      [
        acceptedHouseholdId,
        'GOODS_DISTRIBUTION',
        'Asia/Ho_Chi_Minh',
      ],
    );

    // Đơn hàng được giảm giá 100%.
    const sale = {
      ...makeSale(
  6,
  new Date().toISOString(),
  acceptedProductId,
),
      discount_vnd: 90000,
      payments: [
        {
          method: 'CASH',
          amount_vnd: 0,
        },
      ],
    };

    const response = await post(
      [sale],
      acceptedHouseholdId,
    );

    expect(response.status).toBe(200);

    const body = await response.json();

    expect(body.results[0]).toMatchObject({
      status: 'SYNCED',
      duplicate: false,
    });

    const saleId = body.results[0].sale_id;

    expect(saleId).toBeTruthy();

    // Kiểm tra đơn hàng được lưu.
    const saved = await database.query(
      `SELECT total_vnd::text, status
       FROM public.sales
       WHERE id = $1 AND household_id = $2`,
      [saleId, acceptedHouseholdId],
    );

    expect(saved.rows).toHaveLength(1);

    expect(saved.rows[0]).toMatchObject({
      total_vnd: '0',
      status: 'SYNCED',
    });

    // Kiểm tra không tạo yêu cầu hóa đơn.
    const outbox = await database.query(
      `SELECT id
       FROM public.invoice_outbox
       WHERE sale_id = $1`,
      [saleId],
    );

    expect(outbox.rows).toHaveLength(0);

    // Kiểm tra Ledger.
    const ledger = await database.query(
      `SELECT type, amount_vnd::text
       FROM public.ledger_entry
       WHERE ref_id = $1
         AND household_id = $2`,
      [saleId, acceptedHouseholdId],
    );

    expect(ledger.rows).toEqual([
      {
        type: 'REVENUE',
        amount_vnd: '0',
      },
    ]);
  },
  20000,
);
// Tạo hai sản phẩm độc lập để kiểm thử tồn kho.
async function createInventoryFixtures(
  firstQuantity: number,
  secondQuantity: number,
) {
  if (!database || !app) {
    throw new Error('Backend chưa khởi tạo');
  }

  const [firstId, secondId] = [
    randomUUID(),
    randomUUID(),
  ].sort();

  const inventory = app.get(InventoryRepository);

  await database.transaction(async (client) => {
    await client.query(
      `INSERT INTO public.sales_accounting_config (
         household_id,
         sector_code,
         time_zone
       )
       VALUES ($1, $2, $3)
       ON CONFLICT (household_id) DO NOTHING`,
      [
        acceptedHouseholdId,
        'GOODS_DISTRIBUTION',
        'Asia/Ho_Chi_Minh',
      ],
    );

    await client.query(
      `INSERT INTO public.products (
         id, household_id, name, unit,
         price_vnd, sector_code
       )
       VALUES
         ($1, $3, 'Inventory A', 'Cai',
          45000, 'GOODS_DISTRIBUTION'),
         ($2, $3, 'Inventory B', 'Cai',
          45000, 'GOODS_DISTRIBUTION')`,
      [
        firstId,
        secondId,
        acceptedHouseholdId,
      ],
    );

    await inventory.stockIn(
      acceptedHouseholdId,
      firstId,
      firstQuantity,
      randomUUID(),
      client,
    );

    await inventory.stockIn(
      acceptedHouseholdId,
      secondId,
      secondQuantity,
      randomUUID(),
      client,
    );
  });

  return {
    firstId,
    secondId,
    inventory,
  };
}

// TEST 7: Gộp sản phẩm và không trừ kho hai lần.
it(
  'Đồng bộ đơn nhiều sản phẩm và không trừ kho trùng',
  async () => {
    if (!database) {
      throw new Error('Database chưa khởi tạo');
    }

    const {
      firstId,
      secondId,
      inventory,
    } = await createInventoryFixtures(10, 10);

    const sale = {
      ...makeSale(
        7,
        new Date().toISOString(),
        firstId,
      ),

      items: [
        {
          product_id: firstId,
          qty: 2,
          unit_price_vnd: 45000,
        },
        {
          product_id: secondId,
          qty: 1,
          unit_price_vnd: 45000,
        },
        {
          product_id: firstId,
          qty: 3,
          unit_price_vnd: 45000,
        },
      ],

      payments: [
        {
          method: 'CASH',
          amount_vnd: 270000,
        },
      ],
    };

    const response = await post(
      [sale],
      acceptedHouseholdId,
    );

    expect(response.status).toBe(200);

    const body = await response.json();

    expect(body.results[0]).toMatchObject({
      status: 'SYNCED',
      duplicate: false,
    });

    const saleId = body.results[0].sale_id;

    expect(saleId).toBeTruthy();

    // Sản phẩm A: 10 - 5 = 5.
    expect(
      await inventory.getBalance(
        acceptedHouseholdId,
        firstId,
      ),
    ).toBe(5);

    // Sản phẩm B: 10 - 1 = 9.
    expect(
      await inventory.getBalance(
        acceptedHouseholdId,
        secondId,
      ),
    ).toBe(9);

    // Gửi lại đúng đơn hàng.
    const retry = await post(
      [sale],
      acceptedHouseholdId,
    );

    expect(retry.status).toBe(200);

    const retryBody = await retry.json();

    expect(retryBody.results[0]).toMatchObject({
      sale_id: saleId,
      duplicate: true,
    });

    // Không được giảm tồn kho lần hai.
    expect(
      await inventory.getBalance(
        acceptedHouseholdId,
        firstId,
      ),
    ).toBe(5);

    expect(
      await inventory.getBalance(
        acceptedHouseholdId,
        secondId,
      ),
    ).toBe(9);

    const movements = await database.query(
      `SELECT
         product_id,
         quantity_delta::text,
         balance_after::text
       FROM public.inventory_movements
       WHERE household_id = $1
         AND reference_id = $2
         AND movement_type = 'SALE_OUT'`,
      [acceptedHouseholdId, saleId],
    );

    expect(movements.rows).toHaveLength(2);

    expect(movements.rows).toEqual(
      expect.arrayContaining([
        {
          product_id: firstId,
          quantity_delta: '-5',
          balance_after: '5',
        },
        {
          product_id: secondId,
          quantity_delta: '-1',
          balance_after: '9',
        },
      ]),
    );

    const outbox = await database.query(
      `SELECT id
       FROM public.invoice_outbox
       WHERE household_id = $1
         AND sale_id = $2`,
      [acceptedHouseholdId, saleId],
    );

    expect(outbox.rows).toHaveLength(1);
  },
  20000,
);
// TEST 8: Thiếu tồn kho phải rollback toàn bộ đơn.
it(
  'Rollback toàn bộ đơn khi một sản phẩm không đủ tồn kho',
  async () => {
    if (!database) {
      throw new Error('Database chưa khởi tạo');
    }

    const {
      firstId,
      secondId,
      inventory,
    } = await createInventoryFixtures(10, 1);

    const sale = {
      ...makeSale(
        8,
        new Date().toISOString(),
        firstId,
      ),

      items: [
        {
          product_id: firstId,
          qty: 2,
          unit_price_vnd: 45000,
        },
        {
          product_id: secondId,
          qty: 2,
          unit_price_vnd: 45000,
        },
      ],

      payments: [
        {
          method: 'CASH',
          amount_vnd: 180000,
        },
      ],
    };

    const countData = async () => {
      const result = await database!.query(
        `SELECT
           (
             SELECT COUNT(*)::int
             FROM public.sales
             WHERE household_id = $1
           ) AS sales,

           (
             SELECT COUNT(*)::int
             FROM public.ledger_entry
             WHERE household_id = $1
           ) AS ledger,

           (
             SELECT COUNT(*)::int
             FROM public.invoice_outbox
             WHERE household_id = $1
           ) AS outbox,

           (
             SELECT COUNT(*)::int
             FROM public.inventory_movements
             WHERE household_id = $1
           ) AS movements`,
        [acceptedHouseholdId],
      );

      return result.rows[0];
    };

    const before = await countData();

    const response = await post(
      [sale],
      acceptedHouseholdId,
    );

    expect(response.status).toBe(200);

    const body = await response.json();

    expect(body.results[0]).toMatchObject({
      status: 'REJECTED',
      duplicate: false,
      error: {
        error: {
          code: 'CONFLICT',
        },
      },
    });

    // Sản phẩm A phải được hoàn lại tồn kho.
    expect(
      await inventory.getBalance(
        acceptedHouseholdId,
        firstId,
      ),
    ).toBe(10);

    // Sản phẩm B không đủ hàng.
    expect(
      await inventory.getBalance(
        acceptedHouseholdId,
        secondId,
      ),
    ).toBe(1);

    // Không được phát sinh dữ liệu mới.
    const after = await countData();

    expect(after).toEqual(before);
  },
  20000,
);
    it('posts one legacy revenue and one payment per book during concurrent retries', async () => {
      const { firstId, inventory } = await createInventoryFixtures(10, 10);
      const sale = {
        ...makeSale(81003, new Date().toISOString(), firstId),
        payments: [
          { method: 'CASH', amount_vnd: 40000 },
          { method: 'QR_TRANSFER', amount_vnd: 30000 },
          { method: 'CARD', amount_vnd: 20000 },
        ],
      };
      const replies = await Promise.all(Array.from({ length: 4 }, async () => {
        const response = await post([sale], acceptedHouseholdId);
        expect(response.status).toBe(200);
        return (await response.json()).results[0];
      }));
      expect(replies.filter((reply) => !reply.duplicate)).toHaveLength(1);
      expect(replies.every((reply) => reply.status === 'SYNCED')).toBe(true);
      const saleId = replies[0].sale_id;
      expect(replies.every((reply) => reply.sale_id === saleId)).toBe(true);
      const upgraded = await (await post([{
        ...sale, posting_version: 2,
        items: sale.items.map((item) => ({ ...item, product_version: 1 })),
      }], acceptedHouseholdId)).json();
      expect(upgraded.results[0]).toMatchObject({
        status: 'REJECTED', error: { error: { code: 'CONFLICT' } },
      });
      const posted = await database!.query(
        `SELECT type, amount_vnd::int AS amount_vnd, ref_type FROM public.ledger_entry
         WHERE household_id = $1 AND ref_id = $2 ORDER BY type`, [acceptedHouseholdId, saleId],
      );
      expect(posted.rows).toEqual([
        { type: 'BANK', amount_vnd: 50000, ref_type: 'SALE_PAYMENT' },
        { type: 'CASH', amount_vnd: 40000, ref_type: 'SALE_PAYMENT' },
        { type: 'REVENUE', amount_vnd: 90000, ref_type: 'SALE' },
      ]);
      const effects = await database!.query(
        `SELECT s.total_vnd::int AS total_vnd, s.posting_version,
           (SELECT count(*)::int FROM public.payments WHERE sale_id = s.id) AS payments,
           (SELECT count(*)::int FROM public.invoice_outbox WHERE sale_id = s.id) AS outbox
         FROM public.sales s WHERE s.household_id = $1 AND s.id = $2`,
        [acceptedHouseholdId, saleId],
      );
      expect(effects.rows).toEqual([{ total_vnd: 90000, posting_version: null, payments: 3, outbox: 1 }]);
      expect(await inventory.getBalance(acceptedHouseholdId, firstId)).toBe(8);
    });

    function catalogRequest(
      method: string,
      path = '',
      body?: object,
      targetHousehold = acceptedHouseholdId,
      key?: string,
    ) {
      return fetch(`${baseUrl}/api/v1/products${path}`, {
        method,
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${token(targetHousehold)}`,
          ...(key ? { 'Idempotency-Key': key } : {}),
        },
        body: body ? JSON.stringify(body) : undefined,
      });
    }

    async function createAcceptanceProduct() {
      await database!.query(
        `INSERT INTO public.sales_accounting_config (household_id, sector_code, time_zone)
         VALUES ($1, 'GOODS_DISTRIBUTION', 'Asia/Ho_Chi_Minh') ON CONFLICT DO NOTHING`,
        [acceptedHouseholdId],
      );
      const uuid = randomUUID();
      const id = uuid.slice(0, 14) + '7' + uuid.slice(15);
      const details = {
        name: 'Acceptance product', unit: 'item', price_vnd: 45000,
        sector_code: 'GOODS_DISTRIBUTION', barcode: randomUUID(),
      };
      const key = randomUUID();
      const create = () => catalogRequest('POST', '', { id, ...details }, acceptedHouseholdId, key);
      const first = await create();
      const retry = await create();
      expect([first.status, retry.status]).toEqual([201, 201]);
      expect(await first.json()).toMatchObject({ id, version: 1, price_vnd: 45000 });
      expect(await retry.json()).toMatchObject({ id, version: 1 });
      return { id, details };
    }

    it('accepts the Catalog → Inventory → Sales flow and keeps a retry financially unchanged', async () => {
      const { id } = await createAcceptanceProduct();
      const stockPath = `/${id}/stock`;
      const referenceId = randomUUID();
      const firstStock = await catalogRequest('POST', `${stockPath}-in`, {
        quantity: 100, reference_id: referenceId,
      });
      expect(firstStock.status).toBe(201);
      expect(await firstStock.json()).toMatchObject({
        product_id: id, movement_type: 'STOCK_IN', quantity_delta: 100,
        balance_after: 100, duplicate: false,
      });
      expect((await catalogRequest('GET', stockPath, undefined, householdId)).status).toBe(404);
      const sale = {
        ...makeSale(82001, new Date().toISOString(), id),
        items: [{ product_id: id, qty: 3, unit_price_vnd: 45000 }],
        payments: [{ method: 'CASH', amount_vnd: 135000 }],
      };
      const first = await (await post([sale], acceptedHouseholdId)).json();
      const result = first.results[0];
      expect(result).toMatchObject({ status: 'SYNCED', duplicate: false });
      const readState = async () => {
        const stock = await catalogRequest('GET', stockPath);
        expect(stock.status).toBe(200);
        const { rows: [financial] } = await database!.query(
          `SELECT s.total_vnd::int AS sale_total,
            (SELECT count(*)::int FROM public.payments WHERE sale_id = s.id) AS payments,
            (SELECT sum(amount_vnd)::int FROM public.payments WHERE sale_id = s.id) AS payment_total,
            (SELECT count(*)::int FROM public.ledger_entry WHERE household_id = s.household_id
              AND ref_type = 'SALE' AND ref_id = s.id AND type = 'REVENUE') AS revenue_entries,
            (SELECT sum(amount_vnd)::int FROM public.ledger_entry WHERE household_id = s.household_id
              AND ref_type = 'SALE' AND ref_id = s.id AND type = 'REVENUE') AS revenue_total,
            (SELECT count(*)::int FROM public.invoice_outbox WHERE sale_id = s.id) AS outbox
           FROM public.sales s WHERE s.household_id = $1 AND s.id = $2`,
          [acceptedHouseholdId, result.sale_id],
        );
        const movements = await database!.query(
          `SELECT movement_type, quantity_delta::int, balance_after::int, reference_id
           FROM public.inventory_movements WHERE household_id = $1 AND product_id = $2
           ORDER BY movement_type`, [acceptedHouseholdId, id],
        );
        const lines = await database!.query(
          'SELECT product_id, qty FROM public.sale_items WHERE sale_id = $1', [result.sale_id],
        );
        return { stock: await stock.json(), financial, movements: movements.rows, lines: lines.rows };
      };
      const before = await readState();
      expect(before).toEqual({
        stock: { product_id: id, tracked: true, quantity: 97 },
        financial: { sale_total: 135000, payments: 1, payment_total: 135000,
          revenue_entries: 1, revenue_total: 135000, outbox: 1 },
        movements: [
          { movement_type: 'SALE_OUT', quantity_delta: -3, balance_after: 97, reference_id: result.sale_id },
          { movement_type: 'STOCK_IN', quantity_delta: 100, balance_after: 100, reference_id: referenceId },
        ],
        lines: [{ product_id: id, qty: 3 }],
      });
      const replay = await (await post([sale], acceptedHouseholdId)).json();
      expect(replay.results[0]).toMatchObject({ sale_id: result.sale_id, status: 'SYNCED', duplicate: true });
      expect(await readState()).toEqual(before);
    });

    it('keeps an untracked sale untracked and protects the inactive product and its sales history', async () => {
      const { id, details } = await createAcceptanceProduct();
      const repository = app!.get(ProductRepository);
      const untracked = { product_id: id, tracked: false, quantity: null };
      expect(await (await catalogRequest('GET', `/${id}/stock`)).json()).toEqual(untracked);
      const sale = makeSale(82002, new Date().toISOString(), id);
      const accepted = await (await post([sale], acceptedHouseholdId)).json();
      const result = accepted.results[0];
      expect(result).toMatchObject({ status: 'SYNCED', duplicate: false });
      expect(await (await catalogRequest('GET', `/${id}/stock`)).json()).toEqual(untracked);
      const deactivate = await catalogRequest('PUT', `/${id}`, { ...details, version: 1, is_active: false });
      expect(deactivate.status).toBe(200);
      expect(await deactivate.json()).toMatchObject({ id, version: 2, is_active: false });
      const byBarcode = await catalogRequest('GET', `/by-barcode/${details.barcode}`);
      expect(await byBarcode.json()).toMatchObject({ id, version: 2, is_active: false });
      const rejected = await (await post([makeSale(82003, new Date().toISOString(), id)], acceptedHouseholdId)).json();
      expect(rejected.results[0]).toMatchObject({ status: 'REJECTED', error: { error: { code: 'CONFLICT' } } });
      const replay = await (await post([sale], acceptedHouseholdId)).json();
      expect(replay.results[0]).toMatchObject({ sale_id: result.sale_id, status: 'SYNCED', duplicate: true });
      // Even without an inventory FK, the sale and its accounting history prevent deletion.
      await expect(database!.query('DELETE FROM public.products WHERE household_id = $1 AND id = $2',
        [acceptedHouseholdId, id])).rejects.toMatchObject({
        code: '23503', constraint: 'products_sales_history_restrict',
      });
      expect(await repository.findRevision(acceptedHouseholdId, id, 1)).toEqual({
        version: 1, sector_code: details.sector_code,
      });
      expect(await repository.findRevision(acceptedHouseholdId, id, 2)).toEqual({
        version: 2, sector_code: details.sector_code,
      });
      const movements = await database!.query(
        'SELECT count(*)::int AS count FROM public.inventory_movements WHERE household_id = $1 AND product_id = $2',
        [acceptedHouseholdId, id],
      );
      expect(movements.rows).toEqual([{ count: 0 }]);
      const history = await database!.query(
        'SELECT product_id FROM public.sale_items WHERE sale_id = $1', [result.sale_id],
      );
      expect(history.rows).toEqual([{ product_id: id }]);
    });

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
// Dọn dữ liệu của household kiểm thử tự động tạo hóa đơn.
await client.query(
  `DELETE FROM public.invoice_outbox
   WHERE household_id = $1`,
  [acceptedHouseholdId],
);

await client.query(
  `DELETE FROM public.invoices
   WHERE sale_id IN (
     SELECT id FROM public.sales
     WHERE household_id = $1
   )`,
  [acceptedHouseholdId],
);

await client.query(
  `DELETE FROM public.ledger_entry
   WHERE household_id = $1`,
  [acceptedHouseholdId],
);

await client.query(
  `DELETE FROM public.ledger_idempotency
   WHERE household_id = $1`,
  [acceptedHouseholdId],
);

await client.query(
  `DELETE FROM public.payments
   WHERE sale_id IN (
     SELECT id FROM public.sales
     WHERE household_id = $1
   )`,
  [acceptedHouseholdId],
);

await client.query(
  `DELETE FROM public.sale_items
   WHERE sale_id IN (
     SELECT id FROM public.sales
     WHERE household_id = $1
   )`,
  [acceptedHouseholdId],
);

await client.query(
  `DELETE FROM public.sales
   WHERE household_id = $1`,
  [acceptedHouseholdId],
);

await client.query(
  `DELETE FROM public.sales_sync_review
   WHERE household_id = $1`,
  [acceptedHouseholdId],
);

await client.query(
  `DELETE FROM public.ledger_household_lock
   WHERE household_id = $1`,
  [acceptedHouseholdId],
);

await client.query(
  `DELETE FROM public.sales_accounting_config
   WHERE household_id = $1`,
  [acceptedHouseholdId],
);
// Dọn lịch sử tồn kho của household kiểm thử.
await client.query(
  `DELETE FROM public.inventory_movements
   WHERE household_id IN ($1, $2)`,
  [householdId, acceptedHouseholdId],
);

// Dọn số lượng tồn kho.
await client.query(
  `DELETE FROM public.inventory_balances
   WHERE household_id IN ($1, $2)`,
  [householdId, acceptedHouseholdId],
);

// Dọn sản phẩm kiểm thử.
await client.query(
  `DELETE FROM public.products
   WHERE household_id IN ($1, $2)`,
  [householdId, acceptedHouseholdId],
);
              // Chỉ dọn dữ liệu của household
              // ngẫu nhiên do file test này tạo.
              await client.query(
  `DELETE FROM public.invoice_outbox
   WHERE household_id = $1`,
  [householdId],
);

await client.query(
  `DELETE FROM public.invoices
   WHERE sale_id IN (
     SELECT id FROM public.sales
     WHERE household_id = $1
   )`,
  [householdId],
);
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

// Xóa bộ tham số nháp kiểm thử; tham số APPROVED không được tạo hoặc xóa.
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
