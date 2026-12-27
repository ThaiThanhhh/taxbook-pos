import { Body, Controller, Get, Put, UseGuards } from '@nestjs/common';
import { Transform } from 'class-transformer';
import { IsIn, IsOptional, IsString, Length, Matches } from 'class-validator';
import {
  CurrentUser,
  LedgerAuthGuard,
  type Principal,
} from '../../common/http';
import { HouseholdService } from './household.service';
import { INDUSTRY_GROUPS, type IndustryGroup } from '../tax/tax-parameter-config';

function optionalText({ value }: { value: unknown }) {
  return typeof value === 'string' ? value.trim() || null : value;
}

export class OnboardingDto {
  @Transform(({ value }) => (typeof value === 'string' ? value.trim() : value))
  @IsString()
  @Length(1, 200)
  @Matches(/^[^\x00]+$/)
  shop_name!: string;

  @Transform(optionalText)
  @IsOptional()
  @IsString()
  @Length(1, 500)
  @Matches(/^[^\x00]+$/)
  address?: string | null;

  @Transform(optionalText)
  @IsOptional()
  @IsString()
  @Matches(/^0[0-9]{9}$/)
  business_phone?: string | null;

  @IsIn(INDUSTRY_GROUPS)
  sector_code!: IndustryGroup;
}

@Controller('households/me')
@UseGuards(LedgerAuthGuard)
export class HouseholdController {
  constructor(private readonly households: HouseholdService) {}

  @Get()
  read(@CurrentUser() user: Principal) {
    return this.households.profile(user);
  }

  @Put('onboarding')
  complete(@CurrentUser() user: Principal, @Body() body: OnboardingDto) {
    return this.households.profile(user, body);
  }
}
