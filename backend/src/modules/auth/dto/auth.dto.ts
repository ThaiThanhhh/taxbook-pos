import {
  IsString,
  IsNotEmpty,
  Matches,
  MaxLength,
  ValidateIf,
} from 'class-validator';

export class LoginDto {
  @IsString()
  @Matches(/^0[0-9]{9}$/)
  phone!: string;

  @IsString()
  @Matches(/^[0-9]{6}$/)
  pin!: string;

  @ValidateIf((_object, value) => value !== undefined)
  @IsString()
  @IsNotEmpty()
  @MaxLength(200)
  device_id?: string;
}

export class RefreshTokenDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(4096)
  refresh_token!: string;
}

export class LogoutDto extends RefreshTokenDto {}
