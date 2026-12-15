import { Module } from '@nestjs/common';

import { LedgerAuthGuard } from '../../common/http';

import { ProductController } from './product.controller';
import { ProductService } from './product.service';
import { ProductRepository } from './product.repository';

import { InventoryController } from './inventory.controller';
import { InventoryService } from './inventory.service';
import { InventoryRepository } from './inventory.repository';

@Module({
  controllers: [
    ProductController,
    InventoryController,
  ],

  providers: [
    LedgerAuthGuard,
    ProductService,
    ProductRepository,
    InventoryService,
    InventoryRepository,
  ],

  exports: [
    ProductService,
    ProductRepository,
    InventoryService,
    InventoryRepository,
  ],
})
export class CatalogModule {}