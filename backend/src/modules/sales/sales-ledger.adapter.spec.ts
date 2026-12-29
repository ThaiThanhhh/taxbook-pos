
import 'reflect-metadata';

import { jest } from '@jest/globals';
import { BadRequestException } from '@nestjs/common';

import {
  SalesLedgerAdapter,
  type SaleLedgerContext,
} from './sales-ledger.adapter';

import type { LedgerService } from '../ledger/ledger.service';
import type { SalePosting } from '../ledger/sales-ledger.contract';
import type { SqlClient } from '../../common/database';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import { PaymentMethod } from './dto/sync-sales.dto';

describe('SalesLedgerAdapter', () => {
  const sale = {
    payments: [
      {
        method: 'CASH',
        amount_vnd: 90000,
      },
    ],
  } as SyncSaleDto;

  const context: SaleLedgerContext = {
    householdId: 'household-001',
    entryDate: '2026-11-02',
    sectorCode: 'GOODS_DISTRIBUTION',
  };

  // Kết nối giả lập, không truy cập PostgreSQL
  const client = {} as SqlClient;

  function setup() {
    const recordSale = jest.fn<
      (
        household: string,
        posting: SalePosting,
        transaction?: SqlClient,
      ) => Promise<{ duplicate: boolean }>
    >();

    recordSale.mockResolvedValue({
      duplicate: false,
    });

    const ledgerMock = {
      recordSale,
    } as unknown as LedgerService;

    return {
      adapter: new SalesLedgerAdapter(ledgerMock),
      recordSale,
    };
  }

  it('Truyền đúng dữ liệu Sales sang Ledger', async () => {
    const { adapter, recordSale } = setup();

    const result = await adapter.recordAcceptedSale(
      client,
      'sale-001',
      sale,
      90000,
      context,
    );

    expect(result.duplicate).toBe(false);

    expect(recordSale).toHaveBeenCalledWith(
      'household-001',
      {
        sale_id: 'sale-001',
        entry_date: '2026-11-02',
        amount_vnd: 90000,
        sector_code: 'GOODS_DISTRIBUTION',
        payments: [
          {
            method: 'CASH',
            amount_vnd: 90000,
          },
        ],
      },
      client,
    );
  });

  it('Từ chối khi thiếu hộ kinh doanh', async () => {
    const { adapter, recordSale } = setup();

    await expect(
      adapter.recordAcceptedSale(
        client,
        'sale-001',
        sale,
        90000,
        {
          ...context,
          householdId: '',
        },
      ),
    ).rejects.toThrow(BadRequestException);

    expect(recordSale).not.toHaveBeenCalled();
  });

  it('Báo lỗi khi Ledger ghi doanh thu thất bại', async () => {
    const { adapter, recordSale } = setup();

    recordSale.mockRejectedValue(
      new Error('Ledger unavailable'),
    );

    await expect(
      adapter.recordAcceptedSale(
        client,
        'sale-001',
        sale,
        90000,
        context,
      ),
    ).rejects.toThrow('Ledger unavailable');
  });

  it.each([
    [{ sector_code: 'SERVICE', amount_vnd: 90 }],
    [{ sector_code: 'SERVICE', amount_vnd: 60 }, { sector_code: 'GOODS_DISTRIBUTION', amount_vnd: 30 }],
  ].map((sectors) => [sectors]))('prepares one sale-level v2 contract for %j', (sectors) => {
    const { adapter, recordSale } = setup();
    const request = {
      posting_version: 2 as const,
      payments: [
        { method: PaymentMethod.CASH, amount_vnd: 40 },
        { method: PaymentMethod.QR_TRANSFER, amount_vnd: 30 },
        { method: PaymentMethod.CARD, amount_vnd: 20 },
      ],
    };
    const prepared = adapter.prepareVersionedPosting(context, 'sale-001', request, {
      order_total_vnd: 90, revenue_by_sector: sectors,
    });
    expect(prepared).toEqual({
      householdId: 'household-001',
      posting: {
        posting_version: 2,
        sale_id: 'sale-001',
        entry_date: '2026-11-02',
        total_vnd: 90,
        revenue_by_sector: [...sectors].sort((a, b) => a.sector_code.localeCompare(b.sector_code)),
        payments: [request.payments[2], request.payments[0], request.payments[1]],
      },
    });
    expect(adapter.toLedgerSectorPosting(prepared.posting)).toEqual({
      sale_id: 'sale-001', entry_date: '2026-11-02', amount_vnd: 90,
      sector_code: prepared.posting.revenue_by_sector[0].sector_code,
      sector_amounts: prepared.posting.revenue_by_sector, payments: prepared.posting.payments,
    });
    expect(recordSale).not.toHaveBeenCalled();
  });

  it('rejects a malformed projection and prevents v2 from reaching the legacy port', async () => {
    const { adapter, recordSale } = setup();
    const v2 = { ...sale, posting_version: 2 as const };
    expect(() => adapter.prepareVersionedPosting(context, 'sale-001', v2, {
      order_total_vnd: 90000,
      revenue_by_sector: [{ sector_code: 'UNKNOWN', amount_vnd: 90000 }],
    })).toThrow('Unsupported or duplicate posting sector');
    expect(() => adapter.prepareVersionedPosting(context, 'sale-001', v2, {
      order_total_vnd: 90000,
      revenue_by_sector: [{ sector_code: 'SERVICE', amount_vnd: 89999 }],
    })).toThrow('must match');
    expect(() => adapter.prepareVersionedPosting(context, 'sale-001', v2, {
      order_total_vnd: 90000,
      revenue_by_sector: [
        { sector_code: 'SERVICE', amount_vnd: 60000 },
        { sector_code: 'SERVICE', amount_vnd: 30000 },
      ],
    })).toThrow('Unsupported or duplicate posting sector');
    await expect(adapter.recordAcceptedSale(client, 'sale-001', v2, 90000, context))
      .rejects.toThrow('legacy Ledger adapter');
    expect(recordSale).not.toHaveBeenCalled();
  });
});
