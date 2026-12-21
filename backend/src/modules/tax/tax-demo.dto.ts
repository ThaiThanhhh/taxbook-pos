import { Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsDateString, IsIn, IsInt, IsObject, IsOptional, IsString, IsUUID, Matches, Max, MaxLength, Min, MinLength, ValidateNested } from 'class-validator';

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
  @IsArray() @ArrayMaxSize(4) @ValidateNested({ each: true }) @Type(() => TaxDemoBaseDto) bases!: TaxDemoBaseDto[];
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
}

export class TaxDemoReminderScheduleDto {
  @IsUUID() parameter_id!: string;
  @IsIn(['MONTH', 'QUARTER', 'YEAR']) filing_period!: 'MONTH' | 'QUARTER' | 'YEAR';
  @IsString() @MinLength(1) @MaxLength(32) period_label!: string;
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) due_on!: string;
  @IsInt() @Min(0) @Max(90) days_before!: number;
  @IsString() @MinLength(1) @MaxLength(64) timezone!: string;
}

export class TaxDemoConfirmDto {
  @IsUUID() period_id!: string;
  @IsUUID() snapshot_id!: string;
  @IsUUID() parameter_id!: string;
  @IsArray() @ArrayMaxSize(4) @ValidateNested({ each: true }) @Type(() => TaxDemoBaseDto) bases!: TaxDemoBaseDto[];
}
