import type { SaleTimeZone } from './sales-offline-time.policy';
import {
  BadRequestException,
  Injectable,
  ServiceUnavailableException,
} from '@nestjs/common';

import { Database } from '../../common/database';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import type {
  SaleLedgerContext,
  SectorCode,
} from './sales-ledger.adapter';

interface AccountingConfigRow {
  sector_code: string;
  time_zone: string;
}
interface ProductIndustryRow { id: string; sector_code: string }

const VALID_SECTORS: SectorCode[] = [
  'GOODS_DISTRIBUTION',
  'SERVICE',
  'PRODUCTION_TRANSPORT',
  'RENTAL_AGENT',
  'DIGITAL_CONTENT',
  'OTHER',
];

@Injectable()
export class SalesAccountingContextService {
  constructor(private readonly database: Database) {}

  async getTimeZone(householdId: string): Promise<SaleTimeZone> {
    if (!householdId?.trim()) {
      throw new BadRequestException('Thiếu mã hộ kinh doanh');
    }

    // Chỉ làm việc trên database thử nghiệm.
    let url: URL;

    try {
      url = new URL(process.env.DATABASE_URL ?? '');
    } catch {
      throw new ServiceUnavailableException(
        'DATABASE_URL không hợp lệ',
      );
    }

    if (
      !['postgres:', 'postgresql:'].includes(url.protocol) ||
      !['localhost', '127.0.0.1'].includes(url.hostname) ||
      url.pathname !== '/taxbook_sales_test'
    ) {
      throw new ServiceUnavailableException(
        'Chỉ được truy cập database sandbox',
      );
    }

    // Xác minh database thực tế.
    const db = await this.database.query<{ db: string }>(
      'SELECT current_database() AS db',
    );

    if (db.rows[0]?.db !== 'taxbook_sales_test') {
      throw new ServiceUnavailableException(
        'Database thực tế không phải sandbox',
      );
    }

    const result = await this.database.query<{
      time_zone: string;
    }>(
      `SELECT time_zone
       FROM public.sales_accounting_config
       WHERE household_id = $1`,
      [householdId],
    );

    const timeZone = result.rows[0]?.time_zone;

    if (
      timeZone !== 'Asia/Ho_Chi_Minh' &&
      timeZone !== 'UTC'
    ) {
      throw new ServiceUnavailableException(
        'Hộ kinh doanh chưa có múi giờ hợp lệ',
      );
    }

    return timeZone;
  }

  async resolve(
    householdId: string,
    sale: SyncSaleDto,
  ): Promise<
    Pick<SaleLedgerContext, 'entryDate' | 'sectorCode' | 'sectorAmounts'>
  > {
    if (!householdId?.trim()) {
      throw new BadRequestException(
        'Thiếu mã hộ kinh doanh',
      );
    }

    // Chỉ cho phép chạy với database sandbox trên máy.
    let isSandbox = false;

    try {
      const url = new URL(process.env.DATABASE_URL ?? '');

      isSandbox =
        ['postgresql:', 'postgres:'].includes(url.protocol) &&
        ['127.0.0.1', 'localhost'].includes(url.hostname) &&
        url.pathname === '/taxbook_sales_test';
    } catch {
      isSandbox = false;
    }

    if (!isSandbox) {
      throw new ServiceUnavailableException(
        'Sales Accounting chỉ được thử nghiệm trên sandbox',
      );
    }

    // Xác nhận database thực sự đang kết nối.
    const db = await this.database.query<{ db: string }>(
      'SELECT current_database() AS db',
    );

    if (db.rows[0]?.db !== 'taxbook_sales_test') {
      throw new ServiceUnavailableException(
        'Kết nối không đúng database sandbox',
      );
    }

    // Lấy cấu hình theo household từ JWT.
    const result =
      await this.database.query<AccountingConfigRow>(
        `SELECT sector_code, time_zone
         FROM public.sales_accounting_config
         WHERE household_id = $1`,
        [householdId],
      );

    const config = result.rows[0];

    if (!config) {
      throw new ServiceUnavailableException(
        'Hộ kinh doanh chưa có cấu hình kế toán',
      );
    }

    if (
      !VALID_SECTORS.includes(config.sector_code as SectorCode) ||
      !['Asia/Ho_Chi_Minh', 'UTC'].includes(config.time_zone)
    ) {
      throw new ServiceUnavailableException(
        'Cấu hình kế toán không hợp lệ',
      );
    }

    const productIds = [...new Set(sale.items.map((item) => item.product_id))];
    const productResult = await this.database.query<ProductIndustryRow>(
      `SELECT id, sector_code
       FROM public.products
       WHERE household_id = $1 AND id = ANY($2::text[]) AND is_active = true`,
      [householdId, productIds],
    );
    const products = new Map(productResult.rows.map((row) => [row.id, row.sector_code]));
    if (products.size !== productIds.length) {
      throw new BadRequestException('Sản phẩm trong đơn không thuộc hộ hoặc không còn hoạt động');
    }
    const grossBySector = new Map<SectorCode, bigint>();
    let subtotal = 0n;
    for (const item of sale.items) {
      const sector = products.get(item.product_id) as SectorCode;
      if (!VALID_SECTORS.includes(sector)) throw new ServiceUnavailableException('Sản phẩm có mã ngành không hợp lệ');
      const line = BigInt(item.qty) * BigInt(item.unit_price_vnd);
      subtotal += line;
      grossBySector.set(sector, (grossBySector.get(sector) ?? 0n) + line);
    }
    if (subtotal > BigInt(Number.MAX_SAFE_INTEGER)) throw new BadRequestException('Tổng đơn vượt giới hạn an toàn');
    const discount = BigInt(sale.discount_vnd ?? 0);
    if (discount > subtotal) throw new BadRequestException('Khoản giảm giá lớn hơn tổng đơn');
    const netTotal = subtotal - discount;
    // Draft accounting rule: spread an order-level discount pro rata by sector;
    // assign the integer remainder deterministically by sector-code order.
    const sectorAmounts = [...grossBySector.entries()].sort(([a], [b]) => a.localeCompare(b)).map(([sectorCode, gross]) => ({
      sectorCode,
      amount: subtotal === 0n ? 0n : gross * netTotal / subtotal,
    }));
    let remainder = netTotal - sectorAmounts.reduce((sum, item) => sum + item.amount, 0n);
    for (const item of sectorAmounts) {
      if (remainder === 0n) break;
      item.amount += 1n;
      remainder -= 1n;
    }
    if (remainder !== 0n) throw new BadRequestException('Không thể phân bổ chiết khấu theo ngành');

    // Sandbox: dùng ngày máy chủ nhận đơn.
    // Chưa coi đồng hồ thiết bị Flutter là nguồn tin cậy.
    const parts = new Intl.DateTimeFormat('en-US', {
      timeZone: config.time_zone,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    }).formatToParts(new Date());

    const getPart = (type: string) =>
      parts.find((part) => part.type === type)?.value;

    const entryDate = [
      getPart('year'),
      getPart('month'),
      getPart('day'),
    ].join('-');

    return {
      entryDate,
      sectorCode: config.sector_code as SectorCode,
      sectorAmounts: sectorAmounts.map(({ sectorCode, amount }) => ({ sectorCode, amountVnd: Number(amount) })),
    };
  }
}
