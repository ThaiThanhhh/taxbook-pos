import { Module } from '@nestjs/common';
import { LedgerAuthGuard } from '../../common/http';
import { ReportsController } from './reports.controller';
import { ReportsDemoGuard } from './reports-demo.guard';
import { ReportsService } from './reports.service';

@Module({
  controllers: [ReportsController],
  providers: [LedgerAuthGuard, ReportsDemoGuard, ReportsService],
})
export class ReportsModule {}
