import {
  Injectable,
  UnprocessableEntityException,
} from '@nestjs/common';

import { InventoryRepository } from './inventory.repository';

@Injectable()
export class InventoryService {
  constructor(
    private readonly repository: InventoryRepository,
  ) {}

  // 1. Tra cuu ton kho.
  async getBalance(
    householdId: string,
    productId: string,
  ) {
    const quantity = await this.repository.getBalance(
      householdId,
      productId,
    );

    return {
      product_id: productId,
      tracked: quantity !== null,
      quantity,
    };
  }

  // 2. Nhap them hang.
  async stockIn(
    householdId: string,
    productId: string,
    input: unknown,
  ) {
    if (
      !input ||
      typeof input !== 'object' ||
      Array.isArray(input)
    ) {
      throw new UnprocessableEntityException(
        'Dữ liệu nhập kho không hợp lệ',
      );
    }

    const body = input as Record<string, unknown>;

    const allowedFields = [
      'quantity',
      'reference_id',
    ];

    if (
      Object.keys(body).some(
        (key) => !allowedFields.includes(key),
      )
    ) {
      throw new UnprocessableEntityException(
        'Dữ liệu nhập kho chứa trường không hợp lệ',
      );
    }

    const quantity = body.quantity;
    const referenceId = body.reference_id;

    if (
      typeof quantity !== 'number' ||
      !Number.isSafeInteger(quantity) ||
      quantity <= 0
    ) {
      throw new UnprocessableEntityException(
        'Số lượng nhập kho phải là số nguyên dương',
      );
    }

    if (
      typeof referenceId !== 'string' ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
        referenceId,
      )
    ) {
      throw new UnprocessableEntityException(
        'reference_id phải có định dạng UUID',
      );
    }

    return this.repository.stockIn(
      householdId,
      productId,
      quantity,
      referenceId.toLowerCase(),
    );
  }
}