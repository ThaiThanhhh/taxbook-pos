import {
  Body,
  Controller,
  Header,
  HttpCode,
  HttpStatus,
  Post,
} from '@nestjs/common';

import {
  AuthService,
  type AuthTokenPair,
} from './auth.service';

import {
  LoginDto,
  RefreshTokenDto,
} from './dto/auth.dto';

import {
  VerifyFirebaseOtpDto,
} from './dto/firebase-otp.dto';

@Controller('auth')
export class AuthController {
  constructor(
    private readonly auth: AuthService,
  ) {}

  private mapTokenResponse(
    pair: AuthTokenPair,
  ) {
    const {
      accessValue: access_token,
      refreshValue: refresh_token,
      expiresIn: expires_in,
      householdId: household_id,
      role,
    } = pair;

    return {
      access_token,
      refresh_token,
      expires_in,
      household_id,
      role,
    };
  }

  @Post('login')
  @HttpCode(HttpStatus.OK)
  @Header('Cache-Control', 'no-store')
  async login(
    @Body() dto: LoginDto,
  ) {
    const challenge =
      await this.auth.login(dto);

    return {
      otp_required: true,

      challenge_id:
        challenge.challengeId,

      expires_at:
        challenge.expiresAt,

      expires_in:
        challenge.expiresIn,
    };
  }

  @Post('otp/verify')
  @HttpCode(HttpStatus.OK)
  @Header('Cache-Control', 'no-store')
  async verifyOtp(
    @Body() dto: VerifyFirebaseOtpDto,
  ) {
    const result =
      await this.auth.verifyFirebaseOtp(dto);

    return this.mapTokenResponse(result);
  }

  @Post('refresh')
  @HttpCode(HttpStatus.OK)
  @Header('Cache-Control', 'no-store')
  async refresh(
    @Body() dto: RefreshTokenDto,
  ) {
    const result =
      await this.auth.refresh(dto);

    return this.mapTokenResponse(result);
  }
}