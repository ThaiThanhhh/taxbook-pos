import 'reflect-metadata';

import {
  describe,
  expect,
  it,
} from '@jest/globals';

import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';

import {
  CreateProductDto,
  UpdateProductDto,
  ProductSectorCode,
} from './product.dto';

describe('Product DTO', () => {
  const validProduct = {
    sku: 'SP001',
    barcode: '000123456',
    name: 'Test Product',
    unit: 'Cai',
    price_vnd: 45000,
    sector_code:
      ProductSectorCode.GOODS_DISTRIBUTION,
  };

  it('Chấp nhận sản phẩm hợp lệ', async () => {
    const dto = plainToInstance(
      CreateProductDto,
      validProduct,
    );

    expect(await validate(dto)).toHaveLength(0);
  });

  it.each(Object.values(ProductSectorCode))(
    'chấp nhận mã ngành Catalog đã hỗ trợ %s',
    async (sector_code) => {
      const dto = plainToInstance(CreateProductDto, { ...validProduct, sector_code });
      expect(await validate(dto)).toHaveLength(0);
    },
  );

  it('Giữ nguyên số 0 đầu mã vạch', async () => {
    const dto = plainToInstance(
      CreateProductDto,
      validProduct,
    );

    expect(await validate(dto)).toHaveLength(0);
    expect(dto.barcode).toBe('000123456');
  });

  it('Loại bỏ khoảng trắng thừa', async () => {
    const dto = plainToInstance(
      CreateProductDto,
      {
        ...validProduct,
        name: '  Test Product  ',
      },
    );

    expect(await validate(dto)).toHaveLength(0);
    expect(dto.name).toBe('Test Product');
  });

  it.each([
    ['name', '   '],
    ['unit', ''],
    ['price_vnd', -1000],
    ['price_vnd', 12.5],
    ['price_vnd', '45000'],
    ['sector_code', 'INVALID'],
    ['barcode', 123456],
    ['barcode', null],
  ])(
    'Từ chối dữ liệu không hợp lệ: %s = %s',
    async (field, value) => {
      const dto = plainToInstance(
        CreateProductDto,
        {
          ...validProduct,
          [field]: value,
        },
      );

      const errors = await validate(dto);

      expect(
        errors.some(
          (error) => error.property === field,
        ),
      ).toBe(true);
    },
  );

  it('Chấp nhận cập nhật sản phẩm hợp lệ', async () => {
    const dto = plainToInstance(
      UpdateProductDto,
      {
        ...validProduct,
        version: 1,
        is_active: true,
      },
    );

    expect(await validate(dto)).toHaveLength(0);
  });

  it('Từ chối cập nhật thiếu version', async () => {
    const dto = plainToInstance(
      UpdateProductDto,
      validProduct,
    );

    const errors = await validate(dto);

    expect(
      errors.some(
        (error) => error.property === 'version',
      ),
    ).toBe(true);
  });

  it('Từ chối version bằng 0', async () => {
    const dto = plainToInstance(
      UpdateProductDto,
      {
        ...validProduct,
        version: 0,
      },
    );

    expect(
      (await validate(dto)).some(
        (error) => error.property === 'version',
      ),
    ).toBe(true);
  });
});
