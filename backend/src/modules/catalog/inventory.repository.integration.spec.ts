import 'reflect-metadata';

import {
  afterAll,
  beforeAll,
  describe,
  expect,
  it,
} from '@jest/globals';

import {
  BadRequestException,
  ConflictException,
  NotFoundException,
} from '@nestjs/common';

import { randomUUID } from 'node:crypto';

import { Database } from '../../common/database';
import { InventoryRepository } from './inventory.repository';
import { ProductRepository } from './product.repository';
import { ProductSectorCode } from './dto/product.dto';
const describeWithDatabase = process.env.DATABASE_URL
  ? describe
  : describe.skip;

describeWithDatabase('Inventory Repository - PostgreSQL', () => {
  let database: Database;
  let inventory: InventoryRepository;
  let products: ProductRepository;
  let sandboxVerified = false;

  const householdA = randomUUID();
  const householdB = randomUUID();

  async function makeProduct() {
    return products.create(householdA, {
      sku: randomUUID(),
      barcode: randomUUID(),
      name: 'Inventory Test Product',
      unit: 'Cai',
      price_vnd: 45000,
      sector_code:
        ProductSectorCode.GOODS_DISTRIBUTION,
    });
  }

  beforeAll(async () => {
    const connection = process.env.DATABASE_URL;

    if (!connection) {
      throw new Error('Thiếu DATABASE_URL');
    }

    const url = new URL(connection);

    if (
      url.hostname !== '127.0.0.1' ||
      url.port !== '5432' ||
      url.pathname !== '/taxbook_sales_test'
    ) {
      throw new Error('SAI SANDBOX');
    }

    database = new Database();

    const check = await database.query(
      `SELECT
         current_database() AS db,
         to_regclass('public.inventory_balances')
           AS balances,
         to_regclass('public.inventory_movements')
           AS movements`,
    );

    if (
      check.rows[0]?.db !== 'taxbook_sales_test' ||
      !check.rows[0]?.balances ||
      !check.rows[0]?.movements
    ) {
      throw new Error(
        'Sai sandbox hoặc thiếu migration Inventory',
      );
    }

    sandboxVerified = true;

    inventory = new InventoryRepository(database);
    products = new ProductRepository(database);
  });

  // TEST 1: Sản phẩm chưa quản lý tồn kho.
  it('Sản phẩm chưa nhập kho trả balance null', async () => {
    const product = await makeProduct();

    expect(
      await inventory.getBalance(
        householdA,
        product.id,
      ),
    ).toBeNull();
  });

  // TEST 2: Nhập kho.
  it('Nhập kho thành công', async () => {
    const product = await makeProduct();

    const movement = await inventory.stockIn(
      householdA,
      product.id,
      100,
      randomUUID(),
    );

    expect(movement).toMatchObject({
      movement_type: 'STOCK_IN',
      quantity_delta: 100,
      balance_after: 100,
      duplicate: false,
    });

    expect(
      await inventory.getBalance(
        householdA,
        product.id,
      ),
    ).toBe(100);
  });

  // TEST 3: Trừ kho khi bán hàng.
  it('Bán hàng làm giảm tồn kho', async () => {
    const product = await makeProduct();

    await inventory.stockIn(
      householdA,
      product.id,
      100,
      randomUUID(),
    );

    const movement = await inventory.saleOut(
      householdA,
      product.id,
      15,
      randomUUID(),
    );

    expect(movement).toMatchObject({
      movement_type: 'SALE_OUT',
      quantity_delta: -15,
      balance_after: 85,
      duplicate: false,
    });

    expect(
      await inventory.getBalance(
        householdA,
        product.id,
      ),
    ).toBe(85);
  });

  // TEST 4: Chống nhập kho trùng.
  it('Gửi lại yêu cầu nhập kho không cộng trùng', async () => {
    const product = await makeProduct();
    const reference = randomUUID();

    const first = await inventory.stockIn(
      householdA,
      product.id,
      100,
      reference,
    );

    const second = await inventory.stockIn(
      householdA,
      product.id,
      100,
      reference,
    );

    expect(second.id).toBe(first.id);
    expect(second.duplicate).toBe(true);

    expect(
      await inventory.getBalance(
        householdA,
        product.id,
      ),
    ).toBe(100);
  });

  // TEST 5: Chống trừ kho trùng.
  it('Đồng bộ lại đơn bán không trừ kho lần hai', async () => {
    const product = await makeProduct();
    const saleId = randomUUID();

    await inventory.stockIn(
      householdA,
      product.id,
      100,
      randomUUID(),
    );

    const first = await inventory.saleOut(
      householdA,
      product.id,
      10,
      saleId,
    );

    const second = await inventory.saleOut(
      householdA,
      product.id,
      10,
      saleId,
    );

    expect(second.id).toBe(first.id);
    expect(second.duplicate).toBe(true);

    expect(
      await inventory.getBalance(
        householdA,
        product.id,
      ),
    ).toBe(90);
  });

  // TEST 6: Cùng reference nhưng khác số lượng.
  it('Từ chối giao dịch trùng nhưng khác số lượng', async () => {
    const product = await makeProduct();
    const reference = randomUUID();

    await inventory.stockIn(
      householdA,
      product.id,
      100,
      reference,
    );

    await expect(
      inventory.stockIn(
        householdA,
        product.id,
        200,
        reference,
      ),
    ).rejects.toThrow(ConflictException);

    expect(
      await inventory.getBalance(
        householdA,
        product.id,
      ),
    ).toBe(100);
  });

  // TEST 7: Không cho tồn kho âm.
  it('Từ chối bán vượt số lượng tồn kho', async () => {
    const product = await makeProduct();
    const saleId = randomUUID();

    await inventory.stockIn(
      householdA,
      product.id,
      5,
      randomUUID(),
    );

    await expect(
      inventory.saleOut(
        householdA,
        product.id,
        6,
        saleId,
      ),
    ).rejects.toThrow(ConflictException);

    expect(
      await inventory.getBalance(
        householdA,
        product.id,
      ),
    ).toBe(5);

    const history = await database.query(
      `SELECT id
       FROM public.inventory_movements
       WHERE household_id = $1
         AND product_id = $2
         AND reference_id = $3`,
      [householdA, product.id, saleId],
    );

    expect(history.rows).toHaveLength(0);
  });

  // TEST 8: Phân tách hộ kinh doanh.
  it('Không được thay đổi tồn kho household khác', async () => {
    const product = await makeProduct();

    await expect(
      inventory.stockIn(
        householdB,
        product.id,
        100,
        randomUUID(),
      ),
    ).rejects.toThrow(NotFoundException);

    await expect(
      inventory.getBalance(
        householdB,
        product.id,
      ),
    ).rejects.toThrow(NotFoundException);
  });

  // TEST 9: Hai thiết bị bán đồng thời.
  it('Không bán vượt tồn kho khi hai thiết bị bán đồng thời', async () => {
    const product = await makeProduct();

    await inventory.stockIn(
      householdA,
      product.id,
      5,
      randomUUID(),
    );

    const results = await Promise.allSettled([
      inventory.saleOut(
        householdA,
        product.id,
        4,
        randomUUID(),
      ),
      inventory.saleOut(
        householdA,
        product.id,
        4,
        randomUUID(),
      ),
    ]);

    const success = results.filter(
      (result) => result.status === 'fulfilled',
    );

    const failed = results.filter(
      (result) => result.status === 'rejected',
    );

    expect(success).toHaveLength(1);
    expect(failed).toHaveLength(1);

    if (failed[0].status === 'rejected') {
      expect(failed[0].reason).toBeInstanceOf(
        ConflictException,
      );
    }

    expect(
      await inventory.getBalance(
        householdA,
        product.id,
      ),
    ).toBe(1);
  });

  // TEST 10: Hai request nhập kho giống nhau.
  it('Hai request đồng thời không nhập kho trùng', async () => {
    const product = await makeProduct();
    const reference = randomUUID();

    const results = await Promise.all([
      inventory.stockIn(
        householdA,
        product.id,
        100,
        reference,
      ),
      inventory.stockIn(
        householdA,
        product.id,
        100,
        reference,
      ),
    ]);

    expect(results[0].id).toBe(results[1].id);

    expect(
      results.filter((item) => item.duplicate),
    ).toHaveLength(1);

    expect(
      await inventory.getBalance(
        householdA,
        product.id,
      ),
    ).toBe(100);
  });

  it('serializes conflicting and independent stock-in references without losing stock', async () => {
    const product = await makeProduct();
    const reference = randomUUID();
    const results = await Promise.allSettled([
      inventory.stockIn(householdA, product.id, 5, reference),
      inventory.stockIn(householdA, product.id, 7, reference),
      inventory.stockIn(householdA, product.id, 11, randomUUID()),
    ]);
    const saved = results.filter((result) => result.status === 'fulfilled').map((result) => result.value);
    const rejected = results.filter((result) => result.status === 'rejected');
    expect(saved).toHaveLength(2);
    expect(rejected).toHaveLength(1);
    expect(rejected[0].reason).toBeInstanceOf(ConflictException);
    const quantities = saved.map((movement) => movement.quantity_delta);
    expect(quantities).toContain(11);
    expect(await inventory.getBalance(householdA, product.id)).toBe(quantities[0] + quantities[1]);
    const history = await database.query(
      `SELECT quantity_delta::int, balance_after::int
       FROM public.inventory_movements
       WHERE household_id = $1 AND product_id = $2 ORDER BY balance_after`,
      [householdA, product.id],
    );
    const [first, second] = history.rows;
    expect(history.rows).toHaveLength(2);
    expect(first.balance_after).toBe(first.quantity_delta);
    expect(second.balance_after).toBe(first.balance_after + second.quantity_delta);
  });

  it('preserves tracked zero and replays a stock-in after the product becomes inactive', async () => {
    const product = await makeProduct();
    const reference = randomUUID();
    const inbound = await inventory.stockIn(householdA, product.id, 2, reference);
    await inventory.saleOut(householdA, product.id, 2, randomUUID());
    await products.update(householdA, product.id, {
      ...product, is_active: false,
    });
    expect(await inventory.getBalance(householdA, product.id)).toBe(0);
    expect(await inventory.stockIn(householdA, product.id, 2, reference)).toEqual({
      ...inbound, duplicate: true,
    });
    await expect(inventory.stockIn(householdA, product.id, 1, randomUUID()))
      .rejects.toThrow(ConflictException);
    await expect(database.query('DELETE FROM public.products WHERE household_id = $1 AND id = $2',
      [householdA, product.id])).rejects.toMatchObject({ code: '23503' });
    expect(await inventory.getBalance(householdA, product.id)).toBe(0);
  });

  // TEST 11: Rollback transaction dùng chung.
  it('Rollback tồn kho khi transaction bên ngoài thất bại', async () => {
    const product = await makeProduct();
    const saleId = randomUUID();

    await inventory.stockIn(
      householdA,
      product.id,
      100,
      randomUUID(),
    );

    await expect(
      database.transaction(async (client) => {
        await inventory.saleOut(
          householdA,
          product.id,
          20,
          saleId,
          client,
        );

        throw new Error('TEST_INVENTORY_ROLLBACK');
      }),
    ).rejects.toThrow('TEST_INVENTORY_ROLLBACK');

    expect(
      await inventory.getBalance(
        householdA,
        product.id,
      ),
    ).toBe(100);

    const result = await database.query(
      `SELECT id
       FROM public.inventory_movements
       WHERE household_id = $1
         AND product_id = $2
         AND reference_id = $3`,
      [householdA, product.id, saleId],
    );

    expect(result.rows).toHaveLength(0);
  });

  // TEST 12 - 15: Số lượng không hợp lệ.
  it.each([0, -1, 1.5, Number.MAX_SAFE_INTEGER + 1])(
    'Từ chối số lượng không hợp lệ: %s',
    async (quantity) => {
      const product = await makeProduct();

      await expect(
        inventory.stockIn(
          householdA,
          product.id,
          quantity,
          randomUUID(),
        ),
      ).rejects.toThrow(BadRequestException);

      expect(
        await inventory.getBalance(
          householdA,
          product.id,
        ),
      ).toBeNull();
    },
  );

  // Dọn dữ liệu kiểm thử theo đúng thứ tự khóa ngoại.
  afterAll(async () => {
    if (!database) return;

    try {
      if (sandboxVerified) {
        await database.transaction(async (client) => {
          await client.query(
            `DELETE FROM public.inventory_movements
             WHERE household_id IN ($1, $2)`,
            [householdA, householdB],
          );

          await client.query(
            `DELETE FROM public.inventory_balances
             WHERE household_id IN ($1, $2)`,
            [householdA, householdB],
          );

          await client.query(
            `DELETE FROM public.product_idempotency
             WHERE household_id IN ($1, $2)`,
            [householdA, householdB],
          );

          await client.query(
            `DELETE FROM public.products
             WHERE household_id IN ($1, $2)`,
            [householdA, householdB],
          );
        });
      }
    } finally {
      await database.onModuleDestroy();
    }
  });
});
