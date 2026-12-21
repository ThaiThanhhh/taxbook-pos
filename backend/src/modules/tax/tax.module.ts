import { BadRequestException, Body, Controller, ForbiddenException, Get, Headers, Module, NotFoundException, Param, Post, Query, ServiceUnavailableException, StreamableFile, UseGuards } from '@nestjs/common';
import { DraftSnapshotReader } from './draft-snapshot-reader';
import { TaxPeriodService } from './tax-period.service';
import { LedgerModule } from '../ledger/ledger.module';
import { CurrentUser, LedgerAuthGuard } from '../../common/http';
import type { Principal } from '../../common/http';
import { IsDateString, IsOptional, Matches } from 'class-validator';
import { resolve } from 'node:path';
import { loadParams, selectParams } from './tax-params';
import { assertTaxDemoEnvironment, TaxDemoService } from './tax-demo';
import { TaxDemoCalculationDto, TaxDemoConfirmDto, TaxDemoParameterDto, TaxDemoReminderDto, TaxDemoReminderScheduleDto, TaxDemoThresholdAlertsDto, TaxDemoThresholdDto } from './tax-demo.dto';
import { buildTaxDemoPdf, buildTaxDemoXlsx } from './tax-demo-return';

class TaxParamsQuery {
  @IsOptional() @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) as_of?: string;
}

@Controller('tax')
@UseGuards(LedgerAuthGuard)
export class TaxController {
  constructor(private readonly periodsService: TaxPeriodService, private readonly demo: TaxDemoService) {}

  @Get('periods')
  async periods(@CurrentUser() user: Principal) {
    return this.periodsService.list(user.household_id);
  }
  @Get('params')
  async params(@Query() query: TaxParamsQuery) {
    let params;
    try { params = await loadParams(resolve(process.env.TAX_CONFIG_DIR ?? '../config/tax')); }
    catch (error) { console.error(error); throw new ServiceUnavailableException('Tax configuration unavailable'); }
    const selected = selectParams(params, query.as_of ?? new Date().toISOString().slice(0, 10));
    if (!selected) throw new NotFoundException('No approved tax parameters effective on this date');
    return selected;
  }

  @Get('demo/params')
  demoParams(@CurrentUser() user: Principal) { return this.demo.listDrafts(user); }

  @Post('demo/params')
  createDemoParams(@CurrentUser() user: Principal, @Body() body: TaxDemoParameterDto) { return this.demo.createDraft(user, body); }

  @Post('demo/calculate')
  calculateDemo(@Body() body: TaxDemoCalculationDto) {
    return this.demo.calculate({ ...body.params, status: 'DRAFT_UNVERIFIED' }, body.bases);
  }

  @Post('demo/confirm-preview')
  confirmPreview(@Body() body: TaxDemoCalculationDto) {
    return this.demo.confirmPreview(this.demo.calculate({ ...body.params, status: 'DRAFT_UNVERIFIED' }, body.bases));
  }

  @Post('demo/confirm')
  confirmDemoPeriod(
    @CurrentUser() user: Principal,
    @Body() body: TaxDemoConfirmDto,
    @Headers('idempotency-key') idempotencyKey: string,
  ) {
    return this.demo.confirmPeriod(user, body, idempotencyKey);
  }

  @Post('demo/periods/:period_id/snapshot')
  async prepareDemoSnapshot(@CurrentUser() user: Principal, @Param('period_id') periodId: string) {
    assertTaxDemoEnvironment();
    if (user.role !== 'ADMIN') throw new ForbiddenException();
    return this.periodsService.prepareSnapshot(user.household_id, periodId);
  }

  @Get('demo/periods/:period_id/return-draft')
  async downloadDemoReturn(@CurrentUser() user: Principal, @Param('period_id') periodId: string,
    @Query('format') format = 'pdf') {
    const data = await this.demo.readReturnDraft(user, periodId);
    if (format === 'pdf') {
      return new StreamableFile(await buildTaxDemoPdf(data), {
        type: 'application/pdf', disposition: `attachment; filename="tax-return-demo-${periodId}.pdf"`,
      });
    }
    if (format === 'xlsx') {
      return new StreamableFile(buildTaxDemoXlsx(data), {
        type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        disposition: `attachment; filename="tax-return-demo-${periodId}.xlsx"`,
      });
    }
    throw new BadRequestException('format must be pdf or xlsx');
  }

  @Post('demo/threshold-preview')
  thresholdPreview(@Body() body: TaxDemoThresholdDto) {
    return this.demo.thresholdPreview(body.revenue_vnd, body.threshold_vnd);
  }

  @Post('demo/reminder-preview')
  reminderPreview(@Body() body: TaxDemoReminderDto) {
    return this.demo.reminderPreview(body.today, body.due_on);
  }

  @Post('demo/threshold-alerts')
  createDemoThresholdAlerts(@CurrentUser() user: Principal, @Body() body: TaxDemoThresholdAlertsDto) {
    return this.demo.createThresholdAlerts(user, body);
  }

  @Post('demo/reminders')
  createDemoReminder(@CurrentUser() user: Principal, @Body() body: TaxDemoReminderScheduleDto) {
    return this.demo.createReminder(user, body);
  }

  @Get('demo/reminders')
  listDemoReminders(@CurrentUser() user: Principal) { return this.demo.listReminders(user); }
}

@Module({ imports: [LedgerModule], controllers: [TaxController], providers: [LedgerAuthGuard, TaxPeriodService, DraftSnapshotReader, TaxDemoService], exports: [TaxPeriodService] })
export class TaxModule {}
