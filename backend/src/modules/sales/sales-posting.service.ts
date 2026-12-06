import {
  BadRequestException,
  ConflictException,
  Injectable,
} from '@nestjs/common';

import { randomUUID } from 'node:crypto';

import { SalesRepository } from './sales.repository';
import { SalesService } from './sales.service';
import {
  SalesLedgerAdapter,
  type SaleLedgerContext,
} from './sales-ledger.adapter';

import type { SyncSaleDto } from './dto/sync-sales.dto';

@Injectable()
export class SalesPostingService {
  constructor(
    private readonly salesService: SalesService,
    private readonly salesRepository: SalesRepository,
    private readonly ledgerAdapter: SalesLedgerAdapter,
  ) {}

  // Lưu đơn bán và ghi Ledger trong cùng transaction
  async saveAcceptedSale(
    deviceId: string,
    sale: SyncSaleDto,
    context: SaleLedgerContext,
  ) {
    // Kiểm tra thông tin hộ kinh doanh
    if (!context?.householdId?.trim()) {
      throw new BadRequestException(
        'Thiếu thông tin hộ kinh doanh',
      );
    }

    // Kiểm tra thiết bị bán hàng
    if (!deviceId?.trim()) {
      throw new BadRequestException(
        'Mã thiết bị không hợp lệ',
      );
    }

    // Backend tự tính tiền
    const amounts = this.salesService.calculateSaleTotal(sale);

    // Lưu Sales và gọi Ledger trong cùng transaction
    return this.salesRepository.createSale(
      context.householdId,
      deviceId,
      sale,
      {
        totalVnd: amounts.totalVnd,
        discountVnd: amounts.discountVnd,
      },
      async (client, saleId) => {
        await this.ledgerAdapter.recordAcceptedSale(
          client,
          saleId,
          sale,
          amounts.totalVnd,
          context,
        );
      },
    );
  }
  // Đồng bộ nhiều đơn và ghi Ledger cho từng đơn hợp lệ
  async syncAcceptedSalesBatch(
    householdId: string,
    deviceId: string,
    sales: SyncSaleDto[],
    resolveAccountingContext: (
      sale: SyncSaleDto,
    ) => Promise<
      Pick<SaleLedgerContext, 'entryDate' | 'sectorCode'>
    >,
  ) {
    if (!householdId?.trim()) {
      throw new BadRequestException(
        'Mã hộ kinh doanh không hợp lệ',
      );
    }

    if (!deviceId?.trim()) {
      throw new BadRequestException(
        'Mã thiết bị không hợp lệ',
      );
    }

    if (
      !Array.isArray(sales) ||
      sales.length < 1 ||
      sales.length > 200
    ) {
      throw new BadRequestException(
        'Lô phải có từ 1 đến 200 đơn hàng',
      );
    }

    if (typeof resolveAccountingContext !== 'function') {
      throw new Error(
        'Chưa có nguồn dữ liệu kế toán đáng tin cậy',
      );
    }

    // Xử lý theo thứ tự giao dịch trên thiết bị
    const orderedSales = [...sales].sort(
      (a, b) => a.local_seq - b.local_seq,
    );

    const results = [];

    for (const sale of orderedSales) {
      try {
        // 1. Kiểm tra số tiền của đơn.
        this.salesService.calculateSaleTotal(sale);

        // 2. Kiểm tra đơn cũ trước khi lấy ngày kế toán.
        const existing =
          await this.salesRepository.findExistingForSync(
            householdId,
            deviceId,
            sale,
          );

        if (existing) {
          results.push({
            client_op_id: sale.client_op_id,
            ...existing,
          });

          continue;
        }

        // 3. Chỉ đơn mới cần lấy cấu hình kế toán.
        const accounting =
          await resolveAccountingContext(sale);

        if (
          !accounting?.entryDate ||
          !accounting?.sectorCode
        ) {
          throw new Error(
            'Thiếu ngày bán hoặc mã ngành từ backend',
          );
        }

        const context: SaleLedgerContext = {
          householdId,
          entryDate: accounting.entryDate,
          sectorCode: accounting.sectorCode,
        };

        // 4. Lưu Sales và Ledger cùng transaction.
        const saved = await this.saveAcceptedSale(
          deviceId,
          sale,
          context,
        );

        results.push({
          client_op_id: sale.client_op_id,
          ...saved,
        });
      } catch (error) {
        if (
          error instanceof BadRequestException ||
          error instanceof ConflictException
        ) {
          results.push({
            client_op_id: sale.client_op_id,
            status: 'REJECTED',
            duplicate: false,
            error: {
              error: {
                code:
                  error instanceof ConflictException
                    ? 'CONFLICT'
                    : 'VALIDATION_FAILED',
                message: error.message,
                trace_id: randomUUID(),
              },
            },
          });

          continue;
        }

        // Không che giấu lỗi database hoặc lỗi hệ thống.
        throw error;
      }
    }
        return {
      results,
      server_time: new Date().toISOString(),
    };
  }
}
