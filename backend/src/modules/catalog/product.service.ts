import {
  Injectable,
  BadRequestException,
  UnprocessableEntityException,
} from '@nestjs/common';

import {
  plainToInstance,
  type ClassConstructor,
} from 'class-transformer';

import {
  validate,
  isISO8601,
} from 'class-validator';

import type {
  ProductListOptions,
} from './product.repository';

import {
  CreateProductDto,
  UpdateProductDto,
} from './dto/product.dto';

import { ProductRepository } from './product.repository';

@Injectable()
export class ProductService {
  constructor(
    private readonly repository: ProductRepository,
  ) {}

  private async validateInput<T extends object>(
    type: ClassConstructor<T>,
    input: unknown,
  ): Promise<T> {
    if (
      !input ||
      typeof input !== 'object' ||
      Array.isArray(input)
    ) {
      throw new UnprocessableEntityException(
        'Dữ liệu sản phẩm không hợp lệ',
      );
    }

    const dto = plainToInstance(type, input);

    const errors = await validate(dto, {
      whitelist: true,
      forbidNonWhitelisted: true,
      forbidUnknownValues: true,
    });

    if (errors.length > 0) {
      throw new UnprocessableEntityException({
        message: 'Dữ liệu sản phẩm không hợp lệ',
        details: errors.map((error) => ({
          field: error.property,
          messages: Object.values(
            error.constraints ?? {},
          ),
        })),
      });
    }

    return dto;
  }

  // 1. Tạo sản phẩm.
  async create(
    householdId: string,
    input: unknown,
    idempotencyKey?: string,
  ) {
    const dto = await this.validateInput(
      CreateProductDto,
      input,
    );

    return this.repository.create(
      householdId,
      dto,
      idempotencyKey,
    );
  }

  // 2. Cập nhật sản phẩm.
  async update(
    householdId: string,
    productId: string,
    input: unknown,
  ) {
    if (!productId?.trim()) {
      throw new BadRequestException(
        'Thiếu mã sản phẩm',
      );
    }

    const dto = await this.validateInput(
      UpdateProductDto,
      input,
    );

    return this.repository.update(
      householdId,
      productId.trim(),
      dto,
    );
  }
private isValidTimestamp(
  value: unknown,
): value is string {
  return (
    typeof value === 'string' &&
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})$/.test(value) &&
    isISO8601(value, {
      strict: true,
      strictSeparator: true,
    }) &&
    Number.isFinite(Date.parse(value))
  );
}

async list(
  householdId: string,
  limitInput?: unknown,
  cursorInput?: unknown,
  updatedSinceInput?: unknown,
) {
  let limit = 50;

  if (limitInput !== undefined) {
    if (
      typeof limitInput !== 'string' ||
      !/^\d+$/.test(limitInput)
    ) {
      throw new UnprocessableEntityException(
        'Limit không hợp lệ',
      );
    }

    limit = Number(limitInput);

    if (
      !Number.isSafeInteger(limit) ||
      limit < 1 ||
      limit > 200
    ) {
      throw new UnprocessableEntityException(
        'Limit phải từ 1 đến 200',
      );
    }
  }

  const options: ProductListOptions = {
    limit,
  };

  if (updatedSinceInput !== undefined) {
    if (
      !this.isValidTimestamp(updatedSinceInput)
    ) {
      throw new UnprocessableEntityException(
        'updated_since không hợp lệ',
      );
    }

    options.updatedSince = updatedSinceInput;
  }

  if (cursorInput !== undefined) {
    try {
      if (
        typeof cursorInput !== 'string' ||
        cursorInput.length > 1024 ||
        !/^[A-Za-z0-9_-]+$/.test(cursorInput)
      ) {
        throw new Error('Invalid cursor');
      }

      const decoded: unknown = JSON.parse(
        Buffer.from(
          cursorInput,
          'base64url',
        ).toString('utf8'),
      );

      if (
        !decoded ||
        typeof decoded !== 'object' ||
        Array.isArray(decoded)
      ) {
        throw new Error('Invalid cursor');
      }

      const cursor = decoded as Record<
        string,
        unknown
      >;

      if (
        !this.isValidTimestamp(cursor.updated_at) ||
        typeof cursor.id !== 'string' ||
        !cursor.id.trim() ||
        cursor.id.length > 200
      ) {
        throw new Error('Invalid cursor');
      }

      options.after = {
        updated_at: cursor.updated_at,
        id: cursor.id,
      };
    } catch {
      throw new UnprocessableEntityException(
        'Cursor không hợp lệ',
      );
    }
  }

  return this.repository.list(
    householdId,
    options,
  );
}
  // 3. Tra cứu mã vạch.
  async findByBarcode(
    householdId: string,
    barcode: string,
  ) {
    if (
      typeof barcode !== 'string' ||
      !barcode.trim() ||
      barcode.trim().length > 200
    ) {
      throw new BadRequestException(
        'Mã vạch không hợp lệ',
      );
    }

    return this.repository.findByBarcode(
      householdId,
      barcode.trim(),
    );
  }
}