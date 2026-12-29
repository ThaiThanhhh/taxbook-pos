import { Type } from 'class-transformer';
import { Allow, ArrayMaxSize, ArrayMinSize, IsArray, IsBoolean, IsDateString, IsIn, IsInt, IsObject, IsOptional, IsString, IsUUID, Matches, Max, MaxLength, Min, MinLength, ValidateNested } from 'class-validator';

export class TaxDemoParameterDto {
  @IsString() version!: string;
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) effective_from!: string;
  @IsOptional() @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) effective_to?: string | null;
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) threshold_vnd!: number;
  @IsIn(['FULL_REVENUE', 'EXCESS_OVER_THRESHOLD']) vat_base!: 'FULL_REVENUE' | 'EXCESS_OVER_THRESHOLD';
  @IsArray() @ArrayMaxSize(2) @IsIn(['RATIO_REVENUE', 'PROFIT_15'], { each: true }) pit_methods!: string[];
  @IsObject() rates!: Record<string, { vat: number; pit_revenue: number }>;
  @IsString() filing_period!: string;
  @IsArray() @ArrayMaxSize(10) @IsString({ each: true }) legal_basis!: string[];
}

export class TaxDemoBaseDto {
  @IsString() sector_code!: string;
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) vat_base_vnd!: number;
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) pit_base_vnd!: number;
}

export class TaxDemoCalculationDto {
  @ValidateNested() @Type(() => TaxDemoParameterDto) params!: TaxDemoParameterDto;
  @IsArray() @ArrayMaxSize(6) @ValidateNested({ each: true }) @Type(() => TaxDemoBaseDto) bases!: TaxDemoBaseDto[];
}

export class TaxDemoThresholdDto {
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) revenue_vnd!: number;
  @IsInt() @Min(1) @Max(Number.MAX_SAFE_INTEGER) threshold_vnd!: number;
}

export class TaxDemoReminderDto {
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) today!: string;
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) due_on!: string;
}

export class TaxDemoThresholdAlertsDto {
  @IsUUID() parameter_id!: string;
  @IsInt() @Min(2000) @Max(2100) tax_year!: number;
  @IsInt() @Min(1) @Max(Number.MAX_SAFE_INTEGER) threshold_vnd!: number;
  @IsArray() @ArrayMinSize(1) @ArrayMaxSize(10) @IsInt({ each: true }) @Min(1, { each: true }) @Max(10000, { each: true })
  threshold_ratios_percent!: number[];
  @IsOptional() @IsArray() @ArrayMaxSize(32) @IsInt({ each: true }) @Min(1, { each: true }) @Max(Number.MAX_SAFE_INTEGER, { each: true })
  bracket_boundaries_vnd?: number[];
  @IsOptional() @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) household_established_on?: string;
  @IsOptional() @IsInt() @Min(0) @Max(366) new_household_grace_days?: number;
}

export class TaxDemoConfiguredThresholdAlertsDto {
  @IsUUID() parameter_id!: string;
  @IsInt() @Min(2000) @Max(2100) tax_year!: number;
}

export class TaxDemoConfiguredReminderDto {
  @IsUUID() parameter_id!: string;
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) period_end!: string;
  @IsIn(['RATIO', 'INCOME']) @IsOptional() pit_method?: 'RATIO' | 'INCOME';
  @IsString() @MinLength(1) @MaxLength(64) timezone!: string;
  @IsOptional() @IsArray() @ArrayMaxSize(366) @IsDateString({ strict: true }, { each: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/, { each: true }) holidays?: string[];
}

export class TaxDemoReminderScheduleDto {
  @IsUUID() parameter_id!: string;
  @IsIn(['MONTH', 'QUARTER', 'YEAR']) filing_period!: 'MONTH' | 'QUARTER' | 'YEAR';
  @IsString() @MinLength(1) @MaxLength(32) period_label!: string;
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) due_on!: string;
  @IsOptional() @IsInt() @Min(0) @Max(90) days_before?: number;
  @IsOptional() @IsArray() @ArrayMinSize(1) @ArrayMaxSize(10) @IsInt({ each: true }) @Min(0, { each: true }) @Max(90, { each: true })
  days_before_list?: number[];
  @IsString() @MinLength(1) @MaxLength(64) timezone!: string;
  @IsOptional() @IsArray() @ArrayMaxSize(366) @IsDateString({ strict: true }, { each: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/, { each: true }) holidays?: string[];
  @IsOptional() @IsIn(['NONE', 'NEXT_CONFIGURED_BUSINESS_DAY', 'PREVIOUS_CONFIGURED_BUSINESS_DAY'])
  holiday_adjustment?: 'NONE' | 'NEXT_CONFIGURED_BUSINESS_DAY' | 'PREVIOUS_CONFIGURED_BUSINESS_DAY';
}

export class TaxDemoConfirmDto {
  @IsUUID() period_id!: string;
  @IsUUID() snapshot_id!: string;
  @IsUUID() parameter_id!: string;
  @IsArray() @ArrayMaxSize(6) @ValidateNested({ each: true }) @Type(() => TaxDemoBaseDto) bases!: TaxDemoBaseDto[];
}

export class TaxPeriodCreateDto {
  @IsString() @MinLength(1) @MaxLength(64) label!: string;
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) start_date!: string;
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) end_date!: string;
}

/** The service validates the supplied parameter against the schema version. */
export class TaxParameterAdminDto {
  @Allow() schema_version?: unknown;
  @Allow() version?: unknown;
  @Allow() status?: unknown;
  @Allow() id?: unknown;
  @Allow() approved_by?: unknown;
  @Allow() effective_from?: unknown;
  @Allow() effective_to?: unknown;
  @Allow() threshold_vnd?: unknown;
  @Allow() vat_base?: unknown;
  @Allow() pit_methods?: unknown;
  @Allow() rates?: unknown;
  @Allow() filing_period?: unknown;
  @Allow() legal_basis?: unknown;
  @Allow() annual_exemption_threshold_vnd?: unknown;
  @Allow() industry_groups?: unknown;
  @Allow() activity_codes?: unknown;
  @Allow() brackets?: unknown;
  @Allow() calculation_policy?: unknown;
  @Allow() fixture_context?: unknown;
}

export class TaxPeriodPinParameterDto {
  @IsUUID() parameter_id!: string;
}

export class TaxEngineRevenueEventDto {
  @IsString() id!: string;
  @IsOptional() @IsString() activity_code?: string;
  @IsIn(['SALE','DISCOUNT','REFUND','CANCELLATION']) kind!: string;
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) amount_vnd!: number;
  @IsOptional() @IsString() reverses_id?: string;
}

export class TaxEngineExpenseEventDto {
  @IsString() id!: string;
  @IsOptional() @IsString() activity_code?: string;
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) amount_vnd!: number;
  @IsIn([true,false]) business_related!: boolean;
  @IsIn([true,false]) documented!: boolean;
  @IsIn(['CASH','NON_CASH']) payment_method!: string;
  @IsIn(['POSTED','CANCELLED']) status!: string;
}

export class TaxEngineV2InputDto {
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) as_of!: string;
  @IsIn(['RATIO','INCOME']) pit_method!: string;
  @IsObject() ytd_revenue_by_activity!: Record<string, number>;
  @IsObject() ytd_eligible_expense_by_activity!: Record<string, number>;
  @IsOptional() @IsObject() opening_loss_carryforward_by_activity?: Record<string, number>;
  @IsArray() @ArrayMaxSize(10000) @ValidateNested({ each: true }) @Type(() => TaxEngineRevenueEventDto) period_revenue_events!: TaxEngineRevenueEventDto[];
  @IsArray() @ArrayMaxSize(10000) @ValidateNested({ each: true }) @Type(() => TaxEngineExpenseEventDto) period_expenses!: TaxEngineExpenseEventDto[];
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) previously_declared_vat_vnd!: number;
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) previously_declared_pit_vnd!: number;
}

export class TaxPeriodCalculateDto {
  @IsUUID() snapshot_id!: string;
  @IsUUID() parameter_id!: string;
  @ValidateNested() @Type(() => TaxEngineV2InputDto) calculation_input!: TaxEngineV2InputDto;
}

export class TaxPeriodPreviewDto {
  @IsOptional() @IsIn(['RATIO','INCOME']) pit_method?: 'RATIO' | 'INCOME';
  @IsOptional() @IsUUID() snapshot_id?: string;
  @IsOptional() @IsUUID() parameter_id?: string;
  @IsOptional() @ValidateNested() @Type(() => TaxEngineV2InputDto) calculation_input?: TaxEngineV2InputDto;
}

export class TaxSandboxConfirmationDto extends TaxPeriodPreviewDto {
  @IsOptional() @IsBoolean() accept_excluded_expenses?: boolean;
  @IsOptional() @Matches(/^\d{1,19}$/) source_revision?: string;
}

export class TaxPriorDeclarationDto {
  @IsInt() @Min(2000) @Max(2100) tax_year!: number;
  @IsIn(['MONTH','QUARTER','YEAR']) filing_period!: 'MONTH' | 'QUARTER' | 'YEAR';
  @IsInt() @Min(1) @Max(12) period_number!: number;
  @IsObject() revenue_by_sector!: Record<string, number>;
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) eligible_expense_vnd!: number;
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) vat_declared_vnd!: number;
  @IsInt() @Min(0) @Max(Number.MAX_SAFE_INTEGER) pit_declared_vnd!: number;
  @IsOptional() @IsString() @MaxLength(200) declaration_reference?: string;
  @IsOptional() @IsString() @MaxLength(2000) declaration_image_url?: string;
}
