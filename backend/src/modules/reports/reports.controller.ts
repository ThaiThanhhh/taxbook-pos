import { Controller, Get, Query, UseGuards } from '@nestjs/common';
import { CurrentUser, LedgerAuthGuard } from '../../common/http';
import type { Principal } from '../../common/http';
import { DailyProfitQuery, ReportRangeQuery, TopProductsQuery } from './reports.dto';
import { ReportsDemoGuard } from './reports-demo.guard';
import { ReportsService } from './reports.service';

@Controller('reports')
@UseGuards(LedgerAuthGuard, ReportsDemoGuard)
export class ReportsController {
  constructor(private readonly reports: ReportsService) {}

  @Get('daily-profit')
  dailyProfit(@CurrentUser() user: Principal, @Query() query: DailyProfitQuery) {
    return this.reports.dailyProfit(user.household_id, query.date);
  }

  @Get('top-products')
  topProducts(@CurrentUser() user: Principal, @Query() query: TopProductsQuery) {
    return this.reports.topProducts(user.household_id, query.from, query.to, query.limit);
  }

  @Get('cashflow')
  cashflow(@CurrentUser() user: Principal, @Query() query: ReportRangeQuery) {
    return this.reports.cashflow(user.household_id, query.from, query.to);
  }
}
