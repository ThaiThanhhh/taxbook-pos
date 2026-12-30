import type { InvoiceOutboxRepository } from '../invoice/invoice-outbox.repository';
import 'reflect-metadata';
import type { InventoryRepository } from '../catalog/inventory.repository';
import {
  jest,
  beforeEach,
  afterEach,
} from '@jest/globals';
import {
  BadRequestException,
  ConflictException,
} from '@nestjs/common';
import { SalesOfflineRoutingService } from './sales-offline-routing.service';

import type {
  SalesSyncReviewRepository,
} from './sales-sync-review.repository';

import type {
  SalesAccountingContextService,
} from './sales-accounting-context.service';

import { SalesPostingService } from './sales-posting.service';
import { SalesService } from './sales.service';
import { PaymentMethod } from './dto/sync-sales.dto';

import type { SalesRepository } from './sales.repository';
import type {
  SalesLedgerAdapter,
  SaleLedgerContext,
} from './sales-ledger.adapter';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import type { SqlClient } from '../../common/database';

describe('SalesPostingService - syncAcceptedSalesBatch', () => {
  beforeEach(() => {
  jest.useFakeTimers();

  jest.setSystemTime(
    new Date('2026-11-02T06:00:00Z'),
  );
});

afterEach(() => {
  jest.useRealTimers();
});
  // Dữ liệu đơn hàng dùng trong kiểm thử
  function makeSale(localSeq: number): SyncSaleDto {
    return {
      client_op_id:
        `00000000-0000-4000-8000-${String(localSeq).padStart(12, '0')}`,
      local_seq: localSeq,
      client_created_at: '2026-11-02T05:12:44Z',
      items: [
        {
          product_id: 'p-001',
          qty: 2,
          unit_price_vnd: 45000,
        },
      ],
      discount_vnd: 0,
      payments: [
        {
          method: PaymentMethod.CASH,
          amount_vnd: 90000,
        },
      ],
    };
  }

  // Giả lập thông tin kế toán do backend cung cấp
  const resolveAccountingContext = async (
    _sale: SyncSaleDto,
  ): Promise<
    Pick<SaleLedgerContext, 'entryDate' | 'sectorCode'>
  > => ({
    entryDate: '2026-11-02',
    sectorCode: 'GOODS_DISTRIBUTION',
  });

  function setup() {
    const client = {
      query: jest.fn(async () => ({ rows: [] })),
    } as unknown as SqlClient;

    // Mock Adapter ghi Ledger
    const recordAcceptedSale = jest.fn(
      async (
        _client: SqlClient,
        _saleId: string,
        _sale: SyncSaleDto,
        _totalVnd: number,
        _context: SaleLedgerContext,
      ) => ({ duplicate: false }),
    );

    // Mock Repository lưu Sales
    const createSale = jest.fn(
      async (
        _householdId: string,
        _deviceId: string,
        sale: SyncSaleDto,
        _amounts: {
          totalVnd: number;
          discountVnd: number;
        },
        onAccepted?: (
          client: SqlClient,
          saleId: string,
        ) => Promise<void>,
      ) => {
        const saleId = `sale-${sale.local_seq}`;

        if (onAccepted) {
          await onAccepted(client, saleId);
        }

        return {
          sale_id: saleId,
          status: 'SYNCED',
          duplicate: false,
        };
      },
    );

    const findExistingForSync = jest.fn<
      (
        householdId: string,
        deviceId: string,
        sale: SyncSaleDto,
      ) => Promise<{
        sale_id: string;
        status: string;
        duplicate: true;
      } | null>
    >(async () => null);

  const repository = {
  createSale,
  findExistingForSync,
} as unknown as SalesRepository;

    const adapter = {
      recordAcceptedSale,
    } as unknown as SalesLedgerAdapter;
const salesService = new SalesService(repository);

// Giả lập truy vấn đơn đang chờ đối soát.
const findExistingReview =
  jest.fn<SalesSyncReviewRepository['findExistingReview']>()
    .mockResolvedValue(null);

// Giả lập lưu đơn chờ đối soát.
const savePending =
  jest.fn<SalesSyncReviewRepository['savePending']>()
    .mockImplementation(
      async (_householdId, _deviceId, sale, reason) => ({
        review_id: `review-${sale.local_seq}`,
        status: 'PENDING_REVIEW',
        reason,
        duplicate: false,
      }),
    );

const reviewRepository = {
  findExistingReview,
  savePending,
} as unknown as SalesSyncReviewRepository;

// Giả lập múi giờ của hộ kinh doanh.
const accountingContext = {
  getTimeZone: jest.fn(async () => 'Asia/Ho_Chi_Minh'),
} as unknown as SalesAccountingContextService;

// Sử dụng Offline Routing Service thật trong Unit Test.
const offlineRouting = new SalesOfflineRoutingService(
  repository,
  reviewRepository,
  accountingContext,
);

const enqueue = jest.fn(
  async (
    _householdId: string,
    _saleId: string,
    _client?: SqlClient,
  ) => undefined,
);

const invoiceOutboxRepository = {
  enqueue,
} as unknown as InvoiceOutboxRepository;
const recordInventory = jest.fn<
  InventoryRepository['recordAcceptedSale']
>().mockResolvedValue([]);

const inventoryRepository = {
  recordAcceptedSale: recordInventory,
} as unknown as InventoryRepository;
const postingService = new SalesPostingService(
  salesService,
  repository,
  adapter,
  offlineRouting,
  invoiceOutboxRepository,
  inventoryRepository,
);

    return {
  postingService,
  createSale,
  findExistingForSync,
  recordAcceptedSale,
  findExistingReview,
  savePending,
  enqueue,
};

  }

  it('Xử lý đúng thứ tự và ghi Ledger cho từng đơn', async () => {
    const {
      postingService,
      createSale,
      recordAcceptedSale,
    } = setup();

    const result =
      await postingService.syncAcceptedSalesBatch(
        'household-001',
        'dev-001',
        [makeSale(3), makeSale(1), makeSale(2)],
        resolveAccountingContext,
      );

    expect(result.results).toHaveLength(3);

    // Sales phải được xử lý theo thứ tự 1, 2, 3
    expect(
      createSale.mock.calls.map(
        (call) => call[2].local_seq,
      ),
    ).toEqual([1, 2, 3]);

    // Mỗi đơn hợp lệ được gửi sang Ledger
    expect(recordAcceptedSale).toHaveBeenCalledTimes(3);

    expect(
      result.results.map((item) => item.status),
    ).toEqual(['SYNCED', 'SYNCED', 'SYNCED']);
  });

  it('Đơn sai tiền không chặn các đơn còn lại', async () => {
    const {
      postingService,
      createSale,
      recordAcceptedSale,
    } = setup();

    const invalidSale = {
      ...makeSale(2),
      payments: [
        {
          method: PaymentMethod.CASH,
          amount_vnd: 80000,
        },
      ],
    };

    const result =
      await postingService.syncAcceptedSalesBatch(
        'household-001',
        'dev-001',
        [makeSale(1), invalidSale, makeSale(3)],
        resolveAccountingContext,
      );

    expect(
      result.results.map((item) => item.status),
    ).toEqual(['SYNCED', 'REJECTED', 'SYNCED']);

    // Chỉ 2 đơn hợp lệ được lưu
    expect(createSale).toHaveBeenCalledTimes(2);
    expect(recordAcceptedSale).toHaveBeenCalledTimes(2);
  });

  it('Không ghi đơn khi thiếu dữ liệu kế toán', async () => {
    const { postingService, createSale } = setup();

    await expect(
      postingService.syncAcceptedSalesBatch(
        'household-001',
        'dev-001',
        [makeSale(1)],
        async () => ({
          entryDate: '',
          sectorCode: 'GOODS_DISTRIBUTION',
        }),
      ),
    ).rejects.toThrow(
      'Thiếu ngày bán hoặc mã ngành từ backend',
    );

    expect(createSale).not.toHaveBeenCalled();
  });

  it('Chuyển tiếp lỗi nếu Ledger thất bại', async () => {
    const {
      postingService,
      recordAcceptedSale,
    } = setup();

    recordAcceptedSale.mockRejectedValueOnce(
      new Error('Ledger unavailable'),
    );

    await expect(
      postingService.syncAcceptedSalesBatch(
        'household-001',
        'dev-001',
        [makeSale(1)],
        resolveAccountingContext,
      ),
    ).rejects.toThrow('Ledger unavailable');
  });

  it('Từ chối lô không hợp lệ', async () => {
    const { postingService, createSale } = setup();

    await expect(
      postingService.syncAcceptedSalesBatch(
        'household-001',
        'dev-001',
        [],
        resolveAccountingContext,
      ),
    ).rejects.toThrow(BadRequestException);

    expect(createSale).not.toHaveBeenCalled();
  });

it('Gửi lại đơn đã SYNCED không cần lấy lại ngày kế toán', async () => {
  const {
  postingService,
  findExistingForSync,
  createSale,
  recordAcceptedSale,
} = setup();

  // Giả lập đơn đã được PostgreSQL ghi nhận trước đó.
  findExistingForSync.mockResolvedValueOnce({
  sale_id: 'sale-old-001',
  status: 'SYNCED',
  duplicate: true,
});

  // Giả lập cấu hình kế toán hiện không thể truy xuất.
  const resolveAccounting = jest.fn(async () => {
    throw new Error('Accounting context unavailable');
  });

  const result =
    await postingService.syncAcceptedSalesBatch(
      'household-001',
      'dev-001',
      [makeSale(1)],
      resolveAccounting,
    );

  expect(result.results[0]).toMatchObject({
    client_op_id: makeSale(1).client_op_id,
    sale_id: 'sale-old-001',
    status: 'SYNCED',
    duplicate: true,
  });

  // Đơn cũ không được ghi Ledger lần nữa.
  expect(recordAcceptedSale).not.toHaveBeenCalled();

  // Không cần tính lại ngày ghi sổ của đơn đã lưu.
  expect(resolveAccounting).not.toHaveBeenCalled();
  expect(createSale).not.toHaveBeenCalled();
});

it('Đơn khác ngày phải chờ đối soát và không ghi Ledger', async () => {
  const {
    postingService,
    createSale,
    recordAcceptedSale,
    savePending,
  } = setup();

  const offlineSale = {
    ...makeSale(1),
    client_created_at: '2026-11-01T05:12:44Z',
  };

  const resolveAccounting = jest.fn(
    resolveAccountingContext,
  );

  const result =
    await postingService.syncAcceptedSalesBatch(
      'household-001',
      'dev-001',
      [offlineSale],
      resolveAccounting,
    );

  expect(result.results[0]).toMatchObject({
    client_op_id: offlineSale.client_op_id,
    review_id: 'review-1',
    status: 'PENDING_REVIEW',
    reason: 'CROSS_DAY',
    duplicate: false,
  });

  expect(savePending).toHaveBeenCalledTimes(1);

  expect(createSale).not.toHaveBeenCalled();

  expect(recordAcceptedSale).not.toHaveBeenCalled();

  expect(resolveAccounting).not.toHaveBeenCalled();
});

it('Kỳ kế toán đã khóa phải chuyển đơn sang CLOSED_PERIOD', async () => {
  const {
    postingService,
    recordAcceptedSale,
    savePending,
  } = setup();

  const sale = makeSale(1);

  recordAcceptedSale.mockRejectedValueOnce(
    new ConflictException({
      code: 'PERIOD_LOCKED',
      message: 'Tax period is locked',
    }),
  );

  const result =
    await postingService.syncAcceptedSalesBatch(
      'household-001',
      'dev-001',
      [sale],
      resolveAccountingContext,
    );

  expect(result.results[0]).toMatchObject({
    client_op_id: sale.client_op_id,
    review_id: 'review-1',
    status: 'PENDING_REVIEW',
    reason: 'CLOSED_PERIOD',
    duplicate: false,
  });

  expect(savePending).toHaveBeenCalledTimes(1);

  expect(savePending).toHaveBeenCalledWith(
    'household-001',
    'dev-001',
    sale,
    'CLOSED_PERIOD',
  );
});

it('Lỗi Conflict thông thường không được chuyển sang CLOSED_PERIOD', async () => {
  const {
    postingService,
    recordAcceptedSale,
    savePending,
  } = setup();

  const sale = makeSale(1);

  recordAcceptedSale.mockRejectedValueOnce(
    new ConflictException(
      'Sale already posted with different data',
    ),
  );

  const result =
    await postingService.syncAcceptedSalesBatch(
      'household-001',
      'dev-001',
      [sale],
      resolveAccountingContext,
    );

  expect(result.results[0]).toMatchObject({
    client_op_id: sale.client_op_id,
    status: 'REJECTED',
    duplicate: false,
    error: {
      error: {
        code: 'CONFLICT',
      },
    },
  });

  expect(savePending).not.toHaveBeenCalled();
});
it('keeps an accepted sale while routing a locked sale to offline review, including retry', async () => {
  const { postingService, recordAcceptedSale, savePending, createSale } = setup();
  const accepted = makeSale(1);
  const locked = makeSale(2);
  recordAcceptedSale.mockImplementation(async (_client, saleId) => {
    if (saleId === 'sale-2') {
      throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Tax period is locked' });
    }
    return { duplicate: false };
  });
  for (let attempt = 0; attempt < 2; attempt++) {
    const result = await postingService.syncAcceptedSalesBatch(
      'household-001', 'dev-001', [accepted, locked], resolveAccountingContext,
    );
    expect(result.results[0]).toMatchObject({
      client_op_id: accepted.client_op_id, status: 'SYNCED', duplicate: false,
    });
    expect(result.results[1]).toMatchObject({
      client_op_id: locked.client_op_id, status: 'PENDING_REVIEW',
      reason: 'CLOSED_PERIOD', duplicate: false,
    });
  }
  expect(createSale).toHaveBeenCalledTimes(4);
  expect(savePending).toHaveBeenCalledTimes(2);
  expect(savePending).toHaveBeenCalledWith(
    'household-001', 'dev-001', locked, 'CLOSED_PERIOD',
  );
});
});
