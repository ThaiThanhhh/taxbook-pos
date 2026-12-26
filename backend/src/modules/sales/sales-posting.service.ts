import { InventoryRepository } from '../catalog/inventory.repository';
import { InvoiceOutboxRepository } from '../invoice/invoice-outbox.repository';
import {
  BadRequestException,
  ConflictException,
  Injectable,
} from '@nestjs/common';
import { SalesOfflineRoutingService } from './sales-offline-routing.service';
import { randomUUID } from 'node:crypto';

import { SalesRepository } from './sales.repository';
import { SalesService } from './sales.service';
import {
  SalesLedgerAdapter,
  type SaleLedgerContext,
} from './sales-ledger.adapter';

import type { SyncSaleDto } from './dto/sync-sales.dto';
import { SalesSnapshotReview, validateSalesContract } from './sales-versioned-contract';

@Injectable()
export class SalesPostingService {
  constructor(
  private readonly salesService: SalesService,
  private readonly salesRepository: SalesRepository,
  private readonly ledgerAdapter: SalesLedgerAdapter,
  private readonly offlineRouting: SalesOfflineRoutingService,
  private readonly invoiceOutboxRepository: InvoiceOutboxRepository,
  private readonly inventoryRepository: InventoryRepository,
) {}
// Chỉ nhận diện đúng lỗi khóa kỳ do Ledger trả về.
private isPeriodLocked(error: unknown): boolean {
  if (!(error instanceof ConflictException)) {
    return false;
  }

  const response = error.getResponse();

  return (
    typeof response === 'object' &&
    response !== null &&
    'code' in response &&
    response.code === 'PERIOD_LOCKED'
  );
}
  // Lưu đơn bán và ghi Ledger trong cùng transaction
  async saveAcceptedSale(
    deviceId: string,
    sale: SyncSaleDto,
    context: Omit<SaleLedgerContext, 'sectorCode'> & Partial<Pick<SaleLedgerContext, 'sectorCode'>>,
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
      async (client, saleId, projection) => {
  if (projection) {
    const result = await this.ledgerAdapter.recordVersionedSale(client, saleId, sale, context, projection);
    if (result.duplicate) throw new ConflictException('New sale already has a Ledger posting');
  } else {
  if (!context.sectorCode) throw new BadRequestException('Accounting sector is required for legacy sales');
  await this.ledgerAdapter.recordAcceptedSale(
    client,
    saleId,
    sale,
    amounts.totalVnd,
    { ...context, sectorCode: context.sectorCode },
  );
  }
// Giảm tồn kho trong cùng transaction với Sales và Ledger.
await this.inventoryRepository.recordAcceptedSale(
  context.householdId,
  saleId,
  sale.items,
  client,
);
  // Tạo yêu cầu hóa đơn trong cùng transaction.
  if (amounts.totalVnd > 0) {
    await this.invoiceOutboxRepository.enqueue(
      context.householdId,
      saleId,
      client,
    );
  }
},
      ...(sale.posting_version === 2 ? [context.entryDate] : []),
    );
  }
  // Đồng bộ nhiều đơn và ghi Ledger cho từng đơn hợp lệ
  async syncAcceptedSalesBatch(
    householdId: string,
    deviceId: string,
    sales: SyncSaleDto[],
    resolveAccountingContext: (
      sale: SyncSaleDto,
      receivedAt: Date,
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

// Sử dụng cùng thời điểm tiếp nhận cho toàn bộ lô đơn.
const receivedAt = new Date();

    for (const sale of orderedSales) {
      try {
        validateSalesContract(sale);
        // 1. Kiểm tra số tiền của đơn.
        this.salesService.calculateSaleTotal(sale);

        // 2. Kiểm tra đơn cũ trước khi lấy ngày kế toán.
  // 2. Phân loại đơn offline và kiểm tra chống trùng.
  const routing = await this.offlineRouting.decide(
    householdId,
    deviceId,
    sale,
    receivedAt,
  );

  // Đơn đã đồng bộ hoặc cần đối soát
  // không được tiếp tục ghi Sales và Ledger.
  if (routing.kind === 'HANDLED') {
    results.push({
      client_op_id: sale.client_op_id,
      ...routing.result,
    });

    continue;
  }
        // 3. Chỉ đơn mới cần lấy cấu hình kế toán.
        const accounting = sale.posting_version === 2
          ? { entryDate: routing.assessment.serverDate, sectorCode: undefined }
          : await resolveAccountingContext(sale, receivedAt);

        if (
          !accounting?.entryDate ||
          (sale.posting_version !== 2 && !accounting?.sectorCode)
        ) {
          throw new Error(
            'Thiếu ngày bán hoặc mã ngành từ backend',
          );
        }

        const context = {
          householdId,
          entryDate: accounting.entryDate,
          sectorCode: accounting.sectorCode,
        };

        // 4. Lưu Sales và Ledger cùng transaction.
        const saved = await this.saveAcceptedSale(
  deviceId,
  sale,
  context,
).catch(async (error: unknown) => {
  if (error instanceof SalesSnapshotReview) {
    return this.offlineRouting.saveSnapshotReview(householdId, deviceId, sale, error.reason);
  }
  if (!this.isPeriodLocked(error)) {
    throw error;
  }

  // Lưu Review sau khi transaction đã rollback.
  return this.offlineRouting.saveClosedPeriod(
    householdId,
    deviceId,
    sale,
  );
});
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
