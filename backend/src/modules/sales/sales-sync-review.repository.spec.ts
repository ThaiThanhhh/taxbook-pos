
import { jest } from '@jest/globals';
import {
  BadRequestException,
  ConflictException,
  ServiceUnavailableException,
} from '@nestjs/common';

import type {
  Database,
  SqlClient,
} from '../../common/database';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import { SalesSyncReviewRepository } from './sales-sync-review.repository';

describe('SalesSyncReviewRepository', () => {
  const originalUrl = process.env.DATABASE_URL;

  const sale = {
    client_op_id: '00000000-0000-4000-8000-000000000001',
    local_seq: 1,
    client_created_at: '2026-11-29T16:50:00.000Z',
    items: [
      {
        product_id: 'product-001',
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

  const existingRow = {
    id: 'review-001',
    client_op_id: sale.client_op_id,
    device_id: 'device-001',
    local_seq: 1,
    status: 'PENDING_REVIEW',
    reason: 'CROSS_DAY',
    payload_matches: true,
  };

  beforeEach(() => {
    process.env.DATABASE_URL =
      'postgresql://test:test@127.0.0.1:5432/taxbook_sales_test';
  });

  afterEach(() => {
    if (originalUrl === undefined) {
      delete process.env.DATABASE_URL;
    } else {
      process.env.DATABASE_URL = originalUrl;
    }
  });

function setup(options: {
  actualDb?: string;
  inserted?: boolean;
  existing?: typeof existingRow | null;
  salesExists?: boolean;
} = {}) {
  const {
    actualDb = 'taxbook_sales_test',
    inserted = true,
    existing = existingRow,
    salesExists = false,
  } = options;
    const query = jest.fn(
      async (sql: string, _params?: unknown[]) => {
        if (sql.includes('current_database()')) {
          return { rows: [{ db: actualDb }] };
        }

    // Giả lập kiểm tra đơn đã có trong bảng Sales.
    if (/FROM public\.sales\s+WHERE/.test(sql)) {
      return {
        rows: salesExists ? [{ exists: 1 }] : [],
      };
    }

        if (sql.includes('INSERT INTO public.sales_sync_review')) {
          return {
            rows: inserted
              ? [{
                  id: 'review-001',
                  status: 'PENDING_REVIEW',
                  reason: 'CROSS_DAY',
                }]
              : [],
          };
        }

        if (sql.includes('FROM public.sales_sync_review')) {
          return { rows: existing ? [existing] : [] };
        }

        return { rows: [] };
      },
    );

    const database = {
      transaction: (
        work: (client: SqlClient) => Promise<unknown>,
      ) => work({ query } as unknown as SqlClient),
    } as unknown as Database;

    return {
      repository: new SalesSyncReviewRepository(database),
      query,
    };
  }

  it('Lưu đơn mới cần đối soát', async () => {
    const { repository, query } = setup();

    const result = await repository.savePending(
      'household-001',
      'device-001',
      sale,
      'CROSS_DAY',
    );

    expect(result).toEqual({
      review_id: 'review-001',
      status: 'PENDING_REVIEW',
      reason: 'CROSS_DAY',
      duplicate: false,
    });

    expect(
      query.mock.calls.some(([sql]) =>
        sql.includes('INSERT INTO public.sales_sync_review'),
      ),
    ).toBe(true);
  });

  it('Gửi lại cùng đơn thì không tạo bản ghi mới', async () => {
    const { repository } = setup({
      inserted: false,
      existing: existingRow,
    });

    const result = await repository.savePending(
      'household-001',
      'device-001',
      sale,
      'CROSS_DAY',
    );

    expect(result).toMatchObject({
      review_id: 'review-001',
      status: 'PENDING_REVIEW',
      duplicate: true,
    });
  });

  it('Từ chối đơn trùng nhưng payload khác', async () => {
    const { repository } = setup({
      inserted: false,
      existing: {
        ...existingRow,
        payload_matches: false,
      },
    });

    await expect(
      repository.savePending(
        'household-001',
        'device-001',
        sale,
        'CROSS_DAY',
      ),
    ).rejects.toThrow(ConflictException);
  });

  it('Từ chối local_seq trùng với mã đơn khác', async () => {
    const { repository } = setup({
      inserted: false,
      existing: {
        ...existingRow,
        client_op_id:
          '00000000-0000-4000-8000-000000000099',
      },
    });

    await expect(
      repository.savePending(
        'household-001',
        'device-001',
        sale,
        'CROSS_DAY',
      ),
    ).rejects.toThrow(ConflictException);
  });

  it('Không cho phép kết nối database chính dt13', async () => {
    process.env.DATABASE_URL =
      'postgresql://test:test@127.0.0.1:5432/dt13';

    const { repository, query } = setup();

    await expect(
      repository.savePending(
        'household-001',
        'device-001',
        sale,
        'CROSS_DAY',
      ),
    ).rejects.toThrow(ServiceUnavailableException);

    expect(query).not.toHaveBeenCalled();
  });

  it('Từ chối nếu database thực tế không phải sandbox', async () => {
    const { repository, query } = setup({
      actualDb: 'dt13',
    });

    await expect(
      repository.savePending(
        'household-001',
        'device-001',
        sale,
        'CROSS_DAY',
      ),
    ).rejects.toThrow(ServiceUnavailableException);

    expect(
      query.mock.calls.some(([sql]) =>
        sql.includes('INSERT INTO public.sales_sync_review'),
      ),
    ).toBe(false);
  });

  it('Từ chối hộ kinh doanh không hợp lệ', async () => {
    const { repository, query } = setup();

    await expect(
      repository.savePending(
        '',
        'device-001',
        sale,
        'CROSS_DAY',
      ),
    ).rejects.toThrow(BadRequestException);

    expect(query).not.toHaveBeenCalled();
  });

  // BÀI TEST MỚI: Chống trùng xuyên hai bảng.
  it('Không lưu đơn chờ nếu đơn đã tồn tại trong Sales', async () => {
    const { repository, query } = setup({
      salesExists: true,
    });

    await expect(
      repository.savePending(
        'household-001',
        'device-001',
        sale,
        'CROSS_DAY',
      ),
    ).rejects.toThrow(ConflictException);

    // Không được INSERT thêm vào bảng đối soát.
    expect(
      query.mock.calls.some(([sql]) =>
        sql.includes('INSERT INTO public.sales_sync_review'),
      ),
    ).toBe(false);
  });

  // TEST 1: Flutter gửi lại đơn đang chờ đối soát.
  it('Tìm thấy đơn đang chờ đối soát khi Flutter gửi lại', async () => {
    const { repository } = setup({
      existing: existingRow,
    });

    const result = await repository.findExistingReview(
      'household-001',
      'device-001',
      sale,
    );

    expect(result).toEqual({
      review_id: 'review-001',
      status: 'PENDING_REVIEW',
      reason: 'CROSS_DAY',
      duplicate: true,
    });
  });

  // TEST 2: Đơn chưa có trong bảng đối soát.
  it('Trả về null nếu không có đơn chờ đối soát', async () => {
    const { repository } = setup({
      existing: null,
    });

    const result = await repository.findExistingReview(
      'household-001',
      'device-001',
      sale,
    );

    expect(result).toBeNull();
  });

  // TEST 3: Cùng mã đơn nhưng dữ liệu đã thay đổi.
  it('Từ chối đơn chờ đối soát có payload khác', async () => {
    const { repository } = setup({
      existing: {
        ...existingRow,
        payload_matches: false,
      },
    });
    await expect(
      repository.findExistingReview(
        'household-001',
        'device-001',
        sale,
      ),
    ).rejects.toThrow(ConflictException);
  });
});