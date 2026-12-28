
import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';

import { Database } from '../../common/database';
import { invalid } from '../../common/http';
import { isUUID } from 'class-validator';
import type { InvoiceOutboxStatus } from './invoice-outbox.repository';

const INVOICE_STATUSES = ['ISSUED', 'SENT', 'REJECTED', 'CANCELED'] as const;
const invoiceFields = `i.*, s.total_vnd::float8 AS total_vnd,
  CASE WHEN i.series = 'MOCK-DEMO' AND i.provider_ref LIKE 'MOCK-%'
  THEN 'SANDBOX' ELSE 'UNVERIFIED' END AS issuance_mode`;

export interface IssuanceRow {
  sale_id: string;
  invoice_id: string | null;
  issuance_status: InvoiceOutboxStatus | InvoiceStatus | 'NOT_REQUESTED';
  attempts: number;
  next_retry_at: Date | null;
}

export type InvoiceStatus =
  | 'ISSUED'
  | 'SENT'
  | 'REJECTED'
  | 'CANCELED';

export type InvoiceRecord = {
  id: string;
  sale_id: string;
  series: string;
  number: string;
  status: InvoiceStatus;
  provider_ref: string | null;
  issued_at: Date | null;
  attempts: number;
  last_error: string | null;
  created_at: Date;
};
export type InvoiceDetailRecord = InvoiceRecord & {
  issuance_mode: 'SANDBOX' | 'UNVERIFIED';
  total_vnd: number;
  seller_name: string | null;
  business_group: string | null;
  tax_code: string | null;
  items: Array<{
    product_id: string;
    name: string | null;
    quantity: number;
    line_total_vnd: number;
  }>;
};

export interface IssuedInvoiceInput {
  id: string;
  sale_id: string;
  series: string;
  number: string;
  provider_ref: string;
  issued_at: string;
}
@Injectable()
export class InvoiceRepository {
  constructor(
    private readonly database: Database,
  ) {}

  async list(household: string, query: { status?: unknown; limit?: unknown; cursor?: unknown; page?: unknown; per_page?: unknown }) {
    if (query.page !== undefined || query.per_page !== undefined) {
      return this.listMobilePage(household, query);
    }
    const { status, cursor } = query;
    const limit = query.limit === undefined ? 50 : typeof query.limit === 'string' && /^\d+$/.test(query.limit)
      ? Number(query.limit) : NaN;
    if (!Number.isInteger(limit) || limit < 1 || limit > 200) invalid('limit', 'Expected 1–200');
    if (status !== undefined && !INVOICE_STATUSES.includes(status as InvoiceStatus)) {
      invalid('status', 'Unknown invoice status');
    }
    let after: { time: string; id: string } | undefined;
    if (cursor !== undefined) {
      try {
        if (typeof cursor !== 'string' || cursor.length > 2048 || !/^[\w-]+$/.test(cursor)) throw new Error();
        const decoded = JSON.parse(Buffer.from(cursor, 'base64url').toString('utf8'));
        if (decoded.household !== household || decoded.status !== (status ?? null) ||
            typeof decoded.id !== 'string' || !decoded.id || decoded.id.length > 200 ||
            typeof decoded.time !== 'string' || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}Z$/.test(decoded.time) ||
            !Number.isFinite(Date.parse(decoded.time)) ||
            new Date(decoded.time).toISOString() !== decoded.time.replace(/\d{3}Z$/, 'Z')) throw new Error();
        after = { time: decoded.time, id: decoded.id };
      } catch {
        invalid('cursor', 'Invalid cursor for this household and filter');
      }
    }
    const { rows } = await this.database.query<InvoiceRecord & { cursor_time: string }>(
      `SELECT ${invoiceFields},
         to_char(i.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') AS cursor_time
       FROM public.invoices i JOIN public.sales s ON s.id=i.sale_id
       WHERE s.household_id=$1 AND ($2::text IS NULL OR i.status=$2)
         AND ($3::timestamptz IS NULL OR (i.created_at, i.id)<($3::timestamptz, $4::text))
       ORDER BY i.created_at DESC, i.id DESC LIMIT $5`,
      [household, status ?? null, after?.time ?? null, after?.id ?? null, limit + 1],
    );
    const page = rows.slice(0, limit);
    const last = page.at(-1);
    return {
      items: page.map(({ cursor_time: _cursorTime, ...invoice }) => invoice),
      next_cursor: last && rows.length > limit ? Buffer.from(JSON.stringify({
        household, status: status ?? null, time: last.cursor_time, id: last.id,
      })).toString('base64url') : null,
    };
  }

  private async listMobilePage(
    household: string,
    query: { status?: unknown; limit?: unknown; cursor?: unknown; page?: unknown; per_page?: unknown },
  ) {
    const integer = (value: unknown, fallback: number) => value === undefined ? fallback :
      typeof value === 'string' && /^\d+$/.test(value) ? Number(value) : NaN;
    const page = integer(query.page, 1);
    const size = integer(query.per_page, 20);
    const offset = (page - 1) * size;
    if (query.limit !== undefined || query.cursor !== undefined || !Number.isSafeInteger(offset) ||
        page < 1 || !Number.isInteger(size) || size < 1 || size > 200) {
      invalid('page', 'Expected positive page and per_page (1–200), without cursor or limit');
    }
    const aliases: Record<string, string[]> = {
      pending: [], issued: ['ISSUED', 'SENT'], error: ['REJECTED'],
    };
    const status = query.status;
    if (status !== undefined && (typeof status !== 'string' ||
        (!Object.hasOwn(aliases, status) && !INVOICE_STATUSES.includes(status as InvoiceStatus)))) {
      invalid('status', 'Unknown invoice status');
    }
    const filter = status === undefined ? null : aliases[status as string] ?? [status];
    const { rows: [result] } = await this.database.query<{ data: InvoiceRecord[]; total: number }>(
      `WITH matching AS (
         SELECT ${invoiceFields} FROM public.invoices i JOIN public.sales s ON s.id=i.sale_id
         WHERE s.household_id=$1 AND ($2::text[] IS NULL OR i.status=ANY($2))
       ), page AS (
         SELECT * FROM matching ORDER BY created_at DESC,id DESC LIMIT $3 OFFSET $4
       )
       SELECT COALESCE((SELECT jsonb_agg(page ORDER BY created_at DESC,id DESC) FROM page), '[]') AS data,
         (SELECT COUNT(*)::float8 FROM matching) AS total`, [household, filter, size, offset],
    );
    return { data: result.data, meta: { page, total: result.total } };
  }

  async findById(household: string, invoiceId: string) {
    // Older sale lines have no name snapshot. Resolve the current catalog name
    // within the same household; keep the original sale quantity and amounts.
    const { rows: [invoice] } = await this.database.query<InvoiceDetailRecord>(
      `SELECT ${invoiceFields}, h.owner_name AS seller_name,
         h.sector_code AS business_group, h.tax_code, COALESCE((
           SELECT jsonb_agg(jsonb_build_object(
             'product_id', l.product_id, 'name', p.name,
             'quantity', l.qty, 'line_total_vnd', l.line_total_vnd
           ) ORDER BY l.line_no)
           FROM public.sale_items l
           LEFT JOIN public.products p ON p.id=l.product_id AND p.household_id=s.household_id
           WHERE l.sale_id=s.id
         ), '[]') AS items
       FROM public.invoices i JOIN public.sales s ON s.id=i.sale_id
       LEFT JOIN public.households h ON h.household_id=s.household_id
       WHERE s.household_id=$1 AND i.id=$2`, [household, invoiceId],
    );
    if (!invoice) throw new NotFoundException('Invoice not found');
    return invoice;
  }

  async issuanceBySale(household: string, saleId: string) {
    const { rows: [result] } = await this.database.query<IssuanceRow & { invoice: InvoiceRecord | null }>(
      `SELECT s.id AS sale_id, COALESCE(i.id, o.invoice_id) AS invoice_id,
         COALESCE(o.status, CASE WHEN i.id IS NULL THEN 'NOT_REQUESTED' ELSE i.status END) AS issuance_status,
         COALESCE(o.attempts, i.attempts, 0) AS attempts, o.next_retry_at,
         CASE WHEN i.id IS NOT NULL THEN to_jsonb(i) || jsonb_build_object(
           'total_vnd', s.total_vnd, 'issuance_mode',
           CASE WHEN i.series='MOCK-DEMO' AND i.provider_ref LIKE 'MOCK-%'
             THEN 'SANDBOX' ELSE 'UNVERIFIED' END
         ) END AS invoice
       FROM public.sales s
       LEFT JOIN public.invoice_outbox o ON o.household_id=s.household_id AND o.sale_id=s.id
       LEFT JOIN LATERAL (
         SELECT * FROM public.invoices WHERE sale_id=s.id ORDER BY created_at DESC,id DESC LIMIT 1
       ) i ON TRUE
       WHERE s.household_id=$1 AND s.id=$2`, [household, saleId],
    );
    if (!result) throw new NotFoundException('Sale not found');
    return result;
  }

  async retry(household: string, invoiceId: string, key?: string) {
    if (key !== undefined && !isUUID(key)) invalid('Idempotency-Key', 'Expected a UUID');
    // Older Mobile versions omit the header; the one-per-invoice retry still has a stable identity.
    const requestKey = key?.toLowerCase() ?? '00000000-0000-0000-0000-000000000000';
    return this.database.transaction(async (client) => {
      const { rows: [job] } = await client.query<IssuanceRow & { manual_retry_key: string | null; retry_safe: boolean }>(
        `SELECT sale_id, invoice_id, status AS issuance_status, attempts, next_retry_at, manual_retry_key, retry_safe
         FROM public.invoice_outbox WHERE household_id=$1 AND invoice_id=$2 FOR UPDATE`, [household, invoiceId],
      );
      if (!job) throw new NotFoundException('Invoice request not found');
      const { manual_retry_key: previous, retry_safe: safe, ...result } = job;
      if (previous === requestKey) return result;
      if (previous || !safe || job.issuance_status !== 'RETRY') {
        throw new ConflictException('Only a scheduled retry with confirmed non-issuance can be expedited once');
      }
      const { rows: [updated] } = await client.query<IssuanceRow>(
        `UPDATE public.invoice_outbox SET manual_retry_key=$3, next_retry_at=LEAST(next_retry_at, NOW()), updated_at=NOW()
         WHERE household_id=$1 AND invoice_id=$2
         RETURNING sale_id, invoice_id, status AS issuance_status, attempts, next_retry_at`,
        [household, invoiceId, requestKey],
      );
      return updated;
    });
  }

  // Tìm hóa đơn theo đơn bán và hộ kinh doanh
  async findBySale(
    householdId: string,
    saleId: string,
  ): Promise<InvoiceRecord | null> {
    if (!householdId?.trim() || !saleId?.trim()) {
      throw new BadRequestException(
        'Thiếu mã hộ kinh doanh hoặc đơn bán',
      );
    }

    const result = await this.database.query<InvoiceRecord>(
      `SELECT
        i.id,
        i.sale_id,
        i.series,
        i.number,
        i.status,
        i.provider_ref,
        i.issued_at,
        i.attempts,
        i.last_error,
        i.created_at
      FROM invoices i
      INNER JOIN sales s
        ON s.id = i.sale_id
      WHERE s.household_id = $1
        AND i.sale_id = $2
      ORDER BY i.created_at DESC, i.id DESC
      LIMIT 1`,
      [householdId, saleId],
    );

    return result.rows[0] ?? null;
  }

  // Lưu hóa đơn đã được Mock Provider phát hành
  async saveIssued(
    householdId: string,
    input: IssuedInvoiceInput,
  ): Promise<InvoiceRecord> {
    if (
      !householdId?.trim() ||
      !input ||
      !input.id?.trim() ||
      !input.sale_id?.trim() ||
      !input.series?.trim() ||
      !input.number?.trim() ||
      !input.provider_ref?.trim() ||
      !input.issued_at ||
      !Number.isFinite(Date.parse(input.issued_at))
    ) {
      throw new BadRequestException(
        'Thông tin hóa đơn không hợp lệ',
      );
    }

    return this.database.transaction(async (client) => {
      // Khóa đơn bán để tránh hai yêu cầu đồng thời
      // tạo nhiều hóa đơn cho cùng một đơn.
      const sale = await client.query(
        `SELECT id
         FROM sales
         WHERE id = $1 AND household_id = $2
         FOR UPDATE`,
        [input.sale_id, householdId],
      );

      if (!sale.rows.length) {
        throw new NotFoundException(
          'Không tìm thấy đơn bán thuộc hộ kinh doanh',
        );
      }

      // Nếu hóa đơn đã được lưu, kiểm tra tính nhất quán.
      const existing = await client.query<InvoiceRecord>(
        `SELECT *
         FROM invoices
         WHERE sale_id = $1
         ORDER BY created_at DESC, id DESC
         LIMIT 1`,
        [input.sale_id],
      );

      if (existing.rows.length) {
        const previous = existing.rows[0];

        if (
          previous.id === input.id &&
          previous.series === input.series &&
          previous.number === input.number &&
          previous.provider_ref === input.provider_ref
        ) {
          // Yêu cầu lặp lại: không tạo thêm hóa đơn.
          return previous;
        }

        throw new ConflictException(
          'Đơn bán đã có hóa đơn khác',
        );
      }

      const result = await client.query<InvoiceRecord>(
        `INSERT INTO invoices (
          id,
          sale_id,
          series,
          number,
          status,
          provider_ref,
          issued_at,
          attempts,
          last_error
        )
        VALUES (
          $1, $2, $3, $4,
          'ISSUED', $5, $6, 1, NULL
        )
        RETURNING *`,
        [
          input.id,
          input.sale_id,
          input.series,
          input.number,
          input.provider_ref,
          input.issued_at,
        ],
      );

      return result.rows[0];
    });
  }

}
