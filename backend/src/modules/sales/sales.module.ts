import { InvoiceModule } from '../invoice/invoice.module';
import { Module } from '@nestjs/common';
import { CatalogModule } from '../catalog/catalog.module';
import { LedgerAuthGuard } from '../../common/http';
import { LedgerModule } from '../ledger/ledger.module';

import { SalesController } from './sales.controller';
import { SalesSyncController } from './sales-sync.controller';

import { SalesRepository } from './sales.repository';
import { SalesSyncReviewRepository } from './sales-sync-review.repository';

import { SalesService } from './sales.service';
import { SalesLedgerAdapter } from './sales-ledger.adapter';
import { SalesPostingService } from './sales-posting.service';
import { SalesAccountingContextService } from './sales-accounting-context.service';
import { SalesOfflineRoutingService } from './sales-offline-routing.service';

@Module({
  imports: [
  LedgerModule,
  InvoiceModule,
  CatalogModule,
],

  controllers: [
    SalesController,
    SalesSyncController,
  ],

  providers: [
    SalesAccountingContextService,
    LedgerAuthGuard,
    SalesRepository,
    SalesSyncReviewRepository,
    SalesService,
    SalesLedgerAdapter,
    SalesPostingService,
    SalesOfflineRoutingService,
  ],

  exports: [SalesService],
})
export class SalesModule {}
