import {
  Body, Controller, ForbiddenException, Get, Headers, Injectable, NotFoundException, Param, Post, UseFilters, UseGuards,
} from '@nestjs/common';
import { Database } from '../../common/database';
import { ApiErrorFilter, CurrentUser, LedgerAuthGuard, type Principal } from '../../common/http';
import { SalesRefundService } from './sales-refund.service';

@Injectable()
export class SalesRefundSandboxGuard {
  constructor(private readonly database: Database) {}

  async canActivate() {
    let target: URL;
    try {
      target = new URL(process.env.DATABASE_URL ?? '');
    } catch {
      throw new NotFoundException();
    }
    if (process.env.SALES_REFUND_SANDBOX !== 'true' ||
        !['postgres:', 'postgresql:'].includes(target.protocol) ||
        !['localhost', '127.0.0.1'].includes(target.hostname) ||
        target.pathname !== '/taxbook_sales_test') {
      throw new NotFoundException();
    }
    const { rows: [server] } = await this.database.query<{ db: string }>('SELECT current_database() AS db');
    if (server?.db !== 'taxbook_sales_test') throw new NotFoundException();
    return true;
  }
}

@Controller('sales/:sale_id/refunds')
@UseGuards(LedgerAuthGuard, SalesRefundSandboxGuard)
@UseFilters(ApiErrorFilter)
export class SalesRefundController {
  constructor(private readonly refunds: SalesRefundService) {}

  @Post()
  create(@CurrentUser() principal: Principal, @Param('sale_id') saleId: string,
    @Headers('idempotency-key') key: string, @Body() body: unknown) {
    if (principal.role !== 'OWNER' && principal.role !== 'ADMIN') throw new ForbiddenException();
    return this.refunds.create(principal.household_id, saleId, key, body);
  }

  @Get()
  list(@CurrentUser() principal: Principal, @Param('sale_id') saleId: string) {
    return this.refunds.list(principal.household_id, saleId);
  }

  @Get(':refund_id')
  detail(@CurrentUser() principal: Principal, @Param('sale_id') saleId: string, @Param('refund_id') refundId: string) {
    return this.refunds.detail(principal.household_id, saleId, refundId);
  }
}
