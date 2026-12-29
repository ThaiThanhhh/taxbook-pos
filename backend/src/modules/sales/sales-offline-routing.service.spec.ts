
import 'reflect-metadata';

import { describe, expect, it, jest } from '@jest/globals';

import { SalesOfflineRoutingService } from './sales-offline-routing.service';
import { SalesRepository } from './sales.repository';
import {
  SalesSyncReviewRepository,
  type SyncReviewReason,
} from './sales-sync-review.repository';
import { SalesAccountingContextService } from './sales-accounting-context.service';
import { PaymentMethod, type SyncSaleDto } from './dto/sync-sales.dto';

const householdId = 'household-001';
const deviceId = 'device-001';

const receivedAt = new Date('2026-12-12T03:00:00.000Z');

const sale: SyncSaleDto = {
  client_op_id: 'b3c1d2e4-5f60-4a7b-9c8d-0e1f2a3b4c5d',
  local_seq: 1,
  client_created_at: '2026-12-12T02:00:00.000Z',
  items: [
    {
      product_id: 'p-001',
      qty: 2,
      unit_price_vnd: 45000,
    },
  ],
  payments: [
    {
      method: PaymentMethod.CASH,
      amount_vnd: 90000,
    },
  ],
};

function setup(
  existingSale: {
    sale_id: string;
    status: string;
    duplicate: boolean;
  } | null = null,
  existingReview: {
    review_id: string;
    status: string;
    reason: string;
    duplicate: boolean;
  } | null = null,
) {
  const findExistingForSync =
    jest.fn(async () => existingSale);

  const findExistingReview =
    jest.fn(async () => existingReview);

  const getTimeZone =
    jest.fn(async () => 'Asia/Ho_Chi_Minh' as const);

  const savePending = jest.fn(
    async (
      _householdId: string,
      _deviceId: string,
      _sale: SyncSaleDto,
      reason: SyncReviewReason,
    ) => ({
      review_id: 'review-001',
      status: 'PENDING_REVIEW',
      reason,
      duplicate: false,
    }),
  );

  const service = new SalesOfflineRoutingService(
    { findExistingForSync } as unknown as SalesRepository,
    {
      findExistingReview,
      savePending,
    } as unknown as SalesSyncReviewRepository,
    { getTimeZone } as unknown as SalesAccountingContextService,
  );

  return {
    service,
    findExistingForSync,
    findExistingReview,
    getTimeZone,
    savePending,
  };
}

describe('SalesOfflineRoutingService', () => {
  it('Đơn đã SYNCED thì không tạo đơn mới', async () => {
    const { service, savePending, getTimeZone } = setup({
      sale_id: 'sale-001',
      status: 'SYNCED',
      duplicate: true,
    });

    const result = await service.decide(
      householdId,
      deviceId,
      sale,
      receivedAt,
    );

    expect(result.kind).toBe('HANDLED');
    expect(result.result?.duplicate).toBe(true);
    expect(savePending).not.toHaveBeenCalled();
    expect(getTimeZone).not.toHaveBeenCalled();
  });

  it('Đơn đã PENDING_REVIEW thì không lưu trùng', async () => {
    const { service, savePending } = setup(null, {
      review_id: 'review-001',
      status: 'PENDING_REVIEW',
      reason: 'CROSS_DAY',
      duplicate: true,
    });

    const result = await service.decide(
      householdId,
      deviceId,
      sale,
      receivedAt,
    );

    expect(result.kind).toBe('HANDLED');
    expect(result.result?.duplicate).toBe(true);
    expect(savePending).not.toHaveBeenCalled();
  });

  it('Đơn cùng ngày được chấp nhận', async () => {
    const { service, savePending } = setup();

    const result = await service.decide(
      householdId,
      deviceId,
      sale,
      receivedAt,
    );

    expect(result.kind).toBe('ACCEPT');
    expect(result.assessment?.status).toBe('SAME_DAY');
    expect(savePending).not.toHaveBeenCalled();
  });

  it('Đơn khác ngày phải chờ đối soát', async () => {
    const { service, savePending } = setup();

    const oldSale = {
      ...sale,
      client_created_at: '2026-12-11T02:00:00.000Z',
    };

    const result = await service.decide(
      householdId,
      deviceId,
      oldSale,
      receivedAt,
    );

    expect(result.kind).toBe('HANDLED');
    expect(result.result?.status).toBe('PENDING_REVIEW');
    expect(result.assessment?.status).toBe('CROSS_DAY');

    expect(savePending).toHaveBeenCalledWith(
      householdId,
      deviceId,
      oldSale,
      'CROSS_DAY',
    );
  });

  it('Đơn có thời gian tương lai phải chờ đối soát', async () => {
    const { service, savePending } = setup();

    const futureSale = {
      ...sale,
      client_created_at: '2026-12-12T04:00:00.000Z',
    };

    const result = await service.decide(
      householdId,
      deviceId,
      futureSale,
      receivedAt,
    );

    expect(result.kind).toBe('HANDLED');
    expect(result.result?.status).toBe('PENDING_REVIEW');
    expect(result.assessment?.status).toBe('FUTURE_TIME');

    expect(savePending).toHaveBeenCalledWith(
      householdId,
      deviceId,
      futureSale,
      'FUTURE_TIME',
    );
  });
});
