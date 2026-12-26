import {
  Injectable,
  BadRequestException,
  ConflictException,
  NotFoundException,
  ServiceUnavailableException,
} from '@nestjs/common';

import {
  Database,
  type SqlClient,
} from '../../common/database';

type MovementType = 'STOCK_IN' | 'SALE_OUT' | 'SALE_RETURN';

interface MovementRow {
  id: string;
  product_id: string;
  movement_type: MovementType;
  quantity_delta: string;
  balance_after: string;
  reference_id: string;
}

export interface InventoryMovement {
  id: string;
  product_id: string;
  movement_type: MovementType;
  quantity_delta: number;
  balance_after: number;
  reference_id: string;
  duplicate: boolean;
}

@Injectable()
export class InventoryRepository {
  constructor(
    private readonly database: Database,
  ) {}

  // Bao ve database cua nhom.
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
        'Inventory chỉ được chạy trên sandbox',
      );
    }
  }

  private validateInput(
    householdId: string,
    productId: string,
    quantity: number,
    referenceId: string,
  ): void {
    if (
      typeof householdId !== 'string' ||
      !householdId.trim() ||
      typeof productId !== 'string' ||
      !productId.trim() ||
      typeof referenceId !== 'string' ||
      !referenceId.trim()
    ) {
      throw new BadRequestException(
        'Thiếu thông tin giao dịch tồn kho',
      );
    }

    if (
      !Number.isSafeInteger(quantity) ||
      quantity <= 0
    ) {
      throw new BadRequestException(
        'Số lượng phải là số nguyên dương',
      );
    }
  }

  private toMovement(
    row: MovementRow,
    duplicate: boolean,
  ): InventoryMovement {
    return {
      id: row.id,
      product_id: row.product_id,
      movement_type: row.movement_type,
      quantity_delta: Number(row.quantity_delta),
      balance_after: Number(row.balance_after),
      reference_id: row.reference_id,
      duplicate,
    };
  }

  // ========================================
  // 1. NHAP KHO
  // ========================================

  async stockIn(
    householdId: string,
    productId: string,
    quantity: number,
    referenceId: string,
    transactionClient?: SqlClient,
  ): Promise<InventoryMovement> {
    return this.changeStock(
      householdId,
      productId,
      quantity,
      referenceId,
      'STOCK_IN',
      transactionClient,
    );
  }

  // ========================================
  // 2. TRU KHO KHI BAN HANG
  // ========================================

  async saleOut(
    householdId: string,
    productId: string,
    quantity: number,
    saleId: string,
    transactionClient?: SqlClient,
  ): Promise<InventoryMovement> {
    return this.changeStock(
      householdId,
      productId,
      quantity,
      saleId,
      'SALE_OUT',
      transactionClient,
    );
  }

  async returnCanceledSale(householdId: string, saleId: string, client: SqlClient) {
    const movements = await client.query<{ product_id: string; quantity: string }>(
      `SELECT product_id, (-quantity_delta)::text AS quantity FROM public.inventory_movements
       WHERE household_id = $1 AND reference_id = $2 AND movement_type = 'SALE_OUT'
       ORDER BY product_id`,
      [householdId, saleId],
    );
    for (const row of movements.rows) {
      await this.changeStock(householdId, row.product_id, Number(row.quantity), saleId, 'SALE_RETURN', client);
    }
  }

  async returnRefundedItems(
    householdId: string,
    refundId: string,
    returned: readonly { product_id: string; qty: number }[],
    client: SqlClient,
  ) {
    for (const item of returned) {
      await this.changeStock(householdId, item.product_id, item.qty, refundId, 'SALE_RETURN', client);
    }
  }

  // ========================================
  // 3. XU LY GIAO DICH TON KHO
  // ========================================

  private async changeStock(
    householdId: string,
    productId: string,
    quantity: number,
    referenceId: string,
    movementType: MovementType,
    transactionClient?: SqlClient,
  ): Promise<InventoryMovement> {
    this.validateInput(
      householdId,
      productId,
      quantity,
      referenceId,
    );

    const delta =
      movementType === 'SALE_OUT'
        ? -quantity
        : quantity;

    const execute = async (
      client: SqlClient,
    ): Promise<InventoryMovement> => {
      await this.assertSandbox(client);

      // Khoa san pham de xu ly dong thoi an toan.
      const product = await client.query<{
        is_active: boolean;
      }>(
        `SELECT is_active
         FROM public.products
         WHERE household_id = $1
           AND id = $2
         FOR UPDATE`,
        [householdId, productId],
      );

      if (!product.rows.length) {
        throw new NotFoundException(
          'Không tìm thấy sản phẩm',
        );
      }

      // Kiem tra giao dich da xu ly hay chua.
      const existing =
        await client.query<MovementRow>(
          `SELECT
             id,
             product_id,
             movement_type,
             quantity_delta::text,
             balance_after::text,
             reference_id
           FROM public.inventory_movements
           WHERE household_id = $1
             AND product_id = $2
             AND movement_type = $3
             AND reference_id = $4`,
          [
            householdId,
            productId,
            movementType,
            referenceId,
          ],
        );

      if (existing.rows.length) {
        const saved = existing.rows[0];

        if (
          Number(saved.quantity_delta) !== delta
        ) {
          throw new ConflictException(
            'Giao dịch tồn kho đã tồn tại với số lượng khác',
          );
        }

        return this.toMovement(saved, true);
      }

      if (movementType !== 'SALE_RETURN' && !product.rows[0].is_active) {
        throw new ConflictException(
          'Sản phẩm đã ngừng kinh doanh',
        );
      }

      // Khoi tao ton kho khi nhap lan dau.
      if (movementType === 'STOCK_IN') {
        await client.query(
          `INSERT INTO public.inventory_balances (
             household_id,
             product_id,
             quantity
           )
           VALUES ($1, $2, 0)
           ON CONFLICT (
             household_id,
             product_id
           ) DO NOTHING`,
          [householdId, productId],
        );
      }

      // Khoa ban ghi ton kho.
      const balance = await client.query<{
        quantity: string;
      }>(
        `SELECT quantity::text
         FROM public.inventory_balances
         WHERE household_id = $1
           AND product_id = $2
         FOR UPDATE`,
        [householdId, productId],
      );

      if (!balance.rows.length) {
        throw new ConflictException(
          'Sản phẩm chưa được khởi tạo tồn kho',
        );
      }

      const current = BigInt(
        balance.rows[0].quantity,
      );

      const next = current + BigInt(delta);

      if (next < 0n) {
        throw new ConflictException(
          'Số lượng tồn kho không đủ',
        );
      }

      if (
        next > BigInt(Number.MAX_SAFE_INTEGER)
      ) {
        throw new ConflictException(
          'Số lượng tồn kho vượt giới hạn',
        );
      }

      // Cap nhat so luong ton kho.
      await client.query(
        `UPDATE public.inventory_balances
         SET quantity = $3,
             updated_at = clock_timestamp()
         WHERE household_id = $1
           AND product_id = $2`,
        [
          householdId,
          productId,
          next.toString(),
        ],
      );

      // Luu lich su bien dong.
      const result =
        await client.query<MovementRow>(
          `INSERT INTO public.inventory_movements (
             household_id,
             product_id,
             movement_type,
             quantity_delta,
             balance_after,
             reference_id
           )
           VALUES ($1, $2, $3, $4, $5, $6)
           RETURNING
             id,
             product_id,
             movement_type,
             quantity_delta::text,
             balance_after::text,
             reference_id`,
          [
            householdId,
            productId,
            movementType,
            delta,
            next.toString(),
            referenceId,
          ],
        );

      return this.toMovement(
        result.rows[0],
        false,
      );
    };

    // Cho phep dung chung transaction cua Sales.
    if (transactionClient) {
      return execute(transactionClient);
    }

    return this.database.transaction(execute);
  }

  // ========================================
  // 4. TRA CUU TON KHO
  // ========================================
// Tru ton kho cho toan bo don ban.
async recordAcceptedSale(
  householdId: string,
  saleId: string,
  items: ReadonlyArray<{
    product_id: string;
    qty: number;
  }>,
  client: SqlClient,
): Promise<InventoryMovement[]> {
  await this.assertSandbox(client);

  // Gom cac dong trung san pham.
  const quantities = new Map<string, number>();

  for (const item of items) {
    this.validateInput(
      householdId,
      item.product_id,
      item.qty,
      saleId,
    );

    const total =
      (quantities.get(item.product_id) ?? 0) +
      item.qty;

    if (!Number.isSafeInteger(total)) {
      throw new BadRequestException(
        'Tổng số lượng sản phẩm vượt giới hạn',
      );
    }

    quantities.set(item.product_id, total);
  }

  const movements: InventoryMovement[] = [];

  // Khoa san pham theo thu tu co dinh
  // de giam nguy co deadlock.
  const productIds = [...quantities.keys()].sort();

  for (const productId of productIds) {
    const product = await client.query<{
      is_active: boolean;
    }>(
      `SELECT is_active
       FROM public.products
       WHERE household_id = $1
         AND id = $2
       FOR UPDATE`,
      [householdId, productId],
    );

    if (!product.rows.length) {
      throw new ConflictException(
        'Đơn bán chứa sản phẩm không tồn tại',
      );
    }

    if (!product.rows[0].is_active) {
      throw new ConflictException(
        'Đơn bán chứa sản phẩm đã ngừng kinh doanh',
      );
    }

    const balance = await client.query(
      `SELECT quantity
       FROM public.inventory_balances
       WHERE household_id = $1
         AND product_id = $2
       FOR UPDATE`,
      [householdId, productId],
    );

    // San pham chua bat theo doi ton kho.
    if (!balance.rows.length) {
      continue;
    }

    const movement = await this.saleOut(
      householdId,
      productId,
      quantities.get(productId)!,
      saleId,
      client,
    );

    movements.push(movement);
  }

  return movements;
}
  async getBalance(
    householdId: string,
    productId: string,
  ): Promise<number | null> {
    return this.database.transaction(
      async (client) => {
        await this.assertSandbox(client);

        const result = await client.query<{
          quantity: string | null;
        }>(
          `SELECT b.quantity::text
           FROM public.products p
           LEFT JOIN public.inventory_balances b
             ON b.household_id = p.household_id
            AND b.product_id = p.id
           WHERE p.household_id = $1
             AND p.id = $2`,
          [householdId, productId],
        );

        if (!result.rows.length) {
          throw new NotFoundException(
            'Không tìm thấy sản phẩm',
          );
        }

        const quantity = result.rows[0].quantity;

        return quantity === null
          ? null
          : Number(quantity);
      },
    );
  }
}
