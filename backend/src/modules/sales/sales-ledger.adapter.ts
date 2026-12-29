
import {
  BadRequestException,
  Injectable,
} from '@nestjs/common';

import type { SqlClient } from '../../common/database';
import { LedgerService } from '../ledger/ledger.service';
import type { SalePosting } from '../ledger/sales-ledger.contract';
import { PaymentMethod, type SyncSaleDto } from './dto/sync-sales.dto';
import { toLedgerSectorPosting, type VersionedSalePosting } from './sales-ledger-v2.contract';
import { canonicalSalePayments, isVersionedPostingSector, type VersionedRevenueAllocation } from './sales-versioned-contract';
import type { IndustryGroup } from '../tax/tax-parameter-config';

// Mã ngành mà Ledger hiện hỗ trợ
export type SectorCode = IndustryGroup;

// Dữ liệu do backend xác định, không lấy trực tiếp từ Flutter
export interface SaleLedgerContext {
  householdId: string;
  entryDate: string;
  sectorCode: SectorCode;
}

@Injectable()
export class SalesLedgerAdapter {
  constructor(
    private readonly ledgerService: LedgerService,
  ) {}

  /** Prepare a boundary payload only. This never calls the legacy Ledger port. */
  prepareVersionedPosting(
    context: Pick<SaleLedgerContext, 'householdId' | 'entryDate'>,
    saleId: string,
    sale: Pick<SyncSaleDto, 'posting_version' | 'payments'>,
    projection: {
      order_total_vnd: number;
      revenue_by_sector: VersionedSalePosting['revenue_by_sector'];
    },
  ): { householdId: string; posting: VersionedSalePosting } {
    if (sale.posting_version !== 2 || !context.householdId.trim() || !saleId.trim()) {
      throw new BadRequestException('Version 2 and a server household and sale identity are required');
    }
    const date = new Date(context.entryDate + 'T00:00:00.000Z');
    if (!/^\d{4}-\d{2}-\d{2}$/.test(context.entryDate) ||
        !Number.isFinite(date.getTime()) || date.toISOString().slice(0, 10) !== context.entryDate) {
      throw new BadRequestException('Invalid Ledger entry date');
    }
    const money = (value: number) => {
      if (!Number.isSafeInteger(value) || value < 0) {
        throw new BadRequestException('Posting amounts must be nonnegative safe integer VND');
      }
      return BigInt(value);
    };
    const seen = new Set<string>();
    let revenue = 0n;
    let paid = 0n;
    const revenueBySector = projection.revenue_by_sector.map(({ sector_code, amount_vnd }) => {
      if (!isVersionedPostingSector(sector_code) || seen.has(sector_code)) {
        throw new BadRequestException('Unsupported or duplicate posting sector');
      }
      seen.add(sector_code);
      revenue += money(amount_vnd);
      return { sector_code, amount_vnd };
    }).sort((a, b) => a.sector_code < b.sector_code ? -1 : a.sector_code > b.sector_code ? 1 : 0);
    // Ledger assigns per-book references in this canonical order; do not aggregate v2 payments here.
    const payments = canonicalSalePayments(sale.payments).map(({ method, amount_vnd }) => {
      if (!Object.values(PaymentMethod).includes(method)) {
        throw new BadRequestException('Unsupported posting payment method');
      }
      paid += money(amount_vnd);
      return { method, amount_vnd };
    });
    const total = money(projection.order_total_vnd);
    if (!seen.size || !payments.length || revenue !== total || paid !== total) {
      throw new BadRequestException('Sector revenue, sale total and payments must match');
    }
    return {
      householdId: context.householdId,
      posting: {
        posting_version: 2,
        sale_id: saleId,
        entry_date: context.entryDate,
        total_vnd: projection.order_total_vnd,
        revenue_by_sector: revenueBySector,
        payments,
      },
    };
  }

  /** Translate a prepared projection to Bao's sector_amounts contract.
   * This does not post and must not be used by the legacy write path.
   */
  toLedgerSectorPosting(prepared: VersionedSalePosting): SalePosting {
    return toLedgerSectorPosting(prepared);
  }

  recordVersionedSale(
    client: SqlClient,
    saleId: string,
    sale: SyncSaleDto,
    context: Pick<SaleLedgerContext, 'householdId' | 'entryDate'>,
    projection: VersionedRevenueAllocation,
  ) {
    const prepared = this.prepareVersionedPosting(context, saleId, sale, projection);
    return this.ledgerService.recordSale(
      prepared.householdId, this.toLedgerSectorPosting(prepared.posting), client,
    );
  }

  async recordAcceptedSale(
    client: SqlClient,
    saleId: string,
    sale: SyncSaleDto,
    totalVnd: number,
    context: SaleLedgerContext,
  ) {
    if (sale.posting_version === 2) {
      throw new BadRequestException('Version 2 cannot be posted through the legacy Ledger adapter');
    }
    if (!context?.householdId?.trim()) {
      throw new BadRequestException(
        'Thiếu thông tin hộ kinh doanh',
      );
    }

    if (
      !context.entryDate ||
      !/^\d{4}-\d{2}-\d{2}$/.test(context.entryDate)
    ) {
      throw new BadRequestException(
        'Ngày ghi nhận doanh thu không hợp lệ',
      );
    }

    if (!context.sectorCode) {
      throw new BadRequestException(
        'Thiếu mã ngành kinh doanh',
      );
    }

    const posting: SalePosting = {
      sale_id: saleId,
      entry_date: context.entryDate,
      amount_vnd: totalVnd,
      sector_code: context.sectorCode,
      payments: sale.payments.map((payment) => ({
        method: payment.method,
        amount_vnd: payment.amount_vnd,
      })),
    };

    // Truyền client để dùng chung transaction với Sales
    return this.ledgerService.recordSale(
      context.householdId,
      posting,
      client,
    );
  }
}
