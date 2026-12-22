
import 'reflect-metadata';

import { jest } from '@jest/globals';
import {
  BadRequestException,
  ServiceUnavailableException,
} from '@nestjs/common';

import type { Database } from '../../common/database';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import { SalesAccountingContextService } from './sales-accounting-context.service';

describe('SalesAccountingContextService', () => {
  const previousUrl = process.env.DATABASE_URL;
  const sale = { items: [{ product_id: 'p-001', qty: 1, unit_price_vnd: 10 }] } as SyncSaleDto;

  beforeEach(() => {
    process.env.DATABASE_URL =
      'postgresql://test:test@127.0.0.1:5432/taxbook_sales_test';
  });

  afterAll(() => {
    if (previousUrl === undefined) {
      delete process.env.DATABASE_URL;
    } else {
      process.env.DATABASE_URL = previousUrl;
    }
  });

  function setup(
    config: {
      sector_code: string;
      time_zone: string;
    } | null = {
      sector_code: 'GOODS_DISTRIBUTION',
      time_zone: 'Asia/Ho_Chi_Minh',
    },
    actualDb = 'taxbook_sales_test',
    products: { id: string; sector_code: string }[] = [{ id: 'p-001', sector_code: 'GOODS_DISTRIBUTION' }],
  ) {
    const query = jest.fn(
      async (sql: string, _params?: unknown[]) => {
        if (sql.includes('current_database()')) {
          return { rows: [{ db: actualDb }] };
        }

        if (sql.includes('FROM public.products')) return { rows: products };

        return { rows: config ? [config] : [] };
      },
    );

    const service = new SalesAccountingContextService(
      { query } as unknown as Database,
    );

    return { service, query };
  }

  it('Đọc mã ngành từ cấu hình hộ kinh doanh', async () => {
    const { service, query } = setup();

    const result = await service.resolve(
      'invoice-cli-demo',
      sale,
    );

    expect(result.sectorCode).toBe(
      'GOODS_DISTRIBUTION',
    );
    expect(result.sectorAmounts).toEqual([{ sectorCode: 'GOODS_DISTRIBUTION', amountVnd: 10 }]);

    expect(result.entryDate).toMatch(
      /^\d{4}-\d{2}-\d{2}$/,
    );

    expect(query).toHaveBeenNthCalledWith(
      2,
      expect.stringContaining(
        'FROM public.sales_accounting_config',
      ),
      ['invoice-cli-demo'],
    );
  });

  it('Phân bổ đơn nhiều ngành theo sản phẩm Catalog, bảo toàn tổng sau giảm giá', async () => {
    const { service, query } = setup(undefined, 'taxbook_sales_test', [
      { id: 'p-goods', sector_code: 'GOODS_DISTRIBUTION' },
      { id: 'p-service', sector_code: 'SERVICE' },
    ]);
    const result = await service.resolve('multi-sector-house', {
      items: [
        { product_id: 'p-goods', qty: 2, unit_price_vnd: 100 },
        { product_id: 'p-service', qty: 1, unit_price_vnd: 100 },
      ],
      discount_vnd: 1,
    } as SyncSaleDto);
    expect(result.sectorAmounts).toEqual([
      { sectorCode: 'GOODS_DISTRIBUTION', amountVnd: 200 },
      { sectorCode: 'SERVICE', amountVnd: 99 },
    ]);
    expect(result.sectorAmounts!.reduce((sum, item) => sum + item.amountVnd, 0)).toBe(299);
    expect(query).toHaveBeenCalledWith(expect.stringContaining('WHERE household_id = $1 AND id = ANY'), [
      'multi-sector-house', ['p-goods', 'p-service'],
    ]);
  });

  it('Không lấy ngành sản phẩm từ household khác hoặc sản phẩm chưa hoạt động', async () => {
    const { service } = setup(undefined, 'taxbook_sales_test', []);
    await expect(service.resolve('multi-sector-house', sale)).rejects.toThrow(BadRequestException);
  });

  it('Từ chối hộ kinh doanh chưa cấu hình', async () => {
    const { service } = setup(null);

    await expect(
      service.resolve('invoice-cli-demo', sale),
    ).rejects.toThrow(ServiceUnavailableException);
  });

  it('Từ chối kết nối database chính dt13', async () => {
    process.env.DATABASE_URL =
      'postgresql://test:test@127.0.0.1:5432/dt13';

    const { service, query } = setup();

    await expect(
      service.resolve('invoice-cli-demo', sale),
    ).rejects.toThrow(ServiceUnavailableException);

    expect(query).not.toHaveBeenCalled();
  });

  it('Từ chối PostgreSQL ở host bên ngoài', async () => {
    process.env.DATABASE_URL =
      'postgresql://test:test@db.example.com:5432/taxbook_sales_test';

    const { service, query } = setup();

    await expect(
      service.resolve('invoice-cli-demo', sale),
    ).rejects.toThrow(ServiceUnavailableException);

    expect(query).not.toHaveBeenCalled();
  });

  it('Từ chối khi database thực tế không phải sandbox', async () => {
    const { service } = setup(
      {
        sector_code: 'SERVICE',
        time_zone: 'UTC',
      },
      'dt13',
    );

    await expect(
      service.resolve('invoice-cli-demo', sale),
    ).rejects.toThrow(ServiceUnavailableException);
  });

  it('Từ chối mã ngành không hợp lệ', async () => {
    const { service } = setup({
      sector_code: 'INVALID_SECTOR',
      time_zone: 'Asia/Ho_Chi_Minh',
    });

    await expect(
      service.resolve('invoice-cli-demo', sale),
    ).rejects.toThrow(ServiceUnavailableException);
  });

  it('Từ chối household_id rỗng', async () => {
    const { service, query } = setup();

    await expect(
      service.resolve('', sale),
    ).rejects.toThrow(BadRequestException);
    expect(query).not.toHaveBeenCalled();
  });
  it('Đơn offline qua ngày: phân biệt ngày bán và ngày đồng bộ', async () => {
  jest.useFakeTimers();

  try {
    // Máy chủ nhận đơn lúc 00:30 ngày 30/11 tại Việt Nam.
    jest.setSystemTime(
      new Date('2026-11-29T17:30:00.000Z'),
    );

    // Thiết bị bán hàng lúc 23:50 ngày 29/11 tại Việt Nam.
    const offlineSale = {
      ...sale,
      client_created_at: '2026-11-29T16:50:00.000Z',
    };

    const { service } = setup();

    const result = await service.resolve(
      'invoice-cli-demo',
      offlineSale,
    );

    // Hành vi hiện tại: Ledger dùng ngày máy chủ.
    expect(result.entryDate).toBe('2026-11-30');
    expect(offlineSale.client_created_at).toBe(
      '2026-11-29T16:50:00.000Z',
    );
  } finally {
    jest.useRealTimers();
  }
});
});
