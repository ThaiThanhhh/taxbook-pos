
import { Module } from '@nestjs/common';

import { AppController } from './app.controller';
import { AppService } from './app.service';

import { LedgerModule } from './modules/ledger/ledger.module';
import { TaxModule } from './modules/tax/tax.module';
import { SalesModule } from './modules/sales/sales.module';
import { CatalogModule } from './modules/catalog/catalog.module';

import { InvoiceModule } from './modules/invoice/invoice.module';
import { ReportsModule } from './modules/reports/reports.module';
import { AuthModule } from './modules/auth/auth.module';
import { AiGatewayModule } from './modules/ai-gateway/ai-gateway.module';
import { HouseholdController } from './modules/households/household.controller';
import { HouseholdService } from './modules/households/household.service';
import { SyncChangesModule } from './modules/sync/sync-changes.controller';
@Module({
  imports: [
    LedgerModule,
    TaxModule,
    SalesModule,
    CatalogModule,
    InvoiceModule,
    ReportsModule,
    AuthModule,
    AiGatewayModule,
    SyncChangesModule,
  ],
  controllers: [AppController, HouseholdController],
  providers: [AppService, HouseholdService],
})
export class AppModule {}
