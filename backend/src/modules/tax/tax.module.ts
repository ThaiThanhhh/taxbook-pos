import { BadRequestException, Body, ConflictException, Controller, ForbiddenException, Get, Headers, HttpCode, Module, NotFoundException, Param, Post, Query, StreamableFile, UseGuards } from '@nestjs/common';
import { DraftSnapshotReader } from './draft-snapshot-reader';
import { TaxPeriodService } from './tax-period.service';
import { LedgerModule } from '../ledger/ledger.module';
import { CurrentUser, LedgerAuthGuard } from '../../common/http';
import type { Principal } from '../../common/http';
import { IsDateString, IsOptional, Matches } from 'class-validator';
import { assertTaxDemoEnvironment, TaxDemoService, taxDemoReadVersion } from './tax-demo';
import { TaxDemoCalculationDto, TaxDemoConfirmDto, TaxDemoConfiguredReminderDto, TaxDemoConfiguredThresholdAlertsDto, TaxDemoParameterDto, TaxDemoReminderDto, TaxDemoReminderScheduleDto, TaxDemoThresholdAlertsDto, TaxDemoThresholdDto, TaxParameterAdminDto, TaxPeriodCreateDto, TaxPeriodPinParameterDto, TaxPeriodPreviewDto, TaxPriorDeclarationDto, TaxSandboxConfirmationDto } from './tax-demo.dto';
import { TaxParameterAdminService } from './tax-parameter-admin.service';
import { calculateDraftTaxV2 } from './tax-engine-v2';
import { buildTaxDemoCsv, buildTaxDemoPdf, buildTaxDemoXlsx } from './tax-demo-return';

class TaxParamsQuery {
  @IsOptional() @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) as_of?: string;
}

@Controller('tax')
@UseGuards(LedgerAuthGuard)
export class TaxController {
  constructor(private readonly periodsService: TaxPeriodService, private readonly demo: TaxDemoService,
    private readonly parameterAdmin: TaxParameterAdminService) {}

  @Get('periods')
  async periods(@CurrentUser() user: Principal, @Query('cursor') cursor?: string, @Query('limit') limit?: string) {
    return this.periodsService.list(user.household_id, { cursor, limit: limit === undefined ? undefined : Number(limit) });
  }
  @Post('periods')
  createPeriod(@CurrentUser() user: Principal, @Body() body: TaxPeriodCreateDto,
    @Headers('idempotency-key') key: string) {
    if (!key) throw new BadRequestException('Idempotency-Key is required');
    return this.periodsService.create(user.household_id, user.role, body, key);
  }
  @Post('demo/prior-declarations')
  importPrior(@CurrentUser() user: Principal, @Body() body: TaxPriorDeclarationDto, @Headers('idempotency-key') key: string) {
    assertTaxDemoEnvironment();
    return this.periodsService.importPrior(user, body, key ?? '');
  }
  @Get('periods/:period_id')
  period(@CurrentUser() user: Principal, @Param('period_id') periodId: string) {
    return this.periodsService.get(user.household_id, periodId);
  }
  @Get('periods/:period_id/audit')
  periodAudit(@CurrentUser() user: Principal, @Param('period_id') periodId: string) {
    return this.periodsService.auditHistory(user.household_id, periodId);
  }
  @Post('periods/:period_id/calculate')
  @HttpCode(200)
  async calculateOfficialPeriod(@CurrentUser() user: Principal, @Param('period_id') periodId: string) {
    const period = await this.periodsService.get(user.household_id, periodId);
    if (period.status !== 'DRAFT') throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Confirmed period cannot be changed' });
    await this.periodsService.recordAudit(user.household_id, user.role, periodId, 'OFFICIAL_CALCULATION_BLOCKED', { reason: 'NO_APPROVED_TAX_ENGINE' });
    throw new ConflictException({ code: 'TAX_POLICY_UNAPPROVED', message: 'Official calculation is disabled until BA tax policy is approved; use the sandbox draft API' });
  }
  @Post('periods/:period_id/confirm')
  @HttpCode(200)
  async confirmOfficialPeriod(@CurrentUser() user: Principal, @Param('period_id') periodId: string) {
    const period = await this.periodsService.get(user.household_id, periodId);
    if (period.status !== 'DRAFT') throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Period is already confirmed' });
    await this.periodsService.recordAudit(user.household_id, user.role, periodId, 'OFFICIAL_CONFIRMATION_BLOCKED', { reason: 'NO_APPROVED_TAX_ENGINE' });
    throw new ConflictException({ code: 'TAX_POLICY_UNAPPROVED', message: 'Official confirmation is disabled until BA tax policy is approved; use the sandbox draft API' });
  }
  @Post('periods/:period_id/parameter')
  @HttpCode(200)
  async pinDraftParameter(@CurrentUser() user: Principal, @Param('period_id') periodId: string, @Body() body: TaxPeriodPinParameterDto) {
    assertTaxDemoEnvironment();
    if (user.role !== 'ADMIN') throw new ForbiddenException();
    return this.periodsService.pinDraftParameter(user.household_id, user.role, periodId, body.parameter_id);
  }
  @Get('demo/snapshots/:snapshot_id')
  async snapshotFreshness(@CurrentUser() user: Principal, @Param('snapshot_id') snapshotId: string) {
    assertTaxDemoEnvironment();
    if (user.role !== 'ADMIN') throw new ForbiddenException();
    return this.periodsService.readSnapshot(user.household_id, snapshotId);
  }
  @Post('demo/periods/:period_id/calculate')
  @HttpCode(200)
  async calculatePeriodDraft(@CurrentUser() user: Principal, @Param('period_id') periodId: string, @Body() body: TaxPeriodPreviewDto,
    @Headers('idempotency-key') key: string) {
    assertTaxDemoEnvironment();
    if (body.pit_method) {
      if (user.role !== 'OWNER' && user.role !== 'ACCOUNTANT' && user.role !== 'ADMIN') throw new ForbiddenException();
      if (body.parameter_id !== undefined || body.snapshot_id !== undefined || body.calculation_input !== undefined) {
        throw new BadRequestException('Ledger-backed calculations only accept pit_method');
      }
      if (!key) throw new BadRequestException('Idempotency-Key is required');
      return this.periodsService.previewFromLedger(user.household_id, user.role, periodId, body.pit_method, key);
    }
    if (user.role !== 'ADMIN') throw new ForbiddenException();
    if (!body.snapshot_id || !body.parameter_id || !body.calculation_input) throw new BadRequestException('Incomplete admin calculation inputs');
    const [period, snapshot, parameter] = await Promise.all([
      this.periodsService.get(user.household_id, periodId),
      this.periodsService.readSnapshot(user.household_id, body.snapshot_id),
      this.parameterAdmin.getDraftForCalculation(user, body.parameter_id),
    ]);
    if (period.status !== 'DRAFT') throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Confirmed period cannot be recalculated' });
    if (period.param_set_id !== body.parameter_id || snapshot.param_set_id !== body.parameter_id || snapshot.period_id !== periodId) {
      throw new ConflictException({ code: 'PARAMETER_MISMATCH', message: 'Period and snapshot must pin the supplied parameter version' });
    }
    if (snapshot.stale) throw new ConflictException({ code: 'SNAPSHOT_STALE', message: 'Rebuild the Ledger snapshot before calculating', details: snapshot.stale_reasons });
    if (parameter.legacy) throw new ConflictException('Tax Engine v2 requires schema_version 2');
    const calculationInput = body.calculation_input as unknown as Parameters<typeof calculateDraftTaxV2>[1];
    if (calculationInput.as_of !== period.end_date) throw new ConflictException('calculation_input.as_of must equal period end_date');
    const result = calculateDraftTaxV2(parameter, calculationInput);
    const periodRevenue = result.activity_lines.reduce((sum, line) => sum + line.period_revenue_vnd, 0);
    if (periodRevenue !== snapshot.totals.revenue_vnd) {
      throw new ConflictException({ code: 'SNAPSHOT_INPUT_MISMATCH', message: 'Draft calculation revenue must equal the persisted period snapshot' });
    }
    await this.periodsService.recordAudit(user.household_id, user.role, periodId, 'DRAFT_TAX_CALCULATED', {
      snapshot_id: snapshot.id, parameter_id: body.parameter_id, parameter_version: parameter.version,
      revenue_vnd: result.revenue_ytd_vnd, official: false,
    });
    return { period_id: periodId, snapshot_id: snapshot.id, parameter_id: body.parameter_id,
      status: 'DRAFT_PREVIEW', official: false, stale: false, calculation: result };
  }
  @Post('demo/periods/:period_id/confirm')
  @HttpCode(200)
  async confirmV2Draft(@CurrentUser() user: Principal, @Param('period_id') periodId: string,
    @Body() body: TaxSandboxConfirmationDto, @Headers('idempotency-key') key: string) {
    assertTaxDemoEnvironment();
    if (body.pit_method) {
      if (body.parameter_id !== undefined || body.snapshot_id !== undefined || body.calculation_input !== undefined) {
        throw new BadRequestException('Ledger-backed confirmation only accepts pit_method, accept_excluded_expenses and source_revision');
      }
      return this.periodsService.confirmFromLedger(user, periodId, body.pit_method, body.accept_excluded_expenses ?? false, key ?? '', body.source_revision);
    }
    if (user.role !== 'ADMIN') throw new ForbiddenException();
    if (!key) throw new BadRequestException('Idempotency-Key is required');
    if (!body.snapshot_id || !body.parameter_id || !body.calculation_input) throw new BadRequestException('Incomplete admin calculation inputs');
    const [period, snapshot, parameter] = await Promise.all([
      this.periodsService.get(user.household_id, periodId),
      this.periodsService.readSnapshot(user.household_id, body.snapshot_id),
      this.parameterAdmin.getDraftForCalculation(user, body.parameter_id),
    ]);
    if (period.param_set_id !== body.parameter_id || snapshot.param_set_id !== body.parameter_id || snapshot.period_id !== periodId) {
      throw new ConflictException({ code: 'PARAMETER_MISMATCH', message: 'Period and snapshot must pin the supplied parameter version' });
    }
    if (snapshot.stale) throw new ConflictException({ code: 'SNAPSHOT_STALE', message: 'Rebuild the Ledger snapshot before confirmation', details: snapshot.stale_reasons });
    if (parameter.legacy) throw new ConflictException('Tax Engine v2 requires schema_version 2');
    return this.demo.confirmDraftV2(user, { period_id: periodId, snapshot_id: body.snapshot_id,
      parameter_id: body.parameter_id, calculation_input: body.calculation_input as unknown as Parameters<typeof calculateDraftTaxV2>[1] }, parameter, key);
  }
  @Get('params')
  async params(@Query() query: TaxParamsQuery) {
    const asOf = query.as_of ?? new Date().toISOString().slice(0, 10);
    const selected = await this.parameterAdmin.readableParams(asOf);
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
  @HttpCode(200)
  async prepareDemoSnapshot(@CurrentUser() user: Principal, @Param('period_id') periodId: string) {
    assertTaxDemoEnvironment();
    if (user.role !== 'ADMIN') throw new ForbiddenException();
    return this.periodsService.prepareSnapshot(user.household_id, periodId);
  }

  @Get('demo/periods/:period_id/return-draft')
  async downloadDemoReturn(@CurrentUser() user: Principal, @Param('period_id') periodId: string,
    @Query('format') format = 'pdf', @Query('pit_method') method?: string) {
    assertTaxDemoEnvironment();
    if (method !== undefined && method !== 'RATIO' && method !== 'INCOME') throw new BadRequestException('Unknown pit_method');
    const data = await this.demo.readReturnDraft(user, periodId).catch(error => {
      if (!(error instanceof NotFoundException) || !method) throw error;
      return this.periodsService.exportLedgerDraft(user, periodId, method);
    });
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
    if (format === 'csv') {
      return new StreamableFile(buildTaxDemoCsv(data), {
        type: 'text/csv; charset=utf-8', disposition: `attachment; filename="tax-return-demo-${periodId}.csv"`,
      });
    }
    throw new BadRequestException('format must be pdf, xlsx, or csv');
  }

  @Get('periods/:period_id/return-draft')
  downloadPeriodReturn(@CurrentUser() user: Principal, @Param('period_id') periodId: string,
    @Query('format') format = 'pdf', @Query('pit_method') method?: string) {
    return this.downloadDemoReturn(user, periodId, format, method);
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

  @Get('demo/threshold-alerts')
  listDemoThresholdAlerts(@CurrentUser() user: Principal) { return this.demo.listThresholdAlerts(user); }

  @Get('demo/threshold-alerts/history')
  listDemoThresholdAlertHistory(@CurrentUser() user: Principal) { return this.demo.listThresholdAlertHistory(user); }

  @Post('demo/threshold-alerts/from-ba-config')
  createDemoThresholdAlertsFromBaConfig(@CurrentUser() user: Principal, @Body() body: TaxDemoConfiguredThresholdAlertsDto) {
    return this.demo.createBaV2ThresholdAlerts(user, body);
  }

  @Post('demo/reminders')
  createDemoReminder(@CurrentUser() user: Principal, @Body() body: TaxDemoReminderScheduleDto) {
    if (body.days_before === undefined || body.days_before_list !== undefined) {
      throw new BadRequestException('days_before is required for a single reminder; use the schedule endpoint for a list');
    }
    return this.demo.createReminder(user, body);
  }

  @Post('demo/reminders/schedule')
  createDemoReminderSchedule(@CurrentUser() user: Principal, @Body() body: TaxDemoReminderScheduleDto) {
    if (!Array.isArray(body.days_before_list) || body.days_before_list.length === 0) {
      throw new BadRequestException('days_before_list is required for batch reminder scheduling');
    }
    return this.demo.createReminder(user, body);
  }

  @Post('demo/reminders/from-ba-config')
  createDemoRemindersFromBaConfig(@CurrentUser() user: Principal, @Body() body: TaxDemoConfiguredReminderDto) {
    return this.demo.createBaV2ReminderSchedule(user, body);
  }

  @Get('demo/reminders')
  listDemoReminders(@CurrentUser() user: Principal) { return this.demo.listReminders(user); }

  @Post('demo/reminders/:reminder_id/complete')
  completeDemoReminder(@CurrentUser() user: Principal, @Param('reminder_id') reminderId: string) {
    return this.demo.completeReminder(user, reminderId);
  }
}

@Controller('reminders')
@UseGuards(LedgerAuthGuard)
export class ReminderController {
  constructor(private readonly demo: TaxDemoService) {}

  @Get()
  async list(@CurrentUser() user: Principal) {
    if (user.role !== 'OWNER' && user.role !== 'ADMIN') throw new ForbiddenException();
    if (!taxDemoReadVersion()) return { items: [] };
    const { items } = await this.demo.listReminders({ ...user, role: 'OWNER' });
    const unique = new Map<string, typeof items[number]>();
    for (const item of items) {
      const key = JSON.stringify([item.filing_period, item.period_label, item.due_on]);
      const existing = unique.get(key);
      if (!existing || (existing.status === 'COMPLETED' && item.status !== 'COMPLETED')) unique.set(key, item);
    }
    return { items: [...unique.values()].map(item => ({
      id: item.id, kind: 'TAX_FILING', title: `Hạn kê khai thuế ${item.period_label} (sandbox)`,
      due_date: item.due_on, status: item.status, filing_period: item.filing_period,
      period_label: item.period_label, official: false, delivered: false,
    })) };
  }
}

@Controller('admin/tax-param-sets')
@UseGuards(LedgerAuthGuard)
export class TaxParameterAdminController {
  constructor(private readonly parameters: TaxParameterAdminService) {}
  @Get() list(@CurrentUser() user: Principal) { return this.parameters.list(user); }
  @Post() create(@CurrentUser() user: Principal, @Body() body: TaxParameterAdminDto,
    @Headers('idempotency-key') key: string) {
    if (!key) throw new BadRequestException('Idempotency-Key is required');
    return this.parameters.createDraft(user, body as unknown as Record<string, unknown>, key);
  }
  @Get(':parameter_id') get(@CurrentUser() user: Principal, @Param('parameter_id') id: string) {
    return this.parameters.get(user, id);
  }
  @Get(':parameter_id/audit') audit(@CurrentUser() user: Principal, @Param('parameter_id') id: string) {
    return this.parameters.audit(user, id);
  }
}

@Module({ imports: [LedgerModule], controllers: [TaxController, TaxParameterAdminController, ReminderController], providers: [LedgerAuthGuard, TaxPeriodService, DraftSnapshotReader, TaxDemoService, TaxParameterAdminService], exports: [TaxPeriodService, TaxParameterAdminService] })
export class TaxModule {}
