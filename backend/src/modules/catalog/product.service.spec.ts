import 'reflect-metadata';

import {
  describe,
  expect,
  it,
  jest,
} from '@jest/globals';

import {
  BadRequestException,
  UnprocessableEntityException,
} from '@nestjs/common';

import { ProductService } from './product.service';
import { ProductRepository } from './product.repository';
import { ProductSectorCode } from './dto/product.dto';

describe('Product Service', () => {
  const householdId = 'household-001';

  const validProduct = {
    sku: 'SP001',
    barcode: '000123456',
    name: 'Test Product',
    unit: 'Cai',
    price_vnd: 45000,
    sector_code:
      ProductSectorCode.GOODS_DISTRIBUTION,
  };

  function setup() {
    const create = jest.fn<
      ProductRepository['create']
    >();

    const update = jest.fn<
      ProductRepository['update']
    >();

    const findByBarcode = jest.fn<
      ProductRepository['findByBarcode']
    >();

    const repository = {
      create,
      update,
      findByBarcode,
    } as unknown as ProductRepository;

    const service = new ProductService(repository);

    return {
      service,
      create,
      update,
      findByBarcode,
    };
  }

  it('Chuyển dữ liệu hợp lệ xuống Repository', async () => {
    const { service, create } = setup();

    const key =
      'b3c1d2e4-5f60-4a7b-9c8d-0e1f2a3b4c5d';

    await service.create(
      householdId,
      validProduct,
      key,
    );

    expect(create).toHaveBeenCalledWith(
      householdId,
      expect.objectContaining(validProduct),
      key,
    );
  });

  it('Cho phép UUID v7 ổn định do client cung cấp', async () => {
    const { service, create } = setup();
    const id = '019ab000-0000-7000-8000-000000000001';
    await service.create(householdId, { ...validProduct, id });
    expect(create).toHaveBeenCalledWith(
      householdId,
      expect.objectContaining({ id }),
      undefined,
    );
  });

  it('Từ chối ID không phải UUID', async () => {
    const { service, create } = setup();
    await expect(service.create(householdId, { ...validProduct, id: 'local-1' }))
      .rejects.toThrow(UnprocessableEntityException);
    expect(create).not.toHaveBeenCalled();
  });

  it('Từ chối giá âm trước khi gọi Repository', async () => {
    const { service, create } = setup();

    await expect(
      service.create(householdId, {
        ...validProduct,
        price_vnd: -1000,
      }),
    ).rejects.toThrow(
      UnprocessableEntityException,
    );

    expect(create).not.toHaveBeenCalled();
  });

  it('Từ chối household_id do client tự truyền', async () => {
    const { service, create } = setup();

    await expect(
      service.create(householdId, {
        ...validProduct,
        household_id: 'another-household',
      }),
    ).rejects.toThrow(
      UnprocessableEntityException,
    );

    expect(create).not.toHaveBeenCalled();
  });

  it('Cập nhật sản phẩm có version hợp lệ', async () => {
    const { service, update } = setup();

    await service.update(
      householdId,
      'product-001',
      {
        ...validProduct,
        version: 1,
      },
    );

    expect(update).toHaveBeenCalledWith(
      householdId,
      'product-001',
      expect.objectContaining({
        ...validProduct,
        version: 1,
      }),
    );
  });

  it('Từ chối cập nhật thiếu version', async () => {
    const { service, update } = setup();

    await expect(
      service.update(
        householdId,
        'product-001',
        validProduct,
      ),
    ).rejects.toThrow(
      UnprocessableEntityException,
    );

    expect(update).not.toHaveBeenCalled();
  });

  it('Tra cứu barcode và giữ số 0 đầu', async () => {
    const { service, findByBarcode } = setup();

    await service.findByBarcode(
      householdId,
      ' 000123456 ',
    );

    expect(findByBarcode).toHaveBeenCalledWith(
      householdId,
      '000123456',
    );
  });

  it('Từ chối barcode rỗng', async () => {
    const { service, findByBarcode } = setup();

    await expect(
      service.findByBarcode(householdId, '   '),
    ).rejects.toThrow(BadRequestException);

    expect(findByBarcode).not.toHaveBeenCalled();
  });

  it('Từ chối request body không hợp lệ', async () => {
    const { service, create } = setup();

    await expect(
      service.create(householdId, null),
    ).rejects.toThrow(
      UnprocessableEntityException,
    );

    expect(create).not.toHaveBeenCalled();
  });
});
