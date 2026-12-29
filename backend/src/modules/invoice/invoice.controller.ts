import { Controller, Get, Headers, HttpCode, Param, Post, Query, UseGuards } from '@nestjs/common';
import { CurrentUser, LedgerAuthGuard, type Principal } from '../../common/http';
import { InvoiceRepository } from './invoice.repository';

@Controller('invoices')
@UseGuards(LedgerAuthGuard)
export class InvoiceController {
  constructor(private readonly invoices: InvoiceRepository) {}

  @Get()
  list(@CurrentUser() principal: Principal, @Query() query: Record<string, unknown>) {
    return this.invoices.list(principal.household_id, query);
  }

  @Get('by-sale/:sale_id')
  bySale(@CurrentUser() principal: Principal, @Param('sale_id') saleId: string) {
    return this.invoices.issuanceBySale(principal.household_id, saleId);
  }

  @Get(':invoice_id')
  detail(@CurrentUser() principal: Principal, @Param('invoice_id') invoiceId: string) {
    return this.invoices.findById(principal.household_id, invoiceId);
  }

  @Post(':invoice_id/retry')
  @HttpCode(202)
  retry(
    @CurrentUser() principal: Principal,
    @Param('invoice_id') invoiceId: string,
    @Headers('idempotency-key') key?: string,
  ) {
    return this.invoices.retry(principal.household_id, invoiceId, key);
  }
}
