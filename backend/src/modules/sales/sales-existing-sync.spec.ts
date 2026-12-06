
import 'reflect-metadata';

import { jest } from '@jest/globals';
import {
  ConflictException,
  ServiceUnavailableException,
} from '@nestjs/common';

import type { Database } from '../../common/database';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import { SalesRepository } from './sales.repository';

describe('SalesRepository - findExistingForSync', () => {
  const originalUrl = process.env.DATABASE_URL;

  const sale = {
    client_op_id: '00000000-0000-4000-8000-000000000007',
    local_seq: 7,
  } as SyncSaleDto;

  const existingRow = {
    id: 'existing-sale-001',
    device_id: 'device-001',
    local_seq: 7,
    status: 'SYNCED',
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

  function setup(
    row: typeof existingRow | null = existingRow,
    actualDb = 'taxbook_sales_test',
  ) {
    const query = jest.fn(
      async (sql: string, params?: unknown[]) => {
        if (sql.includes('current_database()')) {
          return { rows: [{ db: actualDb }] };
        }

        if (sql.includes('FROM public.sales')) {
          const correctHousehold =
            params?.[0] === 'household-001';

          const correctOperation =
            params?.[1] === sale.client_op_id;

          return {
            rows:
              correctHousehold && correctOperation && row
                ? [row]
                : [],
          };
        }

        return { rows: [] };
      },
    );

    const repository = new SalesRepository(
      { query } as unknown as Database,
    );

    return { repository, query };
  }

  it('Trả lại đơn đã SYNCED', async () => {
    const { repository } = setup();

    const result = await repository.findExistingForSync(
      'household-001',
      'device-001',
      sale,
    );

    expect(result).toEqual({
      sale_id: 'existing-sale-001',
      status: 'SYNCED',
      duplicate: true,
    });
  });

  it('Không tìm thấy đơn thì trả null', async () => {
    const { repository } = setup(null);

    const result = await repository.findExistingForSync(
      'household-001',
      'device-001',
      sale,
    );

    expect(result).toBeNull();
  });

  it('Truy vấn đúng household_id và client_op_id', async () => {
    const { repository, query } = setup();

    await repository.findExistingForSync(
      'household-001',
      'device-001',
      sale,
    );

    expect(query).toHaveBeenNthCalledWith(
      2,
      expect.stringContaining('FROM public.sales'),
      ['household-001', sale.client_op_id],
    );

    // Không đọc dữ liệu của hộ khác.
    const otherHousehold = await repository.findExistingForSync(
      'household-002',
      'device-001',
      sale,
    );

    expect(otherHousehold).toBeNull();
  });

  it('Từ chối đơn trùng ID nhưng sai thiết bị', async () => {
    const { repository } = setup();

    await expect(
      repository.findExistingForSync(
        'household-001',
        'device-khac',
        sale,
      ),
    ).rejects.toThrow(ConflictException);
  });

  it('Từ chối đơn trùng ID nhưng sai local_seq', async () => {
    const { repository } = setup();

    await expect(
      repository.findExistingForSync(
        'household-001',
        'device-001',
        { ...sale, local_seq: 99 },
      ),
    ).rejects.toThrow(ConflictException);
  });

  it('Không truy vấn database chính dt13', async () => {
    process.env.DATABASE_URL =
      'postgresql://test:test@127.0.0.1:5432/dt13';

    const { repository, query } = setup();

    await expect(
      repository.findExistingForSync(
        'household-001',
        'device-001',
        sale,
      ),
    ).rejects.toThrow(ServiceUnavailableException);

    expect(query).not.toHaveBeenCalled();
  });

  it('Từ chối nếu database thực tế là dt13', async () => {
    const { repository } = setup(existingRow, 'dt13');

    await expect(
      repository.findExistingForSync(
        'household-001',
        'device-001',
        sale,
      ),
    ).rejects.toThrow(ServiceUnavailableException);
  });
});
