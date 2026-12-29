import { BadRequestException, ConflictException } from '@nestjs/common';
import { createHash } from 'node:crypto';
import type { SqlClient } from '../../common/database';
import type { SyncSaleDto } from './dto/sync-sales.dto';
import { INDUSTRY_GROUPS } from '../tax/tax-parameter-config';
import { allocateSalesRevenue } from './revenue-allocation';

const supportedSectors: ReadonlySet<string> = new Set(INDUSTRY_GROUPS);

export const versionedPostingEnabled = () =>
  process.env.NODE_ENV === 'test' && process.env.SALES_POSTING_V2 === 'true';
export const isVersionedPostingSector = (sector: string) => supportedSectors.has(sector);

export class SalesSnapshotReview extends Error {
  constructor(readonly reason: 'SECTOR_POSTING_UNSUPPORTED' | 'SECTOR_SNAPSHOT_UNVERIFIED') {
    super(reason);
  }
}

export function canonicalSalePayments(payments: SyncSaleDto['payments']) {
  const key = (payment: SyncSaleDto['payments'][number]) =>
    JSON.stringify([payment.method, payment.amount_vnd, payment.reference ?? null]);
  return [...payments].sort((a, b) => {
    const left = key(a);
    const right = key(b);
    return left < right ? -1 : left > right ? 1 : 0;
  });
}

export function validateSalesContract(sale: SyncSaleDto): void {
  const version = sale.posting_version;
  if (version !== undefined && version !== 1 && version !== 2) {
    throw new BadRequestException('Unsupported posting_version');
  }
  for (const item of sale.items) {
    if (version === 2) {
      if (!Number.isInteger(item.product_version) || item.product_version! < 1 ||
          item.product_version! > 2147483647) {
        throw new BadRequestException('Version 2 requires product_version on every sale item');
      }
    } else if (item.product_version !== undefined) {
      throw new BadRequestException('product_version requires posting_version 2');
    }
  }
}

export function salesRequestFingerprint(sale: SyncSaleDto, originalPaymentOrder = false): string | null {
  if (sale.posting_version !== 2) return null;
  // Keep line order for the allocation tie-break. Payment order is not material.
  const canonical = {
    posting_version: 2,
    client_op_id: sale.client_op_id.toLowerCase(),
    local_seq: sale.local_seq,
    client_created_at: sale.client_created_at,
    tmp_number: sale.tmp_number ?? null,
    discount_vnd: sale.discount_vnd ?? 0,
    items: sale.items.map(({ product_id, product_version, qty, unit_price_vnd }) =>
      [product_id, product_version, qty, unit_price_vnd]),
    payments: (originalPaymentOrder ? sale.payments : canonicalSalePayments(sale.payments)).map(({ method, amount_vnd, reference }) =>
      [method, amount_vnd, reference ?? null]),
  };
  return createHash('sha256').update(JSON.stringify(canonical)).digest('hex');
}

export type VersionedRevenueAllocation = NonNullable<Awaited<ReturnType<typeof prepareVersionedRevenue>>>;

export function assertAcceptedSaleContract(
  storedFingerprint: string | null | undefined,
  sale: SyncSaleDto,
): void {
  if ((storedFingerprint ?? null) !== salesRequestFingerprint(sale)) {
    throw new ConflictException('Sale already accepted with a different request');
  }
}

export async function prepareVersionedRevenue(
  client: SqlClient,
  householdId: string,
  sale: SyncSaleDto,
) {
  const revisions = await client.query<{ sector_code: string | null }>(
    `SELECT r.sector_code
     FROM unnest($2::text[], $3::integer[]) WITH ORDINALITY AS i(product_id, version, line_no)
     LEFT JOIN public.product_revisions r
       ON r.household_id = $1 AND r.product_id = i.product_id AND r.version = i.version
     ORDER BY i.line_no`,
    [householdId, sale.items.map((item) => item.product_id),
      sale.items.map((item) => item.product_version)],
  );
  if (revisions.rows.length !== sale.items.length || revisions.rows.some((row) => !row.sector_code)) {
    return null;
  }

  let allocation: ReturnType<typeof allocateSalesRevenue>;
  try {
    allocation = allocateSalesRevenue(sale.items.map((item, index) => ({
      line_no: index + 1,
      sector_code: revisions.rows[index].sector_code!,
      gross_vnd: item.qty * item.unit_price_vnd,
    })), sale.discount_vnd ?? 0);
  } catch (error) {
    if (error instanceof RangeError) throw new BadRequestException(error.message);
    throw error;
  }
  const paid = sale.payments.reduce((sum, payment) => sum + payment.amount_vnd, 0);
  if (!Number.isSafeInteger(paid) || paid !== allocation.order_total_vnd ||
      allocation.lines.reduce((sum, line) => sum + line.net_revenue_vnd, 0) !== paid ||
      allocation.revenue_by_sector.reduce((sum, sector) => sum + sector.amount_vnd, 0) !== paid) {
    throw new BadRequestException('Line, sector, order and payment totals must match');
  }

  return {
    ...allocation,
    lines: allocation.lines.map(({ sector_code, ...line }, index) => ({
      ...line,
      product_id: sale.items[index].product_id,
      sector_code_snapshot: sector_code,
      product_version_snapshot: sale.items[index].product_version,
    })),
  };
}
