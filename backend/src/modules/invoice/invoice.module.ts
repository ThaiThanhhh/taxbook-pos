
import { Module } from '@nestjs/common';
import { LedgerAuthGuard } from '../../common/http';
import { InvoiceController } from './invoice.controller';

import { InvoiceRepository } from './invoice.repository';
import { InvoiceOutboxRepository } from './invoice-outbox.repository';
import { MockInvoiceProvider } from './mock-invoice.provider';
import { InvoiceOutboxWorkerService } from './invoice-outbox-worker.service';

@Module({
  controllers: [InvoiceController],
  providers: [
    LedgerAuthGuard,
    InvoiceRepository,
    InvoiceOutboxRepository,
    MockInvoiceProvider,
    InvoiceOutboxWorkerService,
  ],
  exports: [
    InvoiceRepository,
    InvoiceOutboxRepository,
    InvoiceOutboxWorkerService,
  ],
})
export class InvoiceModule {}
