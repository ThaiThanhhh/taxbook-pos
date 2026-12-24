import {
  Body,
  Controller,
  ForbiddenException,
  Get,
  Headers,
  Param,
  Post,
  Put,
  UseGuards,
  Query,
} from '@nestjs/common';

import {
  CurrentUser,
  LedgerAuthGuard,
  type Principal,
} from '../../common/http';

import { ProductService } from './product.service';

@Controller('products')
@UseGuards(LedgerAuthGuard)
export class ProductController {
  constructor(
    private readonly productService: ProductService,
  ) {}

  private assertCanWrite(user: Principal): void {
    if (
      user.role !== 'OWNER' &&
      user.role !== 'ADMIN'
    ) {
      throw new ForbiddenException(
        'Không có quyền quản lý sản phẩm',
      );
    }
  }
// GET /api/v1/products
@Get()
async list(
  @CurrentUser() user: Principal,
  @Query('limit') limit?: unknown,
  @Query('cursor') cursor?: unknown,
  @Query('updated_since') updatedSince?: unknown,
) {
  return this.productService.list(
    user.household_id,
    limit,
    cursor,
    updatedSince,
  );
}
  // POST /api/v1/products
  @Post()
  async create(
    @CurrentUser() user: Principal,
    @Body() body: unknown,
    @Headers('idempotency-key')
    idempotencyKey?: string,
  ) {
    this.assertCanWrite(user);

    return this.productService.create(
      user.household_id,
      body,
      idempotencyKey,
    );
  }

  // PUT /api/v1/products/:product_id
  @Put(':product_id')
  async update(
    @CurrentUser() user: Principal,
    @Param('product_id') productId: string,
    @Body() body: unknown,
  ) {
    this.assertCanWrite(user);

    return this.productService.update(
      user.household_id,
      productId,
      body,
    );
  }

  // GET /api/v1/products/by-barcode/:code
  @Get('by-barcode/:code')
  async findByBarcode(
    @CurrentUser() user: Principal,
    @Param('code') barcode: string,
  ) {
    return this.productService.findByBarcode(
      user.household_id,
      barcode,
    );
  }
}