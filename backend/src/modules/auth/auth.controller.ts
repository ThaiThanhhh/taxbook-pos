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
  type VerifiedLoginTokenPair,
} from './auth.service';

import {
  LoginDto,
  LogoutDto,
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
    pair: AuthTokenPair | VerifiedLoginTokenPair,
    includeUser = false,
  ) {
    const {
      accessValue: access_token,
      refreshValue: refresh_token,
      expiresIn: expires_in,
      householdId: household_id,
      role,
    } = pair;

    const response = {
      access_token,
      refresh_token,
      expires_in,
      household_id,
      role,
    };

    if (!includeUser) {
      return response;
    }

    if (!('user' in pair)) {
      throw new Error('Verified login user data is unavailable');
    }

    return { ...response, user: pair.user };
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

    return this.mapTokenResponse(result, true);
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

  @Post('logout')
  @HttpCode(HttpStatus.NO_CONTENT)
  @Header('Cache-Control', 'no-store')
  async logout(
    @Body() dto: LogoutDto,
  ): Promise<void> {
    await this.auth.logout(dto);
  }
}
