import { Body, Controller, Headers, HttpCode, Param, Post, UseGuards } from '@nestjs/common';
import { CurrentUser, LedgerAuthGuard, type Principal } from '../../common/http';
import { SalesCancellationService } from './sales-cancellation.service';

@Controller('sales')
@UseGuards(LedgerAuthGuard)
export class SalesCancellationController {
  constructor(private readonly cancellation: SalesCancellationService) {}

  @Post(':sale_id/cancel')
  @HttpCode(200)
  cancel(
    @CurrentUser() user: Principal,
    @Param('sale_id') saleId: string,
    @Headers('idempotency-key') key: string,
    @Body() body: unknown,
  ) {
    return this.cancellation.cancel(user.household_id, saleId, key, body);
  }
}
