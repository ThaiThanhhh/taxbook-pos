import {
  Body,
  Controller,
  Header,
  HttpCode,
  HttpException,
  HttpStatus,
  Post,
  Res,
} from '@nestjs/common';

import type { Response } from 'express';

import {
  AuthRegistrationService,
} from './auth-registration.service';

import {
  StartRegistrationDto,
  RegisterDto,
} from './dto/registration.dto';

@Controller('auth')
export class AuthRegistrationController {
  constructor(
    private readonly registration: AuthRegistrationService,
  ) {}

  @Post('register/start')
  @HttpCode(HttpStatus.OK)
  @Header('Cache-Control', 'no-store')
  async start(
    @Body() dto: StartRegistrationDto,
    @Res({ passthrough: true }) response: Response,
  ) {
    try {
      const challenge = await this.registration.start(dto);

      return {
        otp_required: true,
        challenge_id: challenge.challengeId,
        expires_at: challenge.expiresAt,
        expires_in: challenge.expiresIn,
        resend_after_seconds: challenge.resendAfter,
      };
    } catch (error: unknown) {
      if (
        error instanceof HttpException &&
        error.getStatus() === HttpStatus.TOO_MANY_REQUESTS
      ) {
        const body = error.getResponse();

        if (
          typeof body === 'object' &&
          body !== null &&
          'retry_after_seconds' in body
        ) {
          const seconds = body.retry_after_seconds;

          if (
            typeof seconds === 'number' &&
            Number.isSafeInteger(seconds) &&
            seconds > 0
          ) {
            response.setHeader('Retry-After', String(seconds));
          }
        }
      }

      throw error;
    }
  }

  @Post('register')
  @HttpCode(HttpStatus.CREATED)
  @Header('Cache-Control', 'no-store')
  async register(
    @Body() dto: RegisterDto,
  ) {
    const result = await this.registration.register(dto);

    const {
      accessValue: access_token,
      refreshValue: refresh_token,
    } = result;

    return {
      access_token,
      refresh_token,
      expires_in: result.expiresIn,
      account_id: result.accountId,
      household_id: result.householdId,
      role: result.role,
      onboarding_required: true,
    };
  }
}
