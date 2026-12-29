import {
  Injectable,
  BadRequestException,
  ConflictException,
  NotFoundException,
  ServiceUnavailableException,
} from '@nestjs/common';

import { createHash } from 'node:crypto';

import {
  Database,
  type SqlClient,
} from '../../common/database';

import type {
  CreateProductDto,
  UpdateProductDto,
  ProductSectorCode,
} from './dto/product.dto';

export interface ProductRecord {
  id: string;
  sku?: string;
  barcode?: string;
  name: string;
  unit: string;
  price_vnd: number;
  sector_code: ProductSectorCode;
  version: number;
  is_active: boolean;
  updated_at: string;
}
export interface ProductListOptions {
  limit: number;
  updatedSince?: string;
  after?: {
    updated_at: string;
    id: string;
  };
}

export interface ProductPage {
  items: ProductRecord[];
  next_cursor: string | null;
}
interface ProductRow {
  id: string;
  sku: string | null;
  barcode: string | null;
  name: string;
  unit: string;
  price_vnd: string;
  sector_code: ProductSectorCode;
  version: number;
  is_active: boolean;
  updated_at: string;
}

const PRODUCT_COLUMNS = `
  id,
  sku,
  barcode,
  name,
  unit,
  price_vnd::text AS price_vnd,
  sector_code,
  version,
  is_active,
  to_char(
  updated_at AT TIME ZONE 'UTC',
  'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
) AS updated_at
`;

@Injectable()
export class ProductRepository {
  constructor(
    private readonly database: Database,
  ) {}

  async findRevision(
    householdId: string,
    productId: string,
    version: number,
  ): Promise<{ version: number; sector_code: ProductSectorCode } | null> {
    return this.database.transaction(async (client) => {
      await this.assertSandbox(client);
      const result = await client.query<{
        version: number;
        sector_code: ProductSectorCode;
      }>(
        `SELECT version, sector_code
         FROM public.product_revisions
         WHERE household_id = $1 AND product_id = $2 AND version = $3`,
        [householdId, productId, version],
      );
      return result.rows[0] ?? null;
    });
  }

  // Bảo vệ database của nhóm.
  private async assertSandbox(
    client: SqlClient,
  ): Promise<void> {
    const result = await client.query<{
      db: string;
    }>('SELECT current_database() AS db');

    if (
      result.rows[0]?.db !== 'taxbook_sales_test'
    ) {
      throw new ServiceUnavailableException(
        'Catalog chưa được phép chạy ngoài sandbox',
      );
    }
  }

  private toProduct(row: ProductRow): ProductRecord {
    return {
      id: row.id,
      ...(row.sku !== null
        ? { sku: row.sku }
        : {}),
      ...(row.barcode !== null
        ? { barcode: row.barcode }
        : {}),
      name: row.name,
      unit: row.unit,
      price_vnd: Number(row.price_vnd),
      sector_code: row.sector_code,
      version: row.version,
      is_active: row.is_active,
      updated_at: row.updated_at,
    };
  }

  private async lockChanges(client: SqlClient, householdId: string): Promise<void> {
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1), hashtext($2))', ['catalog-changes', householdId]);
  }

  async changesSince(householdId: string, since: string) {
    return this.database.transaction(async client => {
      await this.assertSandbox(client);
      // Wait for in-flight writes before choosing the boundary. Leave the current
      // microsecond open so a write immediately after this pull cannot be skipped.
      await this.lockChanges(client, householdId);
      const { rows: [clock] } = await client.query<{ server_time: string }>(`
        SELECT to_char((clock_timestamp() - interval '1 microsecond') AT TIME ZONE 'UTC',
          'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') AS server_time`);
      const { rows } = await client.query<ProductRow>(`
        SELECT ${PRODUCT_COLUMNS} FROM public.products
        WHERE household_id = $1 AND updated_at > $2::timestamptz AND updated_at <= $3::timestamptz
        ORDER BY updated_at, id`, [householdId, since, clock.server_time]);
      return { products: rows.map(row => this.toProduct(row)), server_time: clock.server_time };
    });
  }

  // Tạo dấu vân tay ổn định cho request.
  private fingerprint(dto: CreateProductDto): string {
    const payload = {
      ...(dto.id !== undefined ? { id: dto.id } : {}),
      sku: dto.sku ?? null,
      barcode: dto.barcode ?? null,
      name: dto.name,
      unit: dto.unit,
      price_vnd: dto.price_vnd,
      sector_code: dto.sector_code,
    };
    return createHash('sha256')
      .update(JSON.stringify(payload))
      .digest('hex');
  }

  private handleDatabaseError(
    error: unknown,
  ): never {
    const pgError = error as {
      code?: string;
      constraint?: string;
    } | null;

    if (
      pgError?.code === '23505' &&
      pgError.constraint ===
        'uq_products_household_barcode'
    ) {
      throw new ConflictException(
        'Mã vạch đã tồn tại trong hộ kinh doanh',
      );
    }

    if (
      pgError?.code === '23505' &&
      (pgError.constraint === 'products_pkey' ||
        pgError.constraint === 'products_household_id_id_key')
    ) {
      throw new ConflictException(
        'Mã sản phẩm đã tồn tại trong hộ kinh doanh',
      );
    }

    throw error;
  }

  // =========================================
  // 1. TẠO SẢN PHẨM
  // =========================================

  async create(
    householdId: string,
    dto: CreateProductDto,
    idempotencyKey?: string,
  ): Promise<ProductRecord> {
    const key = idempotencyKey?.toLowerCase();

    if (
      key !== undefined &&
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(key)
    ) {
      throw new BadRequestException(
        'Idempotency-Key không hợp lệ',
      );
    }

    const fingerprint = this.fingerprint(dto);

    try {
      return await this.database.transaction(
        async (client) => {
          await this.assertSandbox(client);
          await this.lockChanges(client, householdId);

          if (key !== undefined) {
            // Khóa request để chống tạo trùng
            // khi nhiều request chạy đồng thời.
            await client.query(
              `SELECT pg_advisory_xact_lock(
                 hashtextextended($1, 0)
               )`,
              [
                JSON.stringify([
                  'catalog-create',
                  householdId,
                  key,
                ]),
              ],
            );

            const existing = await client.query<{
              fingerprint: string;
              response: ProductRecord;
            }>(
              `SELECT fingerprint, response
               FROM public.product_idempotency
               WHERE household_id = $1
                 AND idempotency_key = $2`,
              [householdId, key],
            );

            if (existing.rows.length) {
              const saved = existing.rows[0];

              if (
                saved.fingerprint !== fingerprint
              ) {
                throw new ConflictException(
                  'Idempotency-Key đã được dùng cho dữ liệu khác',
                );
              }

              return saved.response;
            }
          }

          if (dto.id !== undefined) {
            const existingId = await client.query(
              `SELECT 1
               FROM public.products
               WHERE household_id = $1
                 AND id = $2
               FOR KEY SHARE`,
              [householdId, dto.id],
            );

            if (existingId.rows.length) {
              throw new ConflictException(
                'Mã sản phẩm đã tồn tại trong hộ kinh doanh',
              );
            }
          }

          const result =
            await client.query<ProductRow>(
              `INSERT INTO public.products (
                 id,
                 household_id,
                 sku,
                 barcode,
                 name,
                 unit,
                 price_vnd,
                 sector_code,
                 updated_at
               )
               VALUES (COALESCE($1, gen_random_uuid()::text), $2, $3, $4, $5, $6, $7, $8, clock_timestamp())
               RETURNING ${PRODUCT_COLUMNS}`,
              [
                dto.id ?? null,
                householdId,
                dto.sku ?? null,
                dto.barcode ?? null,
                dto.name,
                dto.unit,
                dto.price_vnd,
                dto.sector_code,
              ],
            );

          const product = this.toProduct(
            result.rows[0],
          );

          if (key !== undefined) {
            await client.query(
              `INSERT INTO public.product_idempotency (
                 household_id,
                 idempotency_key,
                 fingerprint,
                 response
               )
               VALUES ($1, $2, $3, $4::jsonb)`,
              [
                householdId,
                key,
                fingerprint,
                JSON.stringify(product),
              ],
            );
          }

          return product;
        },
      );
    } catch (error) {
      return this.handleDatabaseError(error);
    }
  }

  // =========================================
  // 2. CẬP NHẬT SẢN PHẨM
  // =========================================

  async update(
    householdId: string,
    productId: string,
    dto: UpdateProductDto,
  ): Promise<ProductRecord> {
    try {
      return await this.database.transaction(
        async (client) => {
          await this.assertSandbox(client);
          await this.lockChanges(client, householdId);

          const existing = await client.query<{
            version: number;
          }>(
            `SELECT version
             FROM public.products
             WHERE id = $1
               AND household_id = $2
             FOR UPDATE`,
            [productId, householdId],
          );

          if (!existing.rows.length) {
            throw new NotFoundException(
              'Không tìm thấy sản phẩm',
            );
          }

          if (
            existing.rows[0].version !== dto.version
          ) {
            throw new ConflictException(
              'Version sản phẩm không còn hợp lệ',
            );
          }

          if (dto.version >= 2147483647) {
            throw new ConflictException(
              'Version sản phẩm đã đạt giới hạn',
            );
          }

          const result =
            await client.query<ProductRow>(
              `UPDATE public.products
               SET
                 sku = $3,
                 barcode = $4,
                 name = $5,
                 unit = $6,
                 price_vnd = $7,
                 sector_code = $8,
                 is_active = COALESCE(
                   $9::boolean, is_active
                 ),
                 version = version + 1,
                 updated_at = clock_timestamp()
               WHERE id = $1
                 AND household_id = $2
                 AND version = $10
               RETURNING ${PRODUCT_COLUMNS}`,
              [
                productId,
                householdId,
                dto.sku ?? null,
                dto.barcode ?? null,
                dto.name,
                dto.unit,
                dto.price_vnd,
                dto.sector_code,
                dto.is_active ?? null,
                dto.version,
              ],
            );

          if (!result.rows.length) {
            throw new ConflictException(
              'Sản phẩm đã được cập nhật',
            );
          }

          return this.toProduct(result.rows[0]);
        },
      );
    } catch (error) {
      return this.handleDatabaseError(error);
    }
  }

  // =========================================
  // 3. TRA CỨU THEO BARCODE
  // =========================================
async list(
  householdId: string,
  options: ProductListOptions,
): Promise<ProductPage> {
  return this.database.transaction(
    async (client) => {
      await this.assertSandbox(client);

      const result = await client.query<ProductRow>(
        `SELECT ${PRODUCT_COLUMNS}
         FROM public.products
         WHERE household_id = $1

           AND (
             $2::timestamptz IS NULL
             OR updated_at > $2::timestamptz
           )

           AND (
             $3::timestamptz IS NULL
             OR (updated_at, id) >
                ($3::timestamptz, $4::text)
           )

         ORDER BY updated_at ASC, id ASC
         LIMIT $5`,
        [
          householdId,
          options.updatedSince ?? null,
          options.after?.updated_at ?? null,
          options.after?.id ?? null,
          options.limit + 1,
        ],
      );

      const hasMore =
        result.rows.length > options.limit;

      const items = result.rows
        .slice(0, options.limit)
        .map((row) => this.toProduct(row));

      const last = items[items.length - 1];

      const nextCursor =
        hasMore && last
          ? Buffer.from(
              JSON.stringify({
                updated_at: last.updated_at,
                id: last.id,
              }),
              'utf8',
            ).toString('base64url')
          : null;

      return {
        items,
        next_cursor: nextCursor,
      };
    },
  );
}
  async findByBarcode(
    householdId: string,
    barcode: string,
  ): Promise<ProductRecord> {
    return this.database.transaction(
      async (client) => {
        await this.assertSandbox(client);

        const result =
          await client.query<ProductRow>(
            `SELECT ${PRODUCT_COLUMNS}
             FROM public.products
             WHERE household_id = $1
               AND barcode = $2`,
            [householdId, barcode],
          );

        if (!result.rows.length) {
          throw new NotFoundException(
            'Không tìm thấy mã vạch sản phẩm',
          );
        }

        return this.toProduct(result.rows[0]);
      },
    );
  }
}
