import 'reflect-metadata';

import {
  afterAll,
  beforeAll,
  describe,
  expect,
  it,
} from '@jest/globals';

import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { randomUUID } from 'node:crypto';
import { sign } from 'jsonwebtoken';

import {
  Database,
  DatabaseModule,
} from '../../common/database';

import { ApiErrorFilter } from '../../common/http';
import { CatalogModule } from './catalog.module';

const describeWithDatabase = process.env.DATABASE_URL
  ? describe
  : describe.skip;

describeWithDatabase('Product API - PostgreSQL', () => {
  let app: INestApplication;
  let database: Database;
  let baseUrl: string;
  let sandboxVerified = false;

  const householdA = randomUUID();
  const householdB = randomUUID();
  const householdC = randomUUID();

  const previousSecret = process.env.JWT_SECRET;

  const secret =
    'catalog-integration-test-' + randomUUID();

  function token(
    householdId = householdA,
    role = 'OWNER',
  ) {
    return sign(
      {
        household_id: householdId,
        role,
      },
      secret,
      {
        algorithm: 'HS256',
        issuer:
          process.env.JWT_ISSUER ?? 'taxbook-pos',
        audience:
          process.env.JWT_AUDIENCE ?? 'taxbook-pos-api',
        expiresIn: '5m',
      },
    );
  }

  function makeProduct() {
    return {
      sku: randomUUID(),
      barcode: '000' + randomUUID(),
      name: 'Test Product',
      unit: 'Cai',
      price_vnd: 45000,
      sector_code: 'GOODS_DISTRIBUTION',
    };
  }

  async function request(
    method: string,
    path: string,
    jwt?: string,
    body?: unknown,
    key?: string,
  ) {
    return fetch(
      `${baseUrl}/api/v1/products${path}`,
      {
        method,
        headers: {
          'Content-Type': 'application/json',

          ...(jwt
            ? { Authorization: `Bearer ${jwt}` }
            : {}),

          ...(key
            ? { 'Idempotency-Key': key }
            : {}),
        },

        ...(body !== undefined
          ? { body: JSON.stringify(body) }
          : {}),
      },
    );
  }

  beforeAll(async () => {
    database = new Database();

    const check = await database.query(
      `SELECT
         current_database() AS db,
         to_regclass('public.products') AS products,
         to_regclass('public.product_idempotency')
           AS idempotency`,
    );

    if (
      check.rows[0]?.db !== 'taxbook_sales_test' ||
      !check.rows[0]?.products ||
      !check.rows[0]?.idempotency
    ) {
      throw new Error('Sai sandbox hoặc thiếu migration');
    }

    sandboxVerified = true;

    process.env.JWT_SECRET = secret;

    const moduleRef = await Test.createTestingModule({
      imports: [
        DatabaseModule.register(database),
        CatalogModule,
      ],
    }).compile();

    app = moduleRef.createNestApplication();

    app.setGlobalPrefix('api/v1');
    app.useGlobalFilters(new ApiErrorFilter());

    await app.listen(0, '127.0.0.1');

    baseUrl = await app.getUrl();
  });

  // TEST 1
  it('Từ chối request không có JWT', async () => {
    const response = await request(
      'GET',
      '/by-barcode/000123',
    );

    expect(response.status).toBe(401);
  });

  // TEST 2
  it('Từ chối JWT không hợp lệ', async () => {
    const response = await request(
      'GET',
      '/by-barcode/000123',
      'invalid-token',
    );

    expect(response.status).toBe(401);
  });

  // TEST 3
  it('ACCOUNTANT không được tạo sản phẩm', async () => {
    const response = await request(
      'POST',
      '',
      token(householdA, 'ACCOUNTANT'),
      makeProduct(),
    );

    expect(response.status).toBe(403);
  });

  // TEST 4
  it('OWNER tạo sản phẩm thành công', async () => {
    const dto = makeProduct();

    const response = await request(
      'POST',
      '',
      token(),
      dto,
    );

    expect(response.status).toBe(201);

    const body = await response.json();

    expect(body).toMatchObject({
      name: dto.name,
      barcode: dto.barcode,
      price_vnd: 45000,
      version: 1,
      is_active: true,
    });

    expect(body.id).toBeTruthy();
  });

  // TEST 5
  it('Từ chối giá sản phẩm âm', async () => {
    const response = await request(
      'POST',
      '',
      token(),
      {
        ...makeProduct(),
        price_vnd: -1000,
      },
    );

    expect(response.status).toBe(422);
  });

  // TEST 6
  it('Không cho client tự truyền household_id', async () => {
    const response = await request(
      'POST',
      '',
      token(),
      {
        ...makeProduct(),
        household_id: householdB,
      },
    );

    expect(response.status).toBe(422);
  });

  // TEST 7
  it('Gửi lại request không tạo trùng sản phẩm', async () => {
    const dto = makeProduct();
    const key = randomUUID();

    const first = await request(
      'POST', '', token(), dto, key,
    );

    const second = await request(
      'POST', '', token(), dto, key,
    );

    expect(first.status).toBe(201);
    expect(second.status).toBe(201);

    expect(await second.json()).toEqual(
      await first.json(),
    );
  });

  // TEST 8
  it('Tra cứu barcode và phân tách household', async () => {
    const dto = makeProduct();

    const created = await request(
      'POST', '', token(), dto,
    );

    expect(created.status).toBe(201);

    const product = await created.json();

    const found = await request(
      'GET',
      `/by-barcode/${dto.barcode}`,
      token(),
    );

    expect(found.status).toBe(200);

    expect(await found.json()).toMatchObject({
      id: product.id,
      barcode: dto.barcode,
    });

    const forbidden = await request(
      'GET',
      `/by-barcode/${dto.barcode}`,
      token(householdB),
    );

    expect(forbidden.status).toBe(404);
  });

  // TEST 9
  it('Cập nhật sản phẩm và kiểm soát version', async () => {
    const dto = makeProduct();

    const created = await request(
      'POST', '', token(), dto,
    );

    expect(created.status).toBe(201);

    const product = await created.json();

    const updateBody = {
      ...dto,
      price_vnd: 55000,
      version: 1,
    };

    const updated = await request(
      'PUT',
      `/${product.id}`,
      token(),
      updateBody,
    );

    expect(updated.status).toBe(200);

    expect(await updated.json()).toMatchObject({
      price_vnd: 55000,
      version: 2,
    });

    const stale = await request(
      'PUT',
      `/${product.id}`,
      token(),
      updateBody,
    );

    expect(stale.status).toBe(409);
  });

  // TEST 10
  it('Không được sửa sản phẩm của household khác', async () => {
    const dto = makeProduct();

    const created = await request(
      'POST', '', token(), dto,
    );

    expect(created.status).toBe(201);

    const product = await created.json();

    const response = await request(
      'PUT',
      `/${product.id}`,
      token(householdB),
      {
        ...dto,
        price_vnd: 99000,
        version: 1,
      },
    );

    expect(response.status).toBe(404);
  });

  // TEST 11
  it('ACCOUNTANT được phép tra cứu barcode', async () => {
    const dto = makeProduct();

    const created = await request(
      'POST', '', token(), dto,
    );

    expect(created.status).toBe(201);

    const response = await request(
      'GET',
      `/by-barcode/${dto.barcode}`,
      token(householdA, 'ACCOUNTANT'),
    );

    expect(response.status).toBe(200);
  });

  // Dọn dữ liệu riêng của hai household kiểm thử.
  // TEST 12: Phân trang sản phẩm.
it('Phân trang không bỏ sót hoặc trùng sản phẩm', async () => {
  const ids: string[] = [];

  for (let i = 0; i < 3; i++) {
    const response = await request(
      'POST',
      '',
      token(householdB),
      makeProduct(),
    );

    expect(response.status).toBe(201);

    const product = await response.json();
    ids.push(product.id);
  }

  // Giả lập các sản phẩm có cùng thời điểm cập nhật.
  await database.query(
    `UPDATE public.products
     SET updated_at = '2026-01-01T00:00:00.123456Z'
     WHERE household_id = $1`,
    [householdB],
  );

  const collectedIds: string[] = [];
  let cursor: string | null = null;

  for (let i = 0; i < 3; i++) {
    const path = cursor
      ? `?limit=1&cursor=${encodeURIComponent(cursor)}`
      : '?limit=1';

    const response = await request(
      'GET',
      path,
      token(householdB),
    );

    expect(response.status).toBe(200);

    const page = await response.json();

    expect(page.items).toHaveLength(1);

    collectedIds.push(page.items[0].id);

    cursor = page.next_cursor;

    if (i < 2) {
      expect(typeof cursor).toBe('string');
    }
  }

  expect(cursor).toBeNull();

  expect(new Set(collectedIds).size).toBe(3);

  expect([...collectedIds].sort()).toEqual(
    [...ids].sort(),
  );
});

// TEST 13: Đồng bộ sản phẩm theo thời gian.
it('updated_since chỉ trả sản phẩm đã thay đổi', async () => {
  const jwt = token(householdC);

  const first = await request(
    'POST', '', jwt, makeProduct(),
  );

  const second = await request(
    'POST', '', jwt, makeProduct(),
  );

  expect(first.status).toBe(201);
  expect(second.status).toBe(201);

  const oldProduct = await first.json();
  const newProduct = await second.json();

  await database.query(
    `UPDATE public.products
     SET updated_at = '2026-01-01T00:00:00.123456Z'
     WHERE id = $1 AND household_id = $2`,
    [oldProduct.id, householdC],
  );

  await database.query(
    `UPDATE public.products
     SET updated_at = '2026-01-01T00:00:00.123457Z',
         is_active = false
     WHERE id = $1 AND household_id = $2`,
    [newProduct.id, householdC],
  );

  const since = encodeURIComponent(
    '2026-01-01T00:00:00.123456Z',
  );

  const response = await request(
    'GET',
    `?updated_since=${since}`,
    jwt,
  );

  expect(response.status).toBe(200);

  const page = await response.json();

  expect(page.items).toHaveLength(1);

  expect(page.items[0]).toMatchObject({
    id: newProduct.id,
    is_active: false,
    updated_at: '2026-01-01T00:00:00.123457Z',
  });

  expect(page.next_cursor).toBeNull();
});

// TEST 14: Bảo mật danh sách sản phẩm.
it('Từ chối lấy danh sách khi thiếu JWT', async () => {
  const response = await request(
    'GET',
    '?limit=10',
  );

  expect(response.status).toBe(401);
});

// TEST 15 - 21: Kiểm tra tham số không hợp lệ.
it.each([
  '?limit=0',
  '?limit=201',
  '?limit=1.5',
  '?limit=abc',
  '?cursor=invalid',
  '?updated_since=invalid',
  '?updated_since=2026-02-30T00:00:00Z',
])(
  'Từ chối tham số phân trang không hợp lệ: %s',
  async (path) => {
    const response = await request(
      'GET',
      path,
      token(),
    );

    expect(response.status).toBe(422);
  },
);
// Tao san pham rieng de kiem thu Inventory API.
async function createInventoryProduct() {
  const dto = makeProduct();

  const response = await request(
    'POST',
    '',
    token(householdA),
    dto,
  );

  expect(response.status).toBe(201);

  const product = await response.json();

  return {
    dto,
    product,
    stockPath: `/${product.id}/stock`,
    stockInPath: `/${product.id}/stock-in`,
  };
}

// TEST 22: San pham chua theo doi ton kho.
it('Sản phẩm chưa nhập kho trả quantity null', async () => {
  const { product, stockPath } =
    await createInventoryProduct();

  const response = await request(
    'GET',
    stockPath,
    token(),
  );

  expect(response.status).toBe(200);

  expect(await response.json()).toEqual({
    product_id: product.id,
    tracked: false,
    quantity: null,
  });
});

// TEST 23: Nhap kho va tra cuu ton kho.
it('OWNER nhập kho và tra cứu tồn kho thành công', async () => {
  const { stockPath, stockInPath } =
    await createInventoryProduct();

  const response = await request(
    'POST',
    stockInPath,
    token(),
    {
      quantity: 100,
      reference_id: randomUUID(),
    },
  );

  expect(response.status).toBe(201);

  expect(await response.json()).toMatchObject({
    movement_type: 'STOCK_IN',
    quantity_delta: 100,
    balance_after: 100,
    duplicate: false,
  });

  const balance = await request(
    'GET',
    stockPath,
    token(),
  );

  expect(balance.status).toBe(200);

  expect(await balance.json()).toMatchObject({
    tracked: true,
    quantity: 100,
  });
});

// TEST 24: Chong nhap kho trung.
it('Gửi lại yêu cầu nhập kho không cộng trùng', async () => {
  const { stockPath, stockInPath } =
    await createInventoryProduct();

  const input = {
    quantity: 100,
    reference_id: randomUUID(),
  };

  const first = await request(
    'POST',
    stockInPath,
    token(),
    input,
  );

  const second = await request(
    'POST',
    stockInPath,
    token(),
    input,
  );

  expect(first.status).toBe(201);
  expect(second.status).toBe(201);

  const firstBody = await first.json();
  const secondBody = await second.json();

  expect(secondBody.id).toBe(firstBody.id);
  expect(secondBody.duplicate).toBe(true);

  // Cung reference nhung thay doi so luong.
  const conflict = await request(
    'POST',
    stockInPath,
    token(),
    {
      ...input,
      quantity: 200,
    },
  );

  expect(conflict.status).toBe(409);

  const balance = await request(
    'GET',
    stockPath,
    token(),
  );

  expect(await balance.json()).toMatchObject({
    quantity: 100,
  });
});

// TEST 25: Bao mat JWT.
it('Từ chối API tồn kho khi không có JWT', async () => {
  const { stockPath, stockInPath } =
    await createInventoryProduct();

  const read = await request(
    'GET',
    stockPath,
  );

  expect(read.status).toBe(401);

  const write = await request(
    'POST',
    stockInPath,
    undefined,
    {
      quantity: 10,
      reference_id: randomUUID(),
    },
  );

  expect(write.status).toBe(401);
});

// TEST 26: Phan quyen ACCOUNTANT.
it('ACCOUNTANT được xem nhưng không được nhập kho', async () => {
  const { stockPath, stockInPath } =
    await createInventoryProduct();

  const jwt = token(
    householdA,
    'ACCOUNTANT',
  );

  const read = await request(
    'GET',
    stockPath,
    jwt,
  );

  expect(read.status).toBe(200);

  const write = await request(
    'POST',
    stockInPath,
    jwt,
    {
      quantity: 100,
      reference_id: randomUUID(),
    },
  );

  expect(write.status).toBe(403);

  const balance = await request(
    'GET',
    stockPath,
    token(),
  );

  expect(await balance.json()).toMatchObject({
    tracked: false,
    quantity: null,
  });
});

// TEST 27: Bao ve du lieu giua cac household.
it('Không được xem hoặc nhập kho cho household khác', async () => {
  const { stockPath, stockInPath } =
    await createInventoryProduct();

  const jwt = token(householdB);

  const read = await request(
    'GET',
    stockPath,
    jwt,
  );

  expect(read.status).toBe(404);

  const write = await request(
    'POST',
    stockInPath,
    jwt,
    {
      quantity: 100,
      reference_id: randomUUID(),
    },
  );

  expect(write.status).toBe(404);

  const balance = await request(
    'GET',
    stockPath,
    token(),
  );

  expect(await balance.json()).toMatchObject({
    tracked: false,
    quantity: null,
  });
});

// TEST 28: San pham ngung kinh doanh.
it('Không nhập kho cho sản phẩm đã ngừng kinh doanh', async () => {
  const {
    dto,
    product,
    stockInPath,
  } = await createInventoryProduct();

  const updated = await request(
    'PUT',
    `/${product.id}`,
    token(),
    {
      ...dto,
      version: 1,
      is_active: false,
    },
  );

  expect(updated.status).toBe(200);

  const response = await request(
    'POST',
    stockInPath,
    token(),
    {
      quantity: 100,
      reference_id: randomUUID(),
    },
  );

  expect(response.status).toBe(409);
});

// TEST 29 - 34: Validation du lieu nhap kho.
it.each([
  { quantity: 0 },
  { quantity: -1 },
  { quantity: 1.5 },
  { quantity: '100' },
  { reference_id: 'invalid-reference' },
  { household_id: 'another-household' },
])(
  'Từ chối dữ liệu nhập kho không hợp lệ: %j',
  async (invalidInput) => {
    const { stockPath, stockInPath } =
      await createInventoryProduct();

    const response = await request(
      'POST',
      stockInPath,
      token(),
      {
        quantity: 100,
        reference_id: randomUUID(),
        ...invalidInput,
      },
    );

    expect(response.status).toBe(422);

    const balance = await request(
      'GET',
      stockPath,
      token(),
    );

    expect(await balance.json()).toMatchObject({
      tracked: false,
      quantity: null,
    });
  },
);
  afterAll(async () => {
    try {
      if (database && sandboxVerified) {
        await database.transaction(async (client) => {
          // Xoa lich su ton kho truoc.
await client.query(
  `DELETE FROM public.inventory_movements
   WHERE household_id IN ($1, $2, $3)`,
  [householdA, householdB, householdC],
);

// Xoa so luong ton kho.
await client.query(
  `DELETE FROM public.inventory_balances
   WHERE household_id IN ($1, $2, $3)`,
  [householdA, householdB, householdC],
);
          await client.query(
            `DELETE FROM public.product_idempotency
            WHERE household_id IN ($1, $2, $3)`,
[householdA, householdB, householdC],
          );

          await client.query(
            `DELETE FROM public.products
             WHERE household_id IN ($1, $2, $3)`,
[householdA, householdB, householdC],
          );
        });
      }
    } finally {
      try {
        if (app) {
          await app.close();
        } else if (database) {
          await database.onModuleDestroy();
        }
      } finally {
        if (previousSecret === undefined) {
          delete process.env.JWT_SECRET;
        } else {
          process.env.JWT_SECRET = previousSecret;
        }
      }
    }
  });
});