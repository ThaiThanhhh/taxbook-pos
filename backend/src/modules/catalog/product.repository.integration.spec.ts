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
import { readFile } from 'node:fs/promises';

import { Database } from '../../common/database';
import { ProductRepository } from './product.repository';

import {
  CreateProductDto,
  ProductSectorCode,
} from './dto/product.dto';

const describeWithDatabase = process.env.DATABASE_URL
  ? describe
  : describe.skip;

describeWithDatabase('Product Repository - PostgreSQL', () => {
  let database: Database;
  let repository: ProductRepository;
  let sandboxVerified = false;

  const householdA = randomUUID();
  const householdB = randomUUID();

  function makeProduct(
    overrides: Partial<CreateProductDto> = {},
  ): CreateProductDto {
    return {
      sku: randomUUID(),
      barcode: `000${randomUUID()}`,
      name: 'Test Product',
      unit: 'Cai',
      price_vnd: 45000,
      sector_code:
        ProductSectorCode.GOODS_DISTRIBUTION,
      ...overrides,
    };
  }

  beforeAll(async () => {
    database = new Database();

    const check = await database.query<{
      db: string;
      products: string | null;
      idempotency: string | null;
    }>(
      `SELECT
         current_database() AS db,
         to_regclass('public.products')::text AS products,
         to_regclass('public.product_idempotency')::text
           AS idempotency`,
    );

    const row = check.rows[0];

    if (
      row?.db !== 'taxbook_sales_test' ||
      !row.products ||
      !row.idempotency
    ) {
      throw new Error(
        'Sai sandbox hoặc thiếu migration Catalog',
      );
    }

    sandboxVerified = true;

    repository = new ProductRepository(database);
  });

  it('preserves immutable sector revisions across create retries and concurrent updates', async () => {
    const dto = makeProduct({ id: randomUUID() });
    const key = randomUUID();
    const [created, replay] = await Promise.all([
      repository.create(householdA, dto, key),
      repository.create(householdA, dto, key),
    ]);
    expect(replay).toEqual(created);
    expect(created.id).toBe(dto.id);
    expect(await repository.findRevision(householdA, created.id, 1)).toEqual({
      version: 1,
      sector_code: dto.sector_code,
    });
    expect(await repository.findRevision(householdB, created.id, 1)).toBeNull();
    const update = { ...dto, version: 1, sector_code: ProductSectorCode.SERVICE };
    const results = await Promise.allSettled([
      repository.update(householdA, created.id, update),
      repository.update(householdA, created.id, update),
    ]);
    const successes = results.filter((result) => result.status === 'fulfilled');
    const failures = results.filter((result) => result.status === 'rejected');
    expect(successes).toHaveLength(1);
    expect(failures).toHaveLength(1);
    expect(failures[0].reason).toBeInstanceOf(ConflictException);
    expect(await repository.findRevision(householdA, created.id, 2)).toEqual({
      version: 2,
      sector_code: ProductSectorCode.SERVICE,
    });
    expect(await repository.findRevision(householdA, created.id, 3)).toBeNull();

    for (const statement of [
      "UPDATE public.product_revisions SET sector_code = 'OTHER'",
      'DELETE FROM public.product_revisions',
    ]) {
      await expect(database.query(
        `${statement} WHERE household_id = $1 AND product_id = $2 AND version = 1`,
        [householdA, created.id],
      )).rejects.toThrow('Product revisions are immutable');
    }
    await expect(database.query(
      "UPDATE public.products SET sector_code = 'OTHER' WHERE household_id = $1 AND id = $2",
      [householdA, created.id],
    )).rejects.toThrow('require the next product version');
    expect(await repository.findRevision(householdA, created.id, 1)).toEqual({
      version: 1,
      sector_code: dto.sector_code,
    });
    expect(await repository.create(householdA, dto, key)).toEqual(created);
  });

  it('reapplies the revision migration without duplicating or overwriting revisions', async () => {
    const dto = makeProduct();
    const product = await repository.create(householdA, dto);
    await repository.update(householdA, product.id, {
      ...dto, version: 1, sector_code: ProductSectorCode.SERVICE,
    });
    const migration = await readFile('migrations/016_catalog_product_revisions.sql', 'utf8');
    await database.query(migration);
    expect(await repository.findRevision(householdA, product.id, 1)).toEqual({
      version: 1, sector_code: dto.sector_code,
    });
    expect(await repository.findRevision(householdA, product.id, 2)).toEqual({
      version: 2, sector_code: ProductSectorCode.SERVICE,
    });
    expect(await repository.findRevision(householdA, product.id, 3)).toBeNull();
  });

  // TEST 1: Tạo sản phẩm.
  it('Tạo sản phẩm hợp lệ', async () => {
    const dto = makeProduct();

    const product = await repository.create(
      householdA,
      dto,
    );

    expect(product.id).toBeTruthy();

    expect(product).toMatchObject({
      name: dto.name,
      barcode: dto.barcode,
      price_vnd: 45000,
      version: 1,
      is_active: true,
    });
  });

  it('Giữ nguyên UUID v7 do client cung cấp', async () => {
    const id = '019ab000-0000-7000-8000-000000000001';
    const product = await repository.create(
      householdA,
      makeProduct({ id }),
      randomUUID(),
    );
    expect(product.id).toBe(id);
  });

  it('Không ghi đè product khi client gửi lại ID đã tồn tại', async () => {
    const id = randomUUID();
    await repository.create(householdA, makeProduct({ id }));
    await expect(
      repository.create(householdA, makeProduct({ id }), randomUUID()),
    ).rejects.toThrow(ConflictException);
  });

  // TEST 2: Gửi lại request.
  it('Gửi lại Idempotency-Key trả kết quả cũ', async () => {
    const dto = makeProduct();
    const key = randomUUID();

    const first = await repository.create(
      householdA,
      dto,
      key,
    );

    const second = await repository.create(
      householdA,
      dto,
      key,
    );

    expect(second).toEqual(first);

    const count = await database.query(
      `SELECT COUNT(*)::int AS total
       FROM public.products
       WHERE household_id = $1
         AND barcode = $2`,
      [householdA, dto.barcode],
    );

    expect(count.rows[0].total).toBe(1);
  });

  // TEST 3: Cùng key nhưng dữ liệu khác.
  it('Từ chối dùng lại key với dữ liệu khác', async () => {
    const dto = makeProduct();
    const key = randomUUID();

    await repository.create(
      householdA,
      dto,
      key,
    );

    await expect(
      repository.create(
        householdA,
        {
          ...dto,
          price_vnd: 55000,
        },
        key,
      ),
    ).rejects.toThrow(ConflictException);
  });

  // TEST 4: Hai request tạo đồng thời.
  it('Hai request đồng thời không tạo trùng sản phẩm', async () => {
    const dto = makeProduct();
    const key = randomUUID();

    const [first, second] = await Promise.all([
      repository.create(householdA, dto, key),
      repository.create(householdA, dto, key),
    ]);

    expect(first).toEqual(second);

    const count = await database.query(
      `SELECT COUNT(*)::int AS total
       FROM public.products
       WHERE household_id = $1
         AND barcode = $2`,
      [householdA, dto.barcode],
    );

    expect(count.rows[0].total).toBe(1);
  });

  // TEST 5: Trùng barcode.
  it('Từ chối barcode trùng trong cùng household', async () => {
    const dto = makeProduct();

    await repository.create(
      householdA,
      dto,
    );

    await expect(
      repository.create(
        householdA,
        {
          ...dto,
          name: 'Duplicate Product',
        },
      ),
    ).rejects.toThrow(ConflictException);
  });

  // TEST 6: Phân tách hộ kinh doanh.
  it('Hai household sử dụng cùng barcode độc lập', async () => {
    const dto = makeProduct({
      barcode: '000123456789',
    });

    const first = await repository.create(
      householdA,
      dto,
    );

    const second = await repository.create(
      householdB,
      dto,
    );

    expect(first.id).not.toBe(second.id);

    const foundA = await repository.findByBarcode(
      householdA,
      dto.barcode!,
    );

    const foundB = await repository.findByBarcode(
      householdB,
      dto.barcode!,
    );

    expect(foundA.id).toBe(first.id);
    expect(foundB.id).toBe(second.id);

    expect(foundA.barcode).toBe('000123456789');
  });

  // TEST 7: Cập nhật và kiểm tra version.
  it('Cập nhật sản phẩm và tăng version', async () => {
    const dto = makeProduct();

    const product = await repository.create(
      householdA,
      dto,
    );

    const updated = await repository.update(
      householdA,
      product.id,
      {
        ...dto,
        price_vnd: 50000,
        version: 1,
      },
    );

    expect(updated.price_vnd).toBe(50000);
    expect(updated.version).toBe(2);

    await expect(
      repository.update(
        householdA,
        product.id,
        {
          ...dto,
          price_vnd: 60000,
          version: 1,
        },
      ),
    ).rejects.toThrow(ConflictException);
  });

  // TEST 8: Hai thiết bị cập nhật đồng thời.
  it('Chỉ một request cập nhật cùng version thành công', async () => {
    const dto = makeProduct();

    const product = await repository.create(
      householdA,
      dto,
    );

    const results = await Promise.allSettled([
      repository.update(
        householdA,
        product.id,
        {
          ...dto,
          price_vnd: 50000,
          version: 1,
        },
      ),
      repository.update(
        householdA,
        product.id,
        {
          ...dto,
          price_vnd: 55000,
          version: 1,
        },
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

    const saved = await repository.findByBarcode(
      householdA,
      dto.barcode!,
    );

    expect(saved.version).toBe(2);
    expect([50000, 55000]).toContain(saved.price_vnd);
  });

  // TEST 9: Bảo mật dữ liệu.
  it('Không được truy cập sản phẩm của household khác', async () => {
    const dto = makeProduct();

    const product = await repository.create(
      householdA,
      dto,
    );

    await expect(
      repository.findByBarcode(
        householdB,
        dto.barcode!,
      ),
    ).rejects.toThrow(NotFoundException);

    await expect(
      repository.update(
        householdB,
        product.id,
        {
          ...dto,
          version: 1,
        },
      ),
    ).rejects.toThrow(NotFoundException);
  });

  // TEST 10: Key không hợp lệ.
  it('Từ chối Idempotency-Key không đúng định dạng', async () => {
    await expect(
      repository.create(
        householdA,
        makeProduct(),
        'invalid-key',
      ),
    ).rejects.toThrow(BadRequestException);
  });

  // TEST 11: Rollback cập nhật barcode trùng.
  it('Rollback khi cập nhật barcode bị trùng', async () => {
    const dtoA = makeProduct();
    const dtoB = makeProduct();

    await repository.create(
      householdA,
      dtoA,
    );

    const productB = await repository.create(
      householdA,
      dtoB,
    );

    await expect(
      repository.update(
        householdA,
        productB.id,
        {
          ...dtoB,
          barcode: dtoA.barcode,
          price_vnd: 99000,
          version: 1,
        },
      ),
    ).rejects.toThrow(ConflictException);

    const saved = await repository.findByBarcode(
      householdA,
      dtoB.barcode!,
    );

    expect(saved).toMatchObject({
      id: productB.id,
      price_vnd: 45000,
      version: 1,
    });
  });

  // Chỉ dọn dữ liệu của hai household kiểm thử.
  afterAll(async () => {
    if (!database) return;

    try {
      if (sandboxVerified) {
        await database.transaction(async (client) => {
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
