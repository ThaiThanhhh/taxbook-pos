import { Injectable } from '@nestjs/common';

import { SalesRepository } from './sales.repository';
import { SalesSyncReviewRepository } from './sales-sync-review.repository';
import { SalesAccountingContextService } from './sales-accounting-context.service';
import { assessSaleTime } from './sales-offline-time.policy';

import type { SyncSaleDto } from './dto/sync-sales.dto';
import { versionedPostingEnabled } from './sales-versioned-contract';

@Injectable()
export class SalesOfflineRoutingService {
  constructor(
    private readonly salesRepository: SalesRepository,
    private readonly reviewRepository: SalesSyncReviewRepository,
    private readonly accountingContext: SalesAccountingContextService,
  ) {}

  async decide(
    householdId: string,
    deviceId: string,
    sale: SyncSaleDto,
    receivedAt: Date = new Date(),
  ) {
    // 1. Kiểm tra đơn đã đồng bộ thành công.
    const existingSale =
      await this.salesRepository.findExistingForSync(
        householdId,
        deviceId,
        sale,
      );

    if (existingSale) {
      return {
        kind: 'HANDLED' as const,
        result: existingSale,
      };
    }

    // 2. Kiểm tra đơn đã nằm trong hàng chờ đối soát.
    const existingReview =
      await this.reviewRepository.findExistingReview(
        householdId,
        deviceId,
        sale,
      );

    if (existingReview) {
      return {
        kind: 'HANDLED' as const,
        result: existingReview,
      };
    }

    if (sale.posting_version === 2 && !versionedPostingEnabled()) {
      const review = await this.reviewRepository.savePending(
        householdId, deviceId, sale, 'SECTOR_POSTING_UNSUPPORTED',
      );
      return { kind: 'HANDLED' as const, result: review };
    }

    // 3. Lấy múi giờ từ cấu hình đáng tin cậy của Backend.
    const timeZone =
      await this.accountingContext.getTimeZone(
        householdId,
      );

    // 4. Phân loại thời gian tạo đơn.
    const assessment = assessSaleTime(
      sale.client_created_at,
      receivedAt,
      timeZone,
    );

    // 5. Đơn cùng ngày được chuyển sang xử lý Sales.
    if (assessment.status === 'SAME_DAY') {
      return {
        kind: 'ACCEPT' as const,
        assessment,
      };
    }

    // 6. Đơn có thời gian bất thường phải chờ đối soát.
    const review =
      await this.reviewRepository.savePending(
        householdId,
        deviceId,
        sale,
        assessment.status,
      );

    return {
      kind: 'HANDLED' as const,
      result: review,
      assessment,
    };
  }

  // Lưu đơn chờ đối soát khi kỳ kế toán đã khóa.
  async saveClosedPeriod(
    householdId: string,
    deviceId: string,
    sale: SyncSaleDto,
  ) {
    return this.reviewRepository.savePending(
      householdId,
      deviceId,
      sale,
      'CLOSED_PERIOD',
    );
  }

  saveSnapshotReview(
    householdId: string,
    deviceId: string,
    sale: SyncSaleDto,
    reason: 'SECTOR_POSTING_UNSUPPORTED' | 'SECTOR_SNAPSHOT_UNVERIFIED',
  ) {
    return this.reviewRepository.savePending(householdId, deviceId, sale, reason);
  }
}
