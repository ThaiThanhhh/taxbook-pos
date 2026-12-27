import { Type } from 'class-transformer';
import { IsBoolean, IsDateString, IsIn, IsInt, IsObject, IsString, Matches, Max, MaxLength, Min, MinLength, ValidateIf, ValidateNested } from 'class-validator';
import { INDUSTRY_GROUPS } from '../tax/tax-parameter-config';

const Optional = () => ValidateIf((_object, value) => value !== undefined);

const expensePaymentMethods = ['CASH', 'BANK_TRANSFER'] as const;

export class ExpenseTaxDetails {
  @Optional() @IsBoolean() business_related?: boolean;
  @Optional() @IsIn(['INVOICE','OTHER','NONE']) document_type?: 'INVOICE' | 'OTHER' | 'NONE';
  @Optional() @IsString() @MinLength(1) @MaxLength(200) document_number?: string;
  @Optional() @IsString() @MinLength(1) @MaxLength(2000) document_image_url?: string;
  @Optional() @IsIn(['ORDINARY','OWNER_MEMBER_SALARY','FINE','PERSONAL'])
  expense_kind?: 'ORDINARY' | 'OWNER_MEMBER_SALARY' | 'FINE' | 'PERSONAL';
  @Optional() @IsIn(INDUSTRY_GROUPS) sector_code?: string;
}

export class ExpenseConfirmationInput {
  @Optional() @IsIn(expensePaymentMethods) payment_method?: typeof expensePaymentMethods[number];
  @Optional() @IsObject() @ValidateNested() @Type(() => ExpenseTaxDetails) tax_details?: ExpenseTaxDetails;
}

export class ExpenseInput extends ExpenseConfirmationInput {
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) date!: string;
  @IsInt() @Min(1) @Max(Number.MAX_SAFE_INTEGER) amount_vnd!: number;
  @IsString() @MinLength(1) @MaxLength(200) category!: string;
  @Optional() @IsString() @MaxLength(200) vendor?: string;
  @Optional() @IsString() @MaxLength(2000) image_url?: string;
  @Optional() @IsIn(['MANUAL', 'OCR']) source?: 'MANUAL' | 'OCR';
}

export class PageQuery {
  @Optional() @IsString() @MaxLength(2000) cursor?: string;
  @Optional() @Type(() => Number) @IsInt() @Min(1) @Max(200) limit = 50;
}
export class LedgerQuery extends PageQuery {
  @Optional() @IsString() @MinLength(1) @MaxLength(100) book?: string;
  @Optional() @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) from?: string;
  @Optional() @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) to?: string;
  @Optional() @IsIn(['REVENUE', 'EXPENSE', 'CASH', 'BANK']) type?: 'REVENUE' | 'EXPENSE' | 'CASH' | 'BANK';
  @Optional() @IsString() @MinLength(1) @MaxLength(200) search?: string;
}
export class BankQuery extends PageQuery {
  @Optional() @IsIn(['MATCHED', 'UNMATCHED']) status?: string;
}
export class BankMatchInput {
  @IsIn(['CONFIRM', 'UNMATCH']) action!: 'CONFIRM' | 'UNMATCH';
  @Optional() @IsString() ledger_id?: string;
}
