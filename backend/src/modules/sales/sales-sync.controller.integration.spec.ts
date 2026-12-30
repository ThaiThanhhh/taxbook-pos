import { InvoiceOutboxRepository } from '../invoice/invoice-outbox.repository';
import { InvoiceOutboxWorkerService } from '../invoice/invoice-outbox-worker.service';
import { InvoiceModule } from '../invoice/invoice.module';
import { MockInvoiceProvider } from '../invoice/mock-invoice.provider';
import { InvoiceNotIssuedPermanent, type IssuedInvoice } from '../invoice/invoice-provider';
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

import { Database, DatabaseModule } from '../../common/database';
import { LedgerAuthGuard } from '../../common/http';

import { LedgerService } from '../ledger/ledger.service';
import { LedgerSummaryService } from '../ledger/ledger-summary.service';
import { TaxPeriodService } from '../tax/tax-period.service';
import { importPriorDeclaration } from '../tax/tax-declaration-inputs';
import { assertOpen } from '../ledger/helpers';
import { ReportsService } from '../reports/reports.service';
import { SalesController } from './sales.controller';
import { SalesCancellationController } from './sales-cancellation.controller';
import { SalesCancellationService } from './sales-cancellation.service';
import { SalesRefundController, SalesRefundSandboxGuard } from './sales-refund.controller';
import { SalesRefundService } from './sales-refund.service';
import { SalesRefundRepository } from './sales-refund.repository';
import { SandboxRefundPayout } from './sandbox-refund-payout';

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

    function token(targetHouseholdId = householdId, role = 'OWNER') {
      return sign(
        {
          household_id: targetHouseholdId,
          role,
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

    function cancel(saleId: string, key: string, household: string, reason = 'Returned all goods') {
      return fetch(`${baseUrl}/api/v1/sales/${saleId}/cancel`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Idempotency-Key': key,
          Authorization: `Bearer ${token(household)}`,
        },
        body: JSON.stringify({ reason }),
      });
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
          imports: [DatabaseModule.register(database), InvoiceModule],
          controllers: [SalesSyncController, SalesController, SalesCancellationController, SalesRefundController, ProductController, InventoryController],

          providers: [
            LedgerAuthGuard,
            ReportsService,
            ProductRepository,
            ProductService,
            InventoryService,
            LedgerService,
            SalesService,
            SalesCancellationService,
            SalesRefundService,
            SalesRefundRepository,
            SalesRefundSandboxGuard,
            SandboxRefundPayout,
            SalesRepository,
            SalesPostingService,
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

    it('rejects replay of a v2 sale header without its original postings', async () => {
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
           total_vnd, client_created_at, posting_version, request_fingerprint, posting_entry_date)
         VALUES ($1, $2, $3, $4, 90000, $5, 2, $6, CURRENT_DATE) RETURNING id`,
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
          status: 'REJECTED', error: { error: { code: 'CONFLICT' } },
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

    it('replays the six-sector migration and prevents mutation of persisted snapshots', async () => {
      // Migration 017 predates two sector codes. Replaying it against the current
      // schema would try to restore an obsolete constraint over valid snapshots.
      const sectorMigration = await readFile('migrations/025_sales_ba_sector_codes.sql', 'utf8');
      await database!.query(sectorMigration);
      await database!.query(sectorMigration);
      const rollback = new Error('Rollback snapshot test fixture');
      await expect(database!.transaction(async (client) => {
        const sale = await client.query<{ id: string }>(
          `INSERT INTO public.sales (household_id, device_id, client_op_id, local_seq,
             total_vnd, client_created_at, posting_version, request_fingerprint, posting_entry_date)
           VALUES ($1, $2, $3, 80007, 9, now(), 2, repeat('a', 64), CURRENT_DATE) RETURNING id`,
          [householdId, deviceId, randomUUID()],
        );
        const saleId = sale.rows[0].id;
        await client.query(
          `INSERT INTO public.sale_items (sale_id, line_no, product_id, qty, unit_price_vnd,
             sector_code_snapshot, product_version_snapshot, allocated_discount_vnd, net_revenue_vnd)
           VALUES ($1, 1, $2, 1, 10, 'DIGITAL_CONTENT', 1, 1, 9)`,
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
      const now = new Date();
      const day = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Ho_Chi_Minh' }).format(now);
      const reports = app!.get(ReportsService);
      const before = (await reports.cashflow(acceptedHouseholdId, day, day)).items[0];
      const sale = {
        ...makeSale(81003, now.toISOString(), firstId),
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
      expect((await reports.cashflow(acceptedHouseholdId, day, day)).items[0]).toMatchObject({
        inflow_vnd: (before?.inflow_vnd ?? 0) + 90000,
        cash_inflow_vnd: (before?.cash_inflow_vnd ?? 0) + 40000,
        bank_inflow_vnd: (before?.bank_inflow_vnd ?? 0) + 30000,
        other_inflow_vnd: (before?.other_inflow_vnd ?? 0) + 20000,
      });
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

    async function createAcceptanceProduct(name = 'Acceptance product') {
      await database!.query(
        `INSERT INTO public.sales_accounting_config (household_id, sector_code, time_zone)
         VALUES ($1, 'GOODS_DISTRIBUTION', 'Asia/Ho_Chi_Minh') ON CONFLICT DO NOTHING`,
        [acceptedHouseholdId],
      );
      const uuid = randomUUID();
      const id = uuid.slice(0, 14) + '7' + uuid.slice(15);
      const details = {
        name, unit: 'item', price_vnd: 45000,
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
      const key = randomUUID();
      expect((await cancel(result.sale_id, key, householdId)).status).toBe(404);
      const canceled = await Promise.all([
        cancel(result.sale_id, key, acceptedHouseholdId),
        cancel(result.sale_id, key, acceptedHouseholdId),
      ]);
      for (const response of canceled) {
        expect(response.status).toBe(200);
        expect(await response.json()).toMatchObject({ id: result.sale_id, status: 'CANCELED', total_vnd: 135000 });
      }
      expect((await cancel(result.sale_id, key, acceptedHouseholdId, 'Changed reason')).status).toBe(409);
      expect((await cancel(result.sale_id, randomUUID(), acceptedHouseholdId)).status).toBe(409);
      const after = await readState();
      expect(after.stock.quantity).toBe(100);
      expect(after.financial).toEqual(before.financial);
      expect(after.movements.filter((row) => row.movement_type === 'SALE_RETURN')).toEqual([
        { movement_type: 'SALE_RETURN', quantity_delta: 3, balance_after: 100, reference_id: result.sale_id },
      ]);
      const net = await database!.query(
        `SELECT original.book, SUM(original.amount_vnd + reversal.amount_vnd)::int AS net, COUNT(*)::int AS count
         FROM ledger_entry original JOIN ledger_entry reversal
         ON reversal.household_id=original.household_id AND reversal.ref_type='SALE_REVERSAL' AND reversal.ref_id=original.id::text
         WHERE original.household_id=$1 AND original.ref_id=$2 GROUP BY original.book ORDER BY original.book`,
        [acceptedHouseholdId, result.sale_id],
      );
      expect(net.rows).toEqual([{ book: 'CASH', net: 0, count: 1 }, { book: 'REVENUE', net: 0, count: 1 }]);
      expect((await database!.query('SELECT status FROM invoice_outbox WHERE sale_id=$1', [result.sale_id])).rows)
        .toEqual([{ status: 'SUPPRESSED' }]);
      expect(await (await invoiceRequest(`/by-sale/${result.sale_id}`)).json())
        .toMatchObject({ issuance_status: 'SUPPRESSED', attempts: 0, invoice: null });
    });

    function invoiceRequest(path: string, household = acceptedHouseholdId, key?: string, method = 'GET') {
      return fetch(`${baseUrl}/api/v1/invoices${path}`, {
        method,
        headers: { Authorization: `Bearer ${token(household)}`, ...(key ? { 'Idempotency-Key': key } : {}) },
      });
    }

    function refundRequest(sale: string, body?: object, key = randomUUID(), home = acceptedHouseholdId,
      role = 'OWNER', refundId?: string) {
      return fetch(`${baseUrl}/api/v1/sales/${sale}/refunds${refundId ? '/' + refundId : ''}`, {
        method: body ? 'POST' : 'GET',
        headers: { Authorization: `Bearer ${token(home, role)}`, 'Idempotency-Key': key, 'Content-Type': 'application/json' },
        body: body ? JSON.stringify(body) : undefined,
      });
    }

    async function withRefundSandbox(work: () => Promise<void>) {
      const flag = process.env.SALES_REFUND_SANDBOX;
      const payout = process.env.SALES_REFUND_MOCK_PAYOUT;
      process.env.SALES_REFUND_SANDBOX = 'true';
      process.env.SALES_REFUND_MOCK_PAYOUT = 'CONFIRMED';
      try {
        await work();
      } finally {
        if (flag === undefined) delete process.env.SALES_REFUND_SANDBOX;
        else process.env.SALES_REFUND_SANDBOX = flag;
        if (payout === undefined) delete process.env.SALES_REFUND_MOCK_PAYOUT;
        else process.env.SALES_REFUND_MOCK_PAYOUT = payout;
      }
    }

    async function refundFixture(sequence: number) {
      const { id } = await createAcceptanceProduct();
      expect((await catalogRequest('POST', `/${id}/stock-in`, { quantity: 100, reference_id: randomUUID() })).status).toBe(201);
      const input = {
        ...makeSale(sequence, new Date().toISOString(), id),
        items: [{ product_id: id, qty: 3, unit_price_vnd: 45000 }],
        payments: [{ method: 'CASH', amount_vnd: 135000 }],
      };
      const { results: [sale] } = await (await post([input], acceptedHouseholdId)).json();
      expect(sale.status).toBe('SYNCED');
      return { productId: id, saleId: sale.sale_id as string, input };
    }

    it('refunds 135000 CASH once, returns three items, and persists sandbox evidence', async () => {
      const { saleId, productId, input } = await refundFixture(82200);
      const body = { amount_vnd: 135000, reason: 'All goods returned', returned_items: [{ line_no: 1, qty: 3 }] };
      await withRefundSandbox(async () => {
        delete process.env.SALES_REFUND_SANDBOX;
        expect((await refundRequest(saleId, body)).status).toBe(404);
        process.env.SALES_REFUND_SANDBOX = 'true';
        expect((await refundRequest(saleId, body, randomUUID(), acceptedHouseholdId, 'ACCOUNTANT')).status).toBe(403);
        expect((await refundRequest(saleId, body, randomUUID(), householdId)).status).toBe(404);
        expect((await refundRequest(saleId, { ...body, amount_vnd: 135001 })).status).toBe(409);
        expect((await refundRequest(saleId, { ...body, amount_vnd: 1 })).status).toBe(409);
        expect((await refundRequest(saleId, { ...body, returned_items: [{ line_no: 1, qty: 4 }] })).status).toBe(422);
        expect((await refundRequest(saleId, { ...body, payout_confirmed: true })).status).toBe(422);
        delete process.env.SALES_REFUND_MOCK_PAYOUT;
        const unconfirmed = await refundRequest(saleId, body);
        expect(unconfirmed.status).toBe(503);
        expect(await unconfirmed.json()).toMatchObject({ error: { code: 'REFUND_PAYOUT_UNCONFIRMED' } });
        expect(await (await refundRequest(saleId)).json()).toEqual({ items: [] });
        expect(await app!.get(InventoryRepository).getBalance(acceptedHouseholdId, productId)).toBe(97);
        process.env.SALES_REFUND_MOCK_PAYOUT = 'CONFIRMED';
        const key = randomUUID();
        const requests = await Promise.all([refundRequest(saleId, body, key), refundRequest(saleId, body, key)]);
        expect(requests.map((response) => response.status)).toEqual([201, 201]);
        const [first, retry] = await Promise.all(requests.map((response) => response.json()));
        expect(retry).toEqual(first);
        expect(first).toMatchObject({
          status: 'REFUNDED', amount_vnd: 135000, confirmation: { kind: 'SANDBOX', reference: `SANDBOX:${first.refund_id}` },
          sector_amounts: [{ sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 135000 }],
          payments: [{ method: 'CASH', amount_vnd: 135000 }],
        });
        expect(await (await refundRequest(saleId, undefined, key, acceptedHouseholdId, 'ACCOUNTANT', first.refund_id)).json()).toEqual(first);
        expect((await refundRequest(saleId, undefined, key, householdId, 'OWNER', first.refund_id)).status).toBe(404);
        expect((await refundRequest(saleId, { ...body, reason: 'Changed' }, key)).status).toBe(409);
        expect((await refundRequest(saleId, body)).status).toBe(409);
        expect((await cancel(saleId, randomUUID(), acceptedHouseholdId)).status).toBe(409);
        expect(await app!.get(InventoryRepository).getBalance(acceptedHouseholdId, productId)).toBe(100);
        expect(await (await invoiceRequest(`/by-sale/${saleId}`)).json()).toMatchObject({ issuance_status: 'SUPPRESSED' });
        const records = await database!.query(
          `SELECT type, SUM(amount_vnd)::int AS net, COUNT(*)::int AS entries FROM ledger_entry
           WHERE household_id=$1 AND ref_id IN ($2,$3) GROUP BY type ORDER BY type`,
          [acceptedHouseholdId, saleId, first.refund_id],
        );
        expect(records.rows).toEqual([{ type: 'CASH', net: 0, entries: 2 }, { type: 'REVENUE', net: 0, entries: 2 }]);
        const movements = await database!.query(
          "SELECT quantity_delta::int FROM inventory_movements WHERE household_id=$1 AND reference_id=$2 AND movement_type='SALE_RETURN'",
          [acceptedHouseholdId, first.refund_id],
        );
        expect(movements.rows).toEqual([{ quantity_delta: 3 }]);
        const replay = await (await post([input], acceptedHouseholdId)).json();
        expect(replay.results[0]).toMatchObject({ sale_id: saleId, status: 'REFUNDED', duplicate: true });
      });
    });

    it('refunds an earlier Ledger multi-sector sale without a Sales posting version', async () => {
      const { saleId } = await refundFixture(82209);
      const household = acceptedHouseholdId;
      await database!.transaction(async (client) => {
        const { rows: [original] } = await client.query<{ day: string }>(
          `SELECT entry_date::text AS day FROM ledger_entry
           WHERE household_id=$1 AND ref_id=$2 AND ref_type='SALE'`, [household, saleId],
        );
        await client.query('DELETE FROM ledger_entry WHERE household_id=$1 AND ref_id=$2', [household, saleId]);
        await app!.get(LedgerService).recordSale(household, {
          sale_id: saleId, entry_date: original.day, amount_vnd: 135000,
          sector_code: 'GOODS_DISTRIBUTION',
          sector_amounts: [
            { sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 100000 },
            { sector_code: 'SERVICE', amount_vnd: 35000 },
          ],
          payments: [{ method: 'CASH', amount_vnd: 135000 }],
        }, client);
      });
      await withRefundSandbox(async () => {
        const response = await refundRequest(saleId, { amount_vnd: 135000, reason: 'Historical split-sector sale' });
        expect(response.status).toBe(201);
        expect(await response.json()).toMatchObject({
          sector_amounts: [
            { sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 100000 },
            { sector_code: 'SERVICE', amount_vnd: 35000 },
          ],
        });
      });
    });

    it('serializes cancellation and refund and leaves only one financial adjustment', async () => {
      const { saleId } = await refundFixture(82201);
      await withRefundSandbox(async () => {
        const body = { amount_vnd: 135000, reason: 'Concurrent decision' };
        const [refund, cancellation] = await Promise.all([
          refundRequest(saleId, body), cancel(saleId, randomUUID(), acceptedHouseholdId),
        ]);
        expect([[201, 409], [409, 200]]).toContainEqual([refund.status, cancellation.status]);
        const { rows: [row] } = await database!.query(
          `SELECT (SELECT COUNT(*)::int FROM sales_cancellations WHERE sale_id=$1) +
             (SELECT COUNT(*)::int FROM sales_full_refunds WHERE sale_id=$1) AS adjustments`, [saleId],
        );
        expect(row.adjustments).toBe(1);
        expect((await refundRequest(saleId, body)).status).toBe(409);
      });
    });

    it('rolls back refund on Payment, Ledger, Inventory, Outbox or Sales write failure', async () => {
      const { saleId, productId } = await refundFixture(82202);
      await withRefundSandbox(async () => {
        const body = { amount_vnd: 135000, reason: 'Rollback test', returned_items: [{ line_no: 1, qty: 3 }] };
        const key = randomUUID();
        const check = async () => {
          expect((await refundRequest(saleId, body, key)).status).toBe(500);
          expect(await (await refundRequest(saleId)).json()).toEqual({ items: [] });
          expect(await app!.get(InventoryRepository).getBalance(acceptedHouseholdId, productId)).toBe(97);
          expect(await (await invoiceRequest(`/by-sale/${saleId}`)).json()).toMatchObject({ issuance_status: 'PENDING' });
          expect((await database!.query(
            `SELECT status, (SELECT COUNT(*)::int FROM ledger_sale_refund WHERE household_id=$1 AND sale_id=$2) AS ledger
             FROM sales WHERE household_id=$1 AND id=$2`, [acceptedHouseholdId, saleId],
          )).rows).toEqual([{ status: 'SYNCED', ledger: 0 }]);
        };
        for (const stage of ['Ledger', 'Inventory', 'Outbox']) {
          const spy = stage === 'Ledger' ? jest.spyOn(app!.get(LedgerService), 'refundSale')
            : stage === 'Inventory' ? jest.spyOn(app!.get(InventoryRepository), 'returnRefundedItems')
              : jest.spyOn(app!.get(InvoiceOutboxRepository), 'suppressUnsent');
          spy.mockRejectedValueOnce(new Error(`TEST_REFUND_${stage}`));
          try {
            await check();
          } finally {
            spy.mockRestore();
          }
        }
        await database!.query(`CREATE FUNCTION public.test_5h_refund_failure() RETURNS trigger LANGUAGE plpgsql
          AS $$ BEGIN RAISE EXCEPTION 'TEST_5H_REFUND_WRITE_FAILURE'; END; $$`);
        try {
          await database!.query(`CREATE TRIGGER test_5h_refund_payment_failure BEFORE INSERT ON public.sales_refund_payments
            FOR EACH ROW EXECUTE FUNCTION public.test_5h_refund_failure()`);
          await check();
          await database!.query('DROP TRIGGER test_5h_refund_payment_failure ON public.sales_refund_payments');
          await database!.query(`CREATE TRIGGER test_5h_refund_sales_failure BEFORE UPDATE ON public.sales
            FOR EACH ROW WHEN (NEW.status='REFUNDED') EXECUTE FUNCTION public.test_5h_refund_failure()`);
          await check();
        } finally {
          await database!.query('DROP TRIGGER IF EXISTS test_5h_refund_payment_failure ON public.sales_refund_payments');
          await database!.query('DROP TRIGGER IF EXISTS test_5h_refund_sales_failure ON public.sales');
          await database!.query('DROP FUNCTION public.test_5h_refund_failure()');
        }
        expect((await refundRequest(saleId, body, key)).status).toBe(201);
      });
    });

    async function prioritizeInvoice(saleId: string) {
      await database!.query("UPDATE public.invoice_outbox SET next_retry_at='1900-01-01' WHERE sale_id=$1", [saleId]);
    }

    it('issues the 135000 VND sandbox invoice and recovers provider success followed by a DB failure', async () => {
      const { id } = await createAcceptanceProduct('Com');
      expect((await catalogRequest('POST', `/${id}/stock-in`, { quantity: 100, reference_id: randomUUID() })).status).toBe(201);
      const createdAt = new Date();
      const day = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Ho_Chi_Minh' }).format(createdAt);
      const reports = app!.get(ReportsService);
      const before = await reports.dailyProfit(acceptedHouseholdId, day);
      const input = {
        ...makeSale(82100, createdAt.toISOString(), id),
        items: [{ product_id: id, qty: 3, unit_price_vnd: 45000 }],
        payments: [{ method: 'CASH', amount_vnd: 135000 }],
      };
      const { results: [sale] } = await (await post([input], acceptedHouseholdId)).json();
      expect(sale.status).toBe('SYNCED');
      const salePath = `/by-sale/${sale.sale_id}`;
      const queued = await (await invoiceRequest(salePath)).json();
      expect(queued).toMatchObject({ issuance_status: 'PENDING', invoice: null, attempts: 0 });
      const invoicePath = `/${queued.invoice_id}`;
      expect((await invoiceRequest(invoicePath)).status).toBe(404);
      expect((await invoiceRequest(salePath, householdId)).status).toBe(404);
      const originalMode = process.env.INVOICE_MOCK_MODE;
      const outbox = app!.get(InvoiceOutboxRepository);
      const issue = jest.spyOn(app!.get(MockInvoiceProvider), 'issue');
      try {
        delete process.env.INVOICE_MOCK_MODE;
        await prioritizeInvoice(sale.sale_id);
        expect(await app!.get(InvoiceOutboxWorkerService).processNext())
          .toEqual({ status: 'RETRY', invoice_id: queued.invoice_id });
        const key = randomUUID();
        const retry = (value: string, home = acceptedHouseholdId) => invoiceRequest(`${invoicePath}/retry`, home, value, 'POST');
        expect((await retry(key, householdId)).status).toBe(404);
        expect((await retry(key)).status).toBe(202);
        expect((await retry(key)).status).toBe(202);
        expect((await retry(randomUUID())).status).toBe(409);
        await prioritizeInvoice(sale.sale_id);
        process.env.INVOICE_MOCK_MODE = 'SUCCESS';
        const fail = jest.spyOn(outbox, 'completeIssued').mockRejectedValueOnce(new Error('TEST_5G_PERSIST_FAILURE'));
        try {
          await expect(app!.get(InvoiceOutboxWorkerService).processNext()).rejects.toThrow('TEST_5G_PERSIST_FAILURE');
        } finally {
          fail.mockRestore();
        }
        expect(await (await invoiceRequest(salePath)).json()).toMatchObject({ issuance_status: 'PROCESSING', invoice: null });
        await database!.query("UPDATE public.invoice_outbox SET lease_until='1900-01-01' WHERE sale_id=$1", [sale.sale_id]);
        const restarted = new InvoiceOutboxWorkerService(outbox, new MockInvoiceProvider());
        expect(await restarted.processNext()).toEqual({ status: 'ISSUED', invoice_id: queued.invoice_id });
        const providerResult = await issue.mock.results[1].value;
        expect(await (await invoiceRequest(salePath)).json()).toMatchObject({
          issuance_status: 'ISSUED', attempts: 3,
          invoice: { id: queued.invoice_id, total_vnd: 135000, issuance_mode: 'SANDBOX', provider_ref: providerResult?.provider_ref },
        });
        expect((await invoiceRequest(invoicePath, householdId)).status).toBe(404);
        expect(await (await invoiceRequest(invoicePath)).json()).toMatchObject({
          total_vnd: 135000, items: [{ product_id: id, quantity: 3, line_total_vnd: 135000 }],
        });
        const page = await (await invoiceRequest('?status=ISSUED&limit=1')).json();
        expect(page.items[0]).toMatchObject({ id: queued.invoice_id });
        const mobile = await (await invoiceRequest('?status=issued&page=1&per_page=20')).json();
        expect(mobile.data).toEqual(expect.arrayContaining([expect.objectContaining({ id: queued.invoice_id, total_vnd: 135000 })]));
        expect((await cancel(sale.sale_id, randomUUID(), acceptedHouseholdId)).status).toBe(409);
        await withRefundSandbox(async () => {
          expect((await refundRequest(sale.sale_id, { amount_vnd: 135000, reason: 'Already issued' })).status).toBe(409);
        });
        const duplicate = await (await post([input], acceptedHouseholdId)).json();
        expect(duplicate.results[0]).toMatchObject({ status: 'INVOICED', duplicate: true, sale_id: sale.sale_id });
        expect(await app!.get(InventoryRepository).getBalance(acceptedHouseholdId, id)).toBe(97);
        expect((await reports.dailyProfit(acceptedHouseholdId, day)).revenue_vnd - before.revenue_vnd).toBe(135000);
        const totals = await database!.query(
          `SELECT (SELECT count(*)::int FROM invoices WHERE sale_id=$1) AS invoices,
            (SELECT sum(amount_vnd)::int FROM payments WHERE sale_id=$1) AS paid,
            (SELECT sum(amount_vnd)::int FROM ledger_entry WHERE household_id=$2 AND ref_id=$1 AND type='REVENUE') AS revenue`,
          [sale.sale_id, acceptedHouseholdId],
        );
        expect(totals.rows).toEqual([{ invoices: 1, paid: 135000, revenue: 135000 }]);
        const { results: [second] } = await (await post([makeSale(82103, createdAt.toISOString(), id)], acceptedHouseholdId)).json();
        expect(second.status).toBe('SYNCED');
        await prioritizeInvoice(second.sale_id);
        const secondInvoice = await restarted.processNext();
        expect(secondInvoice.status).toBe('ISSUED');
        const firstPage = await (await invoiceRequest('?status=ISSUED&limit=1')).json();
        expect(firstPage.next_cursor).toEqual(expect.any(String));
        const cursor = encodeURIComponent(firstPage.next_cursor);
        const nextPage = await (await invoiceRequest(`?status=ISSUED&limit=1&cursor=${cursor}`)).json();
        expect(nextPage.items[0]).toMatchObject({ id: queued.invoice_id });
        expect((await invoiceRequest(`?status=ISSUED&limit=1&cursor=${cursor}`, householdId)).status).toBe(422);
      } finally {
        issue.mockRestore();
        if (originalMode === undefined) delete process.env.INVOICE_MOCK_MODE;
        else process.env.INVOICE_MOCK_MODE = originalMode;
      }
    });

    it('blocks cancellation during issuance and quarantines an unknown provider outcome', async () => {
      const { id } = await createAcceptanceProduct();
      expect((await catalogRequest('POST', `/${id}/stock-in`, { quantity: 100, reference_id: randomUUID() })).status).toBe(201);
      const newSale = async (sequence: number) => {
        const { results: [sale] } = await (await post([makeSale(sequence, new Date().toISOString(), id)], acceptedHouseholdId)).json();
        expect(sale.status).toBe('SYNCED');
        await prioritizeInvoice(sale.sale_id);
        return sale.sale_id as string;
      };
      const saleId = await newSale(82101);
      const outbox = app!.get(InvoiceOutboxRepository);
      let started!: () => void;
      let fail!: (error: Error) => void;
      const inFlight = new Promise<void>((resolve) => { started = resolve; });
      const worker = new InvoiceOutboxWorkerService(outbox, {
        issue: () => new Promise<IssuedInvoice>((_resolve, reject) => { fail = reject; started(); }),
      });
      const pending = worker.processNext();
      await Promise.race([inFlight, pending]);
      expect(fail).toBeDefined();
      try {
        expect((await cancel(saleId, randomUUID(), acceptedHouseholdId)).status).toBe(409);
        await withRefundSandbox(async () => {
          expect((await refundRequest(saleId, { amount_vnd: 90000, reason: 'Worker owns invoice' })).status).toBe(409);
        });
      } finally {
        fail(new Error('Provider timeout: outcome unknown'));
      }
      expect((await pending).status).toBe('RECONCILIATION_REQUIRED');
      const outcome = await (await invoiceRequest(`/by-sale/${saleId}`)).json();
      expect(outcome).toMatchObject({ issuance_status: 'RECONCILIATION_REQUIRED', invoice: null, attempts: 1 });
      expect((await invoiceRequest(`/${outcome.invoice_id}/retry`, acceptedHouseholdId, undefined, 'POST')).status).toBe(409);
      expect((await cancel(saleId, randomUUID(), acceptedHouseholdId)).status).toBe(409);
      await withRefundSandbox(async () => {
        expect((await refundRequest(saleId, { amount_vnd: 90000, reason: 'Unknown invoice' })).status).toBe(409);
      });
      const rejected = await newSale(82102);
      const rejectingWorker = new InvoiceOutboxWorkerService(outbox, {
        issue: async () => { throw new InvoiceNotIssuedPermanent('Provider rejected payload'); },
      });
      expect((await rejectingWorker.processNext()).status).toBe('FAILED');
      expect(await (await invoiceRequest(`/by-sale/${rejected}`)).json())
        .toMatchObject({ issuance_status: 'FAILED', invoice: null, attempts: 1 });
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

    it.each([
      ['bank only', [{ method: 'QR_TRANSFER', amount_vnd: 134999, reference: 'bank-test-reference' }]],
      ['cash and bank', [
        { method: 'CASH', amount_vnd: 45000 },
        { method: 'QR_TRANSFER', amount_vnd: 89999, reference: 'split-test-reference' },
      ]],
    ] as const)('reconciles %s through Sales detail and M-61 before and after retry', async (mode, payments) => {
      const { id } = await createAcceptanceProduct();
      await catalogRequest('POST', `/${id}/stock-in`, { quantity: 100, reference_id: randomUUID() });
      const now = Date.now();
      const localElapsed = (now + 7 * 3600000) % 86400000;
      // The bank transfer was saved offline earlier on the same business day.
      const createdAt = new Date(now - (mode === 'bank only' ? Math.min(120000, localElapsed) : 0)).toISOString();
      const date = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Ho_Chi_Minh' }).format(new Date(createdAt));
      const reports = app!.get(ReportsService);
      const before = await reports.cashflow(acceptedHouseholdId, date, date);
      const sale = {
        ...makeSale(mode === 'bank only' ? 83001 : 83002, createdAt, id),
        items: [{ product_id: id, qty: 3, unit_price_vnd: 45000 }],
        discount_vnd: 1,
        payments,
      };
      const first = await (await post([sale], acceptedHouseholdId)).json();
      const result = first.results[0];
      expect(result).toMatchObject({ status: 'SYNCED', duplicate: false });
      const get = (household: string) => fetch(`${baseUrl}/api/v1/sales/${result.sale_id}`, {
        headers: { Authorization: `Bearer ${token(household)}` },
      });
      const detailResponse = await get(acceptedHouseholdId);
      expect(detailResponse.status).toBe(200);
      const detail = await detailResponse.json();
      expect(detail).toMatchObject({
        id: result.sale_id,
        client_created_at: createdAt,
        discount_vnd: 1,
        total_vnd: 134999,
        items: [{ product_id: id, qty: 3, line_total_vnd: 135000 }],
      });
      expect(detail.payments).toHaveLength(payments.length);
      expect(detail.payments).toEqual(expect.arrayContaining(
        payments.map((payment) => ({ ...payment, reference: 'reference' in payment ? payment.reference : null })),
      ));
      expect((await get(householdId)).status).toBe(404);
      const ledger = await database!.query(
        `SELECT type, entry_date::text AS day, amount_vnd::int AS amount
         FROM public.ledger_entry WHERE household_id = $1 AND ref_id = $2 ORDER BY type`,
        [acceptedHouseholdId, result.sale_id],
      );
      expect(ledger.rows).toEqual(mode === 'bank only' ? [
        { type: 'BANK', day: date, amount: 134999 },
        { type: 'REVENUE', day: date, amount: 134999 },
      ] : [
        { type: 'BANK', day: date, amount: 89999 },
        { type: 'CASH', day: date, amount: 45000 },
        { type: 'REVENUE', day: date, amount: 134999 },
      ]);
      const after = await reports.cashflow(acceptedHouseholdId, date, date);
      expect(after.items).toEqual([{
        date, inflow_vnd: (before.items[0]?.inflow_vnd ?? 0) + 134999,
        outflow_vnd: before.items[0]?.outflow_vnd ?? 0,
        cash_inflow_vnd: (before.items[0]?.cash_inflow_vnd ?? 0) + (mode === 'bank only' ? 0 : 45000),
        cash_outflow_vnd: before.items[0]?.cash_outflow_vnd ?? 0,
        bank_inflow_vnd: (before.items[0]?.bank_inflow_vnd ?? 0) + (mode === 'bank only' ? 134999 : 89999),
        bank_outflow_vnd: before.items[0]?.bank_outflow_vnd ?? 0,
        other_inflow_vnd: before.items[0]?.other_inflow_vnd ?? 0,
        other_outflow_vnd: before.items[0]?.other_outflow_vnd ?? 0,
      }]);
      const retries = await Promise.all([post([sale], acceptedHouseholdId), post([sale], acceptedHouseholdId)]);
      for (const retry of retries) {
        expect((await retry.json()).results[0]).toMatchObject({
          sale_id: result.sale_id, status: 'SYNCED', duplicate: true,
        });
      }
      expect(await reports.cashflow(acceptedHouseholdId, date, date)).toEqual(after);
      expect(await (await get(acceptedHouseholdId)).json()).toEqual(detail);
      expect(await (await catalogRequest('GET', `/${id}/stock`)).json())
        .toMatchObject({ tracked: true, quantity: 97 });
    });

    it('rejects an unpaid or overpaid sale without acknowledging payment or persisting effects', async () => {
      const { id } = await createAcceptanceProduct();
      const sale = makeSale(83003, new Date().toISOString(), id);
      for (const amount_vnd of [89999, 90001]) {
        const response = await post([{
          ...sale, payments: [{ method: 'QR_TRANSFER', amount_vnd }],
        }], acceptedHouseholdId);
        expect((await response.json()).results[0]).toMatchObject({
          status: 'REJECTED', error: { error: { code: 'VALIDATION_FAILED' } },
        });
      }
      for (const invalid of [
        { ...sale, local_seq: 2147483648 },
        { ...sale, items: [{ ...sale.items[0], qty: 2147483648 }] },
        { ...sale, payments: [{ method: 'CASH', amount_vnd: -1 }] },
      ]) {
        expect((await post([invalid], acceptedHouseholdId)).status).toBe(400);
      }
      expect((await database!.query('SELECT id FROM public.sales WHERE household_id = $1 AND client_op_id = $2',
        [acceptedHouseholdId, sale.client_op_id])).rows).toEqual([]);
      expect(await (await catalogRequest('GET', `/${id}/stock`)).json())
        .toMatchObject({ tracked: false, quantity: null });
    });

    it.each(['sales', 'sale_items', 'payments'] as const)(
      'rolls back and can retry if the %s insert fails',
      async (table) => {
        const sequence = { sales: 83004, sale_items: 83005, payments: 83006 }[table];
        const { id } = await createAcceptanceProduct();
        await catalogRequest('POST', `/${id}/stock-in`, { quantity: 100, reference_id: randomUUID() });
        const sale = makeSale(sequence, new Date().toISOString(), id);
        // Only this synthetic operation is affected. Inject after the insert,
        // so even the row written by this statement must be rolled back.
        const identity = table === 'sales' ? 'NEW.client_op_id' :
          '(SELECT s.client_op_id FROM public.sales s WHERE s.id = NEW.sale_id)';
        const snapshot = async () => (await database!.query(
          `SELECT
             (SELECT count(*)::int FROM public.sales WHERE household_id = $1) AS sales,
             (SELECT count(*)::int FROM public.sale_items i JOIN public.sales s ON i.sale_id = s.id
                WHERE s.household_id = $1) AS items,
             (SELECT count(*)::int FROM public.payments p JOIN public.sales s ON p.sale_id = s.id
                WHERE s.household_id = $1) AS payments,
             (SELECT count(*)::int FROM public.ledger_entry WHERE household_id = $1) AS ledger,
             (SELECT count(*)::int FROM public.invoice_outbox WHERE household_id = $1) AS outbox,
             (SELECT count(*)::int FROM public.inventory_movements WHERE household_id = $1) AS inventory`,
          [acceptedHouseholdId],
        )).rows[0];
        const before = await snapshot();
        await database!.query(`
          CREATE FUNCTION public.test_sales_5d_insert_failure() RETURNS trigger LANGUAGE plpgsql AS $$
          BEGIN
            IF ${identity} = '${sale.client_op_id}'::uuid THEN
              RAISE EXCEPTION 'SALES_5D_TEST_INSERT_FAILURE';
            END IF;
            RETURN NEW;
          END
          $$;
          CREATE TRIGGER test_sales_5d_insert_failure AFTER INSERT ON public.${table}
          FOR EACH ROW EXECUTE FUNCTION public.test_sales_5d_insert_failure();
        `);
        try {
          expect((await post([sale], acceptedHouseholdId)).status).toBe(500);
          expect(await snapshot()).toEqual(before);
          expect(await (await catalogRequest('GET', `/${id}/stock`)).json()).toMatchObject({ quantity: 100 });
        } finally {
          await database!.query(`
            DROP TRIGGER test_sales_5d_insert_failure ON public.${table};
            DROP FUNCTION public.test_sales_5d_insert_failure();
          `);
        }
        const retry = await (await post([sale], acceptedHouseholdId)).json();
        expect(retry.results[0]).toMatchObject({ status: 'SYNCED', duplicate: false });
        expect(await (await catalogRequest('GET', `/${id}/stock`)).json()).toMatchObject({ quantity: 98 });
      },
    );

    describe('opt-in posting v2', () => {
      // Confirmed v2 snapshots are immutable. Keep these fixtures in the
      // disposable CI database, separate from the legacy fixture cleanup.
      const home = randomUUID();
      const importedHome = randomUUID();
      const importedProduct = randomUUID();
      const goods = randomUUID();
      const goods2 = randomUUID();
      const service = randomUUID();
      const other = randomUUID();
      const production = randomUUID();
      const rental = randomUUID();
      const digital = randomUUID();
      const initialFlag = process.env.SALES_POSTING_V2;

      beforeAll(async () => {
        process.env.SALES_POSTING_V2 = 'true';
        await database!.query(
          `INSERT INTO public.sales_accounting_config (household_id, sector_code, time_zone)
           VALUES ($1, 'PRODUCTION_TRANSPORT', 'Asia/Ho_Chi_Minh')`, [home],
        );
        for (const [id, sector] of [
          [goods, 'GOODS_DISTRIBUTION'], [goods2, 'GOODS_DISTRIBUTION'],
          [service, 'SERVICE'], [other, 'OTHER'],
          [production, 'PRODUCTION_TRANSPORT'], [rental, 'RENTAL_AGENT'], [digital, 'DIGITAL_CONTENT'],
        ]) {
          await database!.query(
            `INSERT INTO public.products (id, household_id, name, unit, price_vnd, sector_code)
             VALUES ($1, $2, 'Versioned fixture', 'item', 100, $3)`, [id, home, sector],
          );
          await app!.get(InventoryRepository).stockIn(home, id, 100, randomUUID());
        }
        await database!.query(`INSERT INTO public.sales_accounting_config
          (household_id, sector_code, time_zone)
          VALUES ($1, 'PRODUCTION_TRANSPORT', 'Asia/Ho_Chi_Minh')`, [importedHome]);
        await database!.query(`INSERT INTO public.products
          (id, household_id, name, unit, price_vnd, sector_code)
          VALUES ($1, $2, 'Imported-period fixture', 'item', 100, 'SERVICE')`,
          [importedProduct, importedHome]);
        await app!.get(InventoryRepository).stockIn(importedHome, importedProduct, 100, randomUUID());
      });

      afterAll(async () => {
        try {
          await database!.query('DELETE FROM public.invoice_outbox WHERE household_id = $1', [home]);
        } finally {
          if (initialFlag === undefined) delete process.env.SALES_POSTING_V2;
          else process.env.SALES_POSTING_V2 = initialFlag;
        }
      });

      function v2(sequence: number, products: string[], discount = 0) {
        return {
          ...makeSale(sequence, new Date().toISOString(), products[0]),
          posting_version: 2,
          items: products.map((product_id) => ({ product_id, product_version: 1, qty: 1, unit_price_vnd: 100 })),
          discount_vnd: discount,
          payments: [{ method: 'QR_TRANSFER', amount_vnd: products.length * 100 - discount }],
        };
      }

      const sync = async (sale: object, household = home) => {
        const response = await post([sale], household);
        expect(response.status).toBe(200);
        return (await response.json()).results[0];
      };

      it('posts immutable revisions, groups sectors and verifies mixed-payment replay without double counting', async () => {
        const sale = {
          ...v2(84001, [goods, goods2, service], 1),
          payments: [{ method: 'CASH', amount_vnd: 99 }, { method: 'QR_TRANSFER', amount_vnd: 130 }, { method: 'CARD', amount_vnd: 50 }, { method: 'CARD', amount_vnd: 20 }],
        };
        // Product changed after the offline order was created, before first sync.
        await database!.query(
          "UPDATE public.products SET version = 2, sector_code = 'SERVICE' WHERE household_id = $1 AND id = $2",
          [home, goods],
        );
        const [a, b] = await Promise.all([sync(sale), sync({ ...sale, payments: [...sale.payments].reverse() })]);
        expect([a.duplicate, b.duplicate].sort()).toEqual([false, true]);
        expect(a).toMatchObject({ status: 'SYNCED', sale_id: b.sale_id });
        const saleId = a.sale_id;
        const persisted = await database!.query(
          `SELECT s.posting_version, s.posting_entry_date::text AS day, s.total_vnd::int,
                  (SELECT count(*)::int FROM public.payments WHERE sale_id = s.id) AS payments,
                  (SELECT count(*)::int FROM public.invoice_outbox WHERE sale_id = s.id) AS outbox,
                  (SELECT count(*)::int FROM public.inventory_movements
                    WHERE household_id = s.household_id AND reference_id = s.id) AS stock_movements
           FROM public.sales s WHERE id = $1 AND household_id = $2`, [saleId, home],
        );
        const day = persisted.rows[0].day;
        expect(persisted.rows[0]).toMatchObject({
          posting_version: 2, total_vnd: 299, payments: 4, outbox: 1, stock_movements: 3,
        });
        const snapshots = await database!.query(
          `SELECT sector_code_snapshot AS sector, product_version_snapshot AS version,
                  allocated_discount_vnd::int AS discount, net_revenue_vnd::int AS net
           FROM public.sale_items WHERE sale_id = $1 ORDER BY line_no`, [saleId],
        );
        expect(snapshots.rows).toEqual([
          { sector: 'GOODS_DISTRIBUTION', version: 1, discount: 1, net: 99 },
          { sector: 'GOODS_DISTRIBUTION', version: 1, discount: 0, net: 100 },
          { sector: 'SERVICE', version: 1, discount: 0, net: 100 },
        ]);
        const ledger = await database!.query(
          `SELECT type, category, amount_vnd::int AS amount FROM public.ledger_entry
           WHERE household_id = $1 AND ref_id = $2 ORDER BY type, category, ref_type`, [home, saleId],
        );
        expect(ledger.rows).toEqual([
          { type: 'BANK', category: 'CARD', amount: 20 },
          { type: 'BANK', category: 'CARD', amount: 50 },
          { type: 'BANK', category: 'QR_TRANSFER', amount: 130 },
          { type: 'CASH', category: 'CASH', amount: 99 },
          { type: 'REVENUE', category: 'GOODS_DISTRIBUTION', amount: 199 },
          { type: 'REVENUE', category: 'SERVICE', amount: 100 },
        ]);
        expect(await app!.get(ReportsService).cashflow(home, day, day))
          .toEqual({ items: [{ date: day, inflow_vnd: 299, outflow_vnd: 0, cash_inflow_vnd: 99, cash_outflow_vnd: 0, bank_inflow_vnd: 130, bank_outflow_vnd: 0, other_inflow_vnd: 70, other_outflow_vnd: 0 }] });
        expect(await sync({ ...sale, tmp_number: 'changed' })).toMatchObject({ status: 'REJECTED' });
        expect(await sync({
          ...sale, posting_version: 1,
          items: sale.items.map(({ product_version: _version, ...item }) => item),
        })).toMatchObject({ status: 'REJECTED' });

        // Ledger revenue rows still match; corrupting one payment must fail replay.
        await database!.query(
          "UPDATE public.ledger_entry SET amount_vnd = 201 WHERE household_id = $1 AND ref_id = $2 AND type = 'BANK' AND ref_type = 'SALE_PAYMENT:3'",
          [home, saleId],
        );
        try {
          expect(await sync(sale)).toMatchObject({ status: 'REJECTED', error: { error: { code: 'CONFLICT' } } });
        } finally {
          await database!.query(
            "UPDATE public.ledger_entry SET amount_vnd = 130 WHERE household_id = $1 AND ref_id = $2 AND type = 'BANK' AND ref_type = 'SALE_PAYMENT:3'",
            [home, saleId],
          );
        }
        expect(await sync(sale)).toMatchObject({ status: 'SYNCED', sale_id: saleId, duplicate: true });
        expect(await app!.get(InventoryRepository).getBalance(home, goods)).toBe(99);
        // Use the existing aggregate snapshot contract only, without applying tax parameters.
        const snapshotSchema = await readFile('migrations/proposals/tax-draft-snapshot.sql', 'utf8');
        await database!.transaction(async (client) => {
          const { rows: [schema] } = await client.query("SELECT to_regclass('public.tax_draft_snapshot') AS snapshot");
          if (!schema.snapshot) await client.query(snapshotSchema);
        });
        const period = randomUUID();
        await database!.query(
          'INSERT INTO tax_period (id, household_id, label, start_date, end_date) VALUES ($1,$2,$3,$4,$4)',
          [period, home, '5F aggregate snapshot', day],
        );
        const tax = new TaxPeriodService(database!, new LedgerSummaryService(database!));
        const snapshot = await tax.prepareSnapshot(home, period);
        expect(await tax.readSnapshot(home, snapshot.id)).toMatchObject({ stale: false, totals: { revenue_vnd: 299 } });
        process.env.SALES_POSTING_V2 = 'false';
        try {
          expect(await sync(sale)).toMatchObject({ status: 'SYNCED', sale_id: saleId, duplicate: true });
        } finally {
          process.env.SALES_POSTING_V2 = 'true';
        }

        const key = randomUUID();
        for (const stage of ['Ledger', 'Inventory', 'Outbox']) {
          const failure = stage === 'Ledger'
            ? jest.spyOn(app!.get(LedgerService), 'reverseSale')
            : stage === 'Inventory'
              ? jest.spyOn(app!.get(InventoryRepository), 'returnCanceledSale')
              : jest.spyOn(app!.get(InvoiceOutboxRepository), 'suppressUnsent');
          failure.mockRejectedValueOnce(new Error(`TEST_CANCEL_ROLLBACK_${stage}`));
          try {
            expect((await cancel(saleId, key, home)).status).toBe(500);
            expect(await app!.get(InventoryRepository).getBalance(home, goods)).toBe(99);
            expect(await app!.get(ReportsService).cashflow(home, day, day))
              .toEqual({ items: [{ date: day, inflow_vnd: 299, outflow_vnd: 0, cash_inflow_vnd: 99, cash_outflow_vnd: 0, bank_inflow_vnd: 130, bank_outflow_vnd: 0, other_inflow_vnd: 70, other_outflow_vnd: 0 }] });
          } finally {
            failure.mockRestore();
          }
        }
        expect((await cancel(saleId, key, home)).status).toBe(200);
        expect(await sync(sale)).toMatchObject({ status: 'CANCELED', sale_id: saleId, duplicate: true });
        const reversed = await database!.query(
          `SELECT r.type, r.category, r.amount_vnd::int AS amount
           FROM ledger_entry r JOIN ledger_entry o ON r.ref_id=o.id::text AND r.household_id=o.household_id
           WHERE o.household_id=$1 AND o.ref_id=$2 AND r.ref_type='SALE_REVERSAL' ORDER BY r.type, r.category, o.ref_type`, [home, saleId],
        );
        expect(reversed.rows).toEqual(ledger.rows.map((row) => ({ ...row, amount: -row.amount })));
        expect(await app!.get(InventoryRepository).getBalance(home, goods)).toBe(100);
        expect(await app!.get(ReportsService).cashflow(home, day, day))
          .toEqual({ items: [{ date: day, inflow_vnd: 299, outflow_vnd: 299, cash_inflow_vnd: 99, cash_outflow_vnd: 99, bank_inflow_vnd: 130, bank_outflow_vnd: 130, other_inflow_vnd: 70, other_outflow_vnd: 70 }] });
        expect(await tax.readSnapshot(home, snapshot.id)).toMatchObject({
          stale: true, stale_reasons: ['LEDGER_REVISION_CHANGED'], totals: { revenue_vnd: 299 },
        });
        expect(await tax.prepareSnapshot(home, period)).toMatchObject({ totals: { revenue_vnd: 0 } });
      });

      it('replays a historical grouped v2 fixture without accepting grouped rows for new sales', async () => {
        const sale = {
          ...v2(84100, [goods2, service]),
          payments: [{ method: 'QR_TRANSFER', amount_vnd: 150 }, { method: 'CARD', amount_vnd: 50 }],
        };
        const accepted = await sync(sale);
        expect(accepted.status).toBe('SYNCED');
        const args = [home, accepted.sale_id];
        // Synthesize the pre-024 on-disk layout for this isolated fixture only.
        await database!.transaction(async (client) => {
          await client.query("DELETE FROM ledger_entry WHERE household_id=$1 AND ref_id=$2 AND ref_type='SALE_PAYMENT:2'", args);
          await client.query("UPDATE ledger_entry SET amount_vnd=200,category=NULL WHERE household_id=$1 AND ref_id=$2 AND ref_type='SALE_PAYMENT'", args);
        });
        expect(await sync(sale)).toMatchObject({ status: 'REJECTED' });
        await database!.transaction(async (client) => {
          await client.query('ALTER TABLE sales DISABLE TRIGGER sales_posting_identity_immutable');
          await client.query('UPDATE sales SET posting_payment_layout=NULL WHERE household_id=$1 AND id=$2', args);
          await client.query('ALTER TABLE sales ENABLE TRIGGER sales_posting_identity_immutable');
        });
        expect(await sync(sale)).toMatchObject({ status: 'SYNCED', duplicate: true, sale_id: accepted.sale_id });
        expect((await cancel(accepted.sale_id, randomUUID(), home)).status).toBe(200);
      });

      it('keeps one zero revenue marker for a fully discounted single-sector sale and never invoices it', async () => {
        const sale = v2(84002, [service], 100);
        const result = await sync(sale);
        expect(result).toMatchObject({ status: 'SYNCED', duplicate: false });
        const ledger = await database!.query(
          `SELECT type, category, amount_vnd::int AS amount FROM public.ledger_entry
           WHERE household_id = $1 AND ref_id = $2`, [home, result.sale_id],
        );
        expect(ledger.rows).toEqual([{ type: 'REVENUE', category: 'SERVICE', amount: 0 }]);
        expect((await database!.query('SELECT sale_id FROM public.invoice_outbox WHERE sale_id = $1',
          [result.sale_id])).rows).toEqual([]);
        expect(await sync(sale)).toMatchObject({ sale_id: result.sale_id, duplicate: true });
      });

      it('blocks FR-08 after a bank-only full Ledger refund and does not restock', async () => {
        const sale = {
          ...v2(84012, [service]),
          payments: [{ method: 'QR_TRANSFER', amount_vnd: 100 }],
        };
        const result = await sync(sale);
        expect(result.status).toBe('SYNCED');
        const { rows: [original] } = await database!.query(
          'SELECT posting_entry_date::text AS day FROM public.sales WHERE id=$1', [result.sale_id],
        );
        const stockBefore = await app!.get(InventoryRepository).getBalance(home, service);
        const refund = {
          refund_id: randomUUID(), sale_id: result.sale_id, entry_date: original.day, amount_vnd: 100,
          sector_amounts: [{ sector_code: 'SERVICE', amount_vnd: 100 }],
          payments: [{ method: 'QR_TRANSFER' as const, amount_vnd: 100 }], reason: 'Ledger-only test fixture',
        };
        const ledger = app!.get(LedgerService);
        expect(await ledger.refundSale(home, refund)).toEqual({ duplicate: false });
        expect((await cancel(result.sale_id, randomUUID(), home)).status).toBe(409);
        expect(await ledger.refundSale(home, refund)).toEqual({ duplicate: true });
        expect(await app!.get(InventoryRepository).getBalance(home, service)).toBe(stockBefore);
        const state = await database!.query(
          `SELECT s.status, o.status AS outbox, c.sale_id AS cancellation
           FROM sales s JOIN invoice_outbox o ON o.sale_id=s.id
           LEFT JOIN sales_cancellations c ON c.sale_id=s.id WHERE s.id=$1`, [result.sale_id],
        );
        expect(state.rows).toEqual([{ status: 'SYNCED', outbox: 'PENDING', cancellation: null }]);
      });

      it('does not cancel if an invoice worker has claimed the job', async () => {
        const result = await sync(v2(84013, [service]));
        expect(result.status).toBe('SYNCED');
        await database!.query("UPDATE invoice_outbox SET status='PROCESSING', attempts=1 WHERE sale_id=$1", [result.sale_id]);
        expect((await cancel(result.sale_id, randomUUID(), home)).status).toBe(409);
        expect((await database!.query('SELECT status FROM sales WHERE id=$1', [result.sale_id])).rows)
          .toEqual([{ status: 'SYNCED' }]);
      });

      it('keeps missing and foreign revisions in review without booking them', async () => {
        for (const [sale, reason] of [
          [{ ...v2(84003, [goods]), items: [{ ...v2(84003, [goods]).items[0], product_version: 99 }] },
            'SECTOR_SNAPSHOT_UNVERIFIED'],
          [v2(84004, [acceptedProductId]), 'SECTOR_SNAPSHOT_UNVERIFIED'],
          [{ ...v2(84006, [goods]), client_created_at: '2000-01-01T00:00:00Z' }, 'CROSS_DAY'],
        ] as const) {
          const review = await sync(sale);
          expect(review).toMatchObject({ status: 'PENDING_REVIEW', reason, duplicate: false });
          expect(await sync(sale)).toMatchObject({ review_id: review.review_id, duplicate: true });
          expect((await database!.query('SELECT id FROM public.sales WHERE household_id = $1 AND client_op_id = $2',
            [home, sale.client_op_id])).rows).toEqual([]);
        }
      });

      it.each(['Ledger', 'Inventory', 'Outbox'] as const)('rolls back v2 Sales and all effects if %s fails', async (stage) => {
        const sequence = { Ledger: 84007, Inventory: 84008, Outbox: 84009 }[stage];
        const sale = v2(sequence, [goods2, service]);
        const count = async () => (await database!.query(
          `SELECT
             (SELECT count(*)::int FROM public.sales WHERE household_id=$1) AS sales,
             (SELECT count(*)::int FROM public.sale_items i JOIN public.sales s ON s.id=i.sale_id
               WHERE s.household_id=$1) AS items,
             (SELECT count(*)::int FROM public.payments p JOIN public.sales s ON s.id=p.sale_id
               WHERE s.household_id=$1) AS payments,
             (SELECT count(*)::int FROM public.ledger_entry WHERE household_id=$1) AS ledger,
             (SELECT count(*)::int FROM public.inventory_movements WHERE household_id=$1) AS stock,
             (SELECT count(*)::int FROM public.invoice_outbox WHERE household_id=$1) AS outbox`, [home],
        )).rows[0];
        const before = await count();
        const fault = new Error('TEST_V2_POSTING_ROLLBACK');
        const failure = stage === 'Ledger'
          ? jest.spyOn(app!.get(LedgerService), 'recordSale').mockRejectedValueOnce(fault)
          : stage === 'Inventory'
            ? jest.spyOn(app!.get(InventoryRepository), 'recordAcceptedSale').mockRejectedValueOnce(fault)
            : jest.spyOn(app!.get(InvoiceOutboxRepository), 'enqueue').mockRejectedValueOnce(fault);
        try {
          expect((await post([sale], home)).status).toBe(500);
          expect(await count()).toEqual(before);
        } finally {
          failure.mockRestore();
        }
        expect(await sync(sale)).toMatchObject({ status: 'SYNCED', duplicate: false });
      });

      it('refunds mixed-payment v2 by original sector without restocking when no goods return', async () => {
        const sale = {
          ...v2(84014, [goods, service]),
          payments: [{ method: 'CASH', amount_vnd: 70 }, { method: 'QR_TRANSFER', amount_vnd: 80 }, { method: 'CARD', amount_vnd: 50 }],
        };
        const result = await sync(sale);
        expect(result.status).toBe('SYNCED');
        const { rows: [original] } = await database!.query(
          'SELECT posting_entry_date::text AS day FROM public.sales WHERE id=$1', [result.sale_id],
        );
        const stock = await app!.get(InventoryRepository).getBalance(home, goods);
        const tax = new TaxPeriodService(database!, new LedgerSummaryService(database!));
        const period = randomUUID();
        await database!.query(
          "INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,$2,'5H refund snapshot',$3,$3)",
          [period, home, original.day],
        );
        const before = await tax.prepareSnapshot(home, period);
        const reports = app!.get(ReportsService);
        const profit = await reports.dailyProfit(home, original.day);
        const cashflow = (await reports.cashflow(home, original.day, original.day)).items[0];
        const topBefore = await reports.topProducts(home, original.day, original.day, 50);
        await withRefundSandbox(async () => {
          const response = await refundRequest(result.sale_id, { amount_vnd: 200, reason: 'No goods returned' }, randomUUID(), home);
          expect(response.status).toBe(201);
          const refund = await response.json();
          expect(refund).toMatchObject({
            returned_items: [],
            sector_amounts: [{ sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 100 }, { sector_code: 'SERVICE', amount_vnd: 100 }],
            payments: [{ method: 'CARD', amount_vnd: 50 }, { method: 'CASH', amount_vnd: 70 }, { method: 'QR_TRANSFER', amount_vnd: 80 }],
          });
          expect((await database!.query('SELECT 1 FROM inventory_movements WHERE household_id=$1 AND reference_id=$2',
            [home, refund.refund_id])).rows).toEqual([]);
          const entries = await database!.query(
            `SELECT type,category,amount_vnd::int AS amount FROM ledger_entry
             WHERE household_id=$1 AND ref_id=$2 ORDER BY type,category`, [home, refund.refund_id],
          );
          expect(entries.rows).toEqual([
            { type: 'BANK', category: null, amount: -130 }, { type: 'CASH', category: null, amount: -70 },
            { type: 'REVENUE', category: 'GOODS_DISTRIBUTION', amount: -100 },
            { type: 'REVENUE', category: 'SERVICE', amount: -100 },
          ]);
        });
        expect(await app!.get(InventoryRepository).getBalance(home, goods)).toBe(stock);
        const topAfter = await reports.topProducts(home, original.day, original.day, 50);
        for (const productId of [goods, service]) {
          const beforeRefund = topBefore.items.find(item => item.product_id === productId)!;
          const afterRefund = topAfter.items.find(item => item.product_id === productId);
          expect(afterRefund?.qty ?? 0).toBe(beforeRefund.qty - 1);
          expect(afterRefund?.revenue_vnd ?? 0).toBe(beforeRefund.revenue_vnd - 100);
        }
        expect((await reports.dailyProfit(home, original.day)).revenue_vnd).toBe(profit.revenue_vnd - 200);
        expect((await reports.dailyProfit(home, original.day)).profit_vnd).toBe(profit.profit_vnd - 200);
        expect((await reports.cashflow(home, original.day, original.day)).items[0])
          .toMatchObject({ inflow_vnd: cashflow.inflow_vnd, outflow_vnd: cashflow.outflow_vnd + 200 });
        expect(await tax.readSnapshot(home, before.id)).toMatchObject({ stale: true, stale_reasons: ['LEDGER_REVISION_CHANGED'] });
        expect(await tax.prepareSnapshot(home, period)).toMatchObject({ totals: { revenue_vnd: before.totals.revenue_vnd - 200 } });
      });

      it('posts immutable snapshots and revenue for all six BA sectors including OTHER', async () => {
        const sale = v2(84005, [goods, service, production, rental, digital, other], 1);
        const accepted = await sync(sale);
        expect(accepted).toMatchObject({ status: 'SYNCED', duplicate: false });
        const sectors = await database!.query(
          `SELECT category, amount_vnd::int AS amount FROM ledger_entry
           WHERE household_id=$1 AND ref_id=$2 AND type='REVENUE' ORDER BY category`, [home, accepted.sale_id],
        );
        expect(sectors.rows).toEqual([
          { category: 'DIGITAL_CONTENT', amount: 100 },
          { category: 'GOODS_DISTRIBUTION', amount: 99 },
          { category: 'OTHER', amount: 100 },
          { category: 'PRODUCTION_TRANSPORT', amount: 100 },
          { category: 'RENTAL_AGENT', amount: 100 },
          { category: 'SERVICE', amount: 100 },
        ]);
        const snapshots = await database!.query(
          `SELECT sector_code_snapshot AS category, net_revenue_vnd::int AS amount FROM sale_items
           WHERE sale_id=$1 ORDER BY sector_code_snapshot`, [accepted.sale_id],
        );
        expect(snapshots.rows).toEqual(sectors.rows);
        expect(await sync(sale)).toMatchObject({ sale_id: accepted.sale_id, duplicate: true });
      });

      const currentDay = () => new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Ho_Chi_Minh' }).format(new Date());
      const importCurrentMonth = (reference: string) => {
        const day = currentDay();
        return database!.transaction(client => importPriorDeclaration(client,
          { household_id: importedHome, role: 'OWNER', sub: 'integration-owner' },
          { tax_year: Number(day.slice(0, 4)), filing_period: 'MONTH',
            period_number: Number(day.slice(5, 7)), revenue_by_sector: { GOODS_DISTRIBUTION: 0 },
            eligible_expense_vnd: 0, vat_declared_vnd: 0, pit_declared_vnd: 0,
            declaration_reference: reference }, randomUUID()));
      };
      const postPreviousMonth = async (sequence: number) => {
        const day = currentDay();
        const instant = Date.UTC(Number(day.slice(0, 4)), Number(day.slice(5, 7)) - 2, 15, 5);
        jest.useFakeTimers({ now: instant, doNotFake: ['setTimeout', 'clearTimeout',
          'setInterval', 'clearInterval', 'setImmediate', 'clearImmediate', 'nextTick',
          'queueMicrotask', 'hrtime', 'performance'] });
        try { return await sync(v2(sequence, [importedProduct]), importedHome); }
        finally { jest.useRealTimers(); }
      };

      it('routes an officially imported period to one stable offline review', async () => {
        const sale = v2(84992, [importedProduct]);
        const prior = await importCurrentMonth('sales-sync-period-lock-test');
        try {
          const firstResponse = await post([sale], importedHome);
          expect(firstResponse.status).toBe(200);
          const first = (await firstResponse.json()).results[0];
          expect(first).toMatchObject({ status: 'PENDING_REVIEW', reason: 'CLOSED_PERIOD', duplicate: false });
          const retryResponse = await post([sale], importedHome);
          expect(retryResponse.status).toBe(200);
          const retry = (await retryResponse.json()).results[0];
          expect(retry).toMatchObject({ status: 'PENDING_REVIEW', reason: 'CLOSED_PERIOD',
            review_id: first.review_id, duplicate: true });
          const rows = await database!.query(`SELECT
            (SELECT count(*)::int FROM sales WHERE household_id=$1 AND client_op_id=$2) AS sales,
            (SELECT count(*)::int FROM sales_sync_review WHERE household_id=$1 AND client_op_id=$2) AS reviews`,
            [importedHome, sale.client_op_id]);
          expect(rows.rows[0]).toEqual({ sales: 0, reviews: 1 });
          await expect(database!.transaction(client => assertOpen(client, importedHome, currentDay())))
            .rejects.toMatchObject({ status: 409 });
          await expect(database!.transaction(client => assertOpen(client, randomUUID(), currentDay())))
            .resolves.toBeUndefined();
        } finally {
          await database!.query('DELETE FROM tax_prior_declaration WHERE id=$1', [prior.id]);
        }
      });

      it('returns PERIOD_LOCKED for full refund in an officially imported current period', async () => {
        const posted = await postPreviousMonth(84993);
        expect(posted.status).toBe('SYNCED');
        const prior = await importCurrentMonth('refund-period-lock-test');
        try {
          const key = randomUUID();
          await withRefundSandbox(async () => {
            for (let attempt = 0; attempt < 2; attempt++) {
              const response = await refundRequest(posted.sale_id,
                { amount_vnd: 100, reason: 'Prior-month sale' }, key, importedHome);
              expect(response.status).toBe(409);
              expect(await response.json()).toMatchObject({ error: { code: 'PERIOD_LOCKED' } });
            }
          });
          const state = await database!.query(`SELECT s.status,
            (SELECT count(*)::int FROM sales_full_refunds WHERE sale_id=s.id) AS refunds,
            (SELECT count(*)::int FROM ledger_entry WHERE household_id=s.household_id AND ref_type='SALE_REFUND') AS refund_entries,
            (SELECT status FROM invoice_outbox WHERE sale_id=s.id) AS invoice_job
            FROM sales s WHERE id=$1`, [posted.sale_id]);
          expect(state.rows[0]).toMatchObject({ status: 'SYNCED', refunds: 0,
            refund_entries: 0, invoice_job: 'PENDING' });
        } finally {
          await database!.query('DELETE FROM tax_prior_declaration WHERE id=$1', [prior.id]);
        }
      });

      it('can cancel a prior-month sale while the current month is imported', async () => {
        const posted = await postPreviousMonth(84994);
        expect(posted.status).toBe('SYNCED');
        const prior = await importCurrentMonth('cancel-prior-month-test');
        try {
          const key = randomUUID();
          expect((await cancel(posted.sale_id, key, importedHome)).status).toBe(200);
          expect((await cancel(posted.sale_id, key, importedHome)).status).toBe(200);
          const state = await database!.query(`SELECT s.status,
            (SELECT count(*)::int FROM sales_cancellations WHERE sale_id=s.id) AS cancellations,
            (SELECT status FROM invoice_outbox WHERE sale_id=s.id) AS invoice_job
            FROM sales s WHERE id=$1`, [posted.sale_id]);
          expect(state.rows[0]).toMatchObject({ status: 'CANCELED', cancellations: 1,
            invoice_job: 'SUPPRESSED' });
        } finally {
          await database!.query('DELETE FROM tax_prior_declaration WHERE id=$1', [prior.id]);
        }
      });
      it('routes a v2 sale in a locked tax period to review without a financial posting', async () => {
        const sale = v2(84010, [service]);
        const alreadyPosted = await sync(v2(84011, [service]));
        expect(alreadyPosted.status).toBe('SYNCED');
        const day = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Ho_Chi_Minh' })
          .format(new Date(sale.client_created_at));
        const parameterId = randomUUID();
        const lockedPeriodId = randomUUID();
        await database!.query(
          `INSERT INTO public.tax_param_set (id, version, effective_from, status, payload)
           VALUES ($1, $2, $3, 'DRAFT_UNVERIFIED', '{}'::jsonb)`,
          [parameterId, `5e-fixture-${parameterId}`, day],
        );
        await database!.query(
          `INSERT INTO public.tax_period (id, household_id, label, start_date, end_date, status, param_set_id, vat_vnd, pit_vnd)
           VALUES ($1, $2, '5E locked test', $3, $3, 'CONFIRMED', $4, 0, 0)`,
          [lockedPeriodId, home, day, parameterId],
        );
        const locked = await cancel(alreadyPosted.sale_id, randomUUID(), home);
        expect(locked.status).toBe(409);
        expect(await locked.json()).toMatchObject({ message: 'Tax period is locked' });
        await withRefundSandbox(async () => {
          const refund = await refundRequest(alreadyPosted.sale_id, { amount_vnd: 100, reason: 'Locked' }, randomUUID(), home);
          expect(refund.status).toBe(409);
          expect(await refund.json()).toMatchObject({ error: { code: 'PERIOD_LOCKED' } });
        });
        expect((await database!.query('SELECT status FROM public.sales WHERE id=$1', [alreadyPosted.sale_id])).rows)
          .toEqual([{ status: 'SYNCED' }]);
        const review = await sync(sale);
        expect(review).toMatchObject({ status: 'PENDING_REVIEW', reason: 'CLOSED_PERIOD', duplicate: false });
        expect(await sync(sale)).toMatchObject({ review_id: review.review_id, duplicate: true });
        expect((await database!.query('SELECT id FROM public.sales WHERE household_id=$1 AND client_op_id=$2',
          [home, sale.client_op_id])).rows).toEqual([]);
      });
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
  'DELETE FROM public.sales_cancellations WHERE household_id = $1',
  [acceptedHouseholdId],
);
await client.query(
  'DELETE FROM public.sales_refund_payments WHERE refund_id IN (SELECT refund_id FROM public.sales_full_refunds WHERE household_id=$1)',
  [acceptedHouseholdId],
);
await client.query('DELETE FROM public.sales_full_refunds WHERE household_id=$1', [acceptedHouseholdId]);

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
