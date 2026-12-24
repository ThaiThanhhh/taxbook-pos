import { Transform } from 'class-transformer';

import {
  IsString,
  IsNotEmpty,
  IsISO8601,
  Length,
  Matches,
  MaxLength,
  ValidateIf,
} from 'class-validator';

import {
  VerifyFirebaseOtpDto,
} from './firebase-otp.dto';

export class StartRegistrationDto {
  @IsString()
  @Length(10, 10)
  @Matches(/^0[0-9]{9}$/)
  phone!: string;

  @ValidateIf((_object, value) => value !== undefined)
  @IsString()
  @IsNotEmpty()
  @Matches(/\S/)
  @MaxLength(200)
  device_id?: string;
}

export class RegisterDto extends VerifyFirebaseOtpDto {
  @IsString()
  @Length(10, 10)
  @Matches(/^0[0-9]{9}$/)
  phone!: string;

  @Transform(({ value }) =>
    typeof value === 'string'
      ? value.trim().replace(/\s+/gu, ' ')
      : value,
  )
  @IsString()
  @Length(2, 60)
  @Matches(/\p{L}/u)
  @Matches(/^[^\p{Cc}\p{Cf}]+$/u)
  full_name!: string;

  @IsString()
  @Length(6, 6)
  @Matches(/^[0-9]{6}$/)
  pin!: string;

  @ValidateIf((_object, value) => value !== undefined)
  @IsString()
  @Matches(/^(?:[0-9]{10}|[0-9]{13})(?![\s\S])/)
  tax_code?: string;

  @IsString()
  @IsISO8601({
    strict: true,
    strictSeparator: true,
  })
  @Matches(
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?Z(?![\s\S])/,
  )
  accepted_terms_at!: string;
}
