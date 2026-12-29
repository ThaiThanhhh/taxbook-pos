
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
  const sale = {} as SyncSaleDto;

  it('books the day the batch was received even if resolving it later', async () => {
    const { service } = setup();
    expect(await service.resolve(
      'invoice-cli-demo', sale, new Date('2026-11-02T16:59:59.999Z'),
    )).toMatchObject({ entryDate: '2026-11-02' });
    expect(await service.resolve(
      'invoice-cli-demo', sale, new Date('2026-11-02T17:00:00.000Z'),
    )).toMatchObject({ entryDate: '2026-11-03' });
  });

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
  ) {
    const query = jest.fn(
      async (sql: string, _params?: unknown[]) => {
        if (sql.includes('current_database()')) {
          return { rows: [{ db: actualDb }] };
        }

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
