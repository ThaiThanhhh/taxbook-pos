
import { BadRequestException } from '@nestjs/common';
import { SalesService } from './sales.service';
import { SalesRepository } from './sales.repository';
import type { SyncSaleDto } from './dto/sync-sales.dto';

describe('Sales - Tính tiền giao dịch', () => {
  const service = new SalesService(
    {} as SalesRepository,
  );

  const validSale = {
    items: [
      {
        product_id: 'p-001',
        qty: 2,
        unit_price_vnd: 45000,
      },
    ],
    discount_vnd: 10000,
    payments: [
      {
        method: 'CASH',
        amount_vnd: 80000,
      },
    ],
  } as SyncSaleDto;

  it('accepts the largest safe integer VND exactly', () => {
    const amount = Number.MAX_SAFE_INTEGER;
    expect(service.calculateSaleTotal({
      ...validSale,
      items: [{ ...validSale.items[0], qty: 1, unit_price_vnd: amount }],
      discount_vnd: 1,
      payments: [{ ...validSale.payments[0], amount_vnd: amount - 1 }],
    })).toEqual({
      subtotalVnd: amount, discountVnd: 1, totalVnd: amount - 1, paidVnd: amount - 1,
    });
  });

  it.each([-1, 1.25, Number.MAX_SAFE_INTEGER + 1])(
    'rejects invalid payment VND %p',
    (amount_vnd) => {
      expect(() => service.calculateSaleTotal({
        ...validSale, payments: [{ ...validSale.payments[0], amount_vnd }],
      })).toThrow(BadRequestException);
    },
  );

  it('rejects overflow in line multiplication, subtotal and split payments', () => {
    const largeItem = { ...validSale.items[0], qty: 1, unit_price_vnd: Number.MAX_SAFE_INTEGER };
    const largePayment = { ...validSale.payments[0], amount_vnd: Number.MAX_SAFE_INTEGER };
    for (const modified of [
      { ...validSale, items: [{ ...largeItem, qty: 2 }] },
      { ...validSale, items: [largeItem, largeItem] },
      { ...validSale, payments: [largePayment, largePayment] },
    ]) {
      expect(() => service.calculateSaleTotal(modified)).toThrow(BadRequestException);
    }
  });

  it('Tính tổng tiền chính xác', () => {
    const result = service.calculateSaleTotal(validSale);

    expect(result.subtotalVnd).toBe(90000);
    expect(result.discountVnd).toBe(10000);
    expect(result.totalVnd).toBe(80000);
    expect(result.paidVnd).toBe(80000);
  });

  it('Từ chối thanh toán sai số tiền', () => {
    const invalidSale = {
      ...validSale,
      payments: [
        {
          method: 'CASH',
          amount_vnd: 70000,
        },
      ],
    } as SyncSaleDto;

    expect(() =>
      service.calculateSaleTotal(invalidSale),
    ).toThrow(BadRequestException);
  });

  it('Từ chối giảm giá lớn hơn tiền hàng', () => {
    const invalidSale = {
      ...validSale,
      discount_vnd: 100000,
    } as SyncSaleDto;

    expect(() =>
      service.calculateSaleTotal(invalidSale),
    ).toThrow(BadRequestException);
  });
});
