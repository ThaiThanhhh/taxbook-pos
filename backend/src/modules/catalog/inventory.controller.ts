import {
  Body,
  Controller,
  ForbiddenException,
  Get,
  Param,
  Post,
  UseGuards,
} from '@nestjs/common';

import {
  CurrentUser,
  LedgerAuthGuard,
  type Principal,
} from '../../common/http';

import { InventoryService } from './inventory.service';

@Controller('products/:product_id')
@UseGuards(LedgerAuthGuard)
export class InventoryController {
  constructor(
    private readonly inventoryService: InventoryService,
  ) {}

  // GET /api/v1/products/:product_id/stock
  @Get('stock')
  async getBalance(
    @CurrentUser() user: Principal,
    @Param('product_id') productId: string,
  ) {
    return this.inventoryService.getBalance(
      user.household_id,
      productId,
    );
  }

  // POST /api/v1/products/:product_id/stock-in
  @Post('stock-in')
  async stockIn(
    @CurrentUser() user: Principal,
    @Param('product_id') productId: string,
    @Body() body: unknown,
  ) {
    if (
      user.role !== 'OWNER' &&
      user.role !== 'ADMIN'
    ) {
      throw new ForbiddenException(
        'Không có quyền nhập kho',
      );
    }

    return this.inventoryService.stockIn(
      user.household_id,
      productId,
      body,
    );
  }
}