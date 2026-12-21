import {
  Injectable,
  UnauthorizedException,
  ConflictException,
  ServiceUnavailableException,
  UnprocessableEntityException,
  HttpException,
  HttpStatus,
} from '@nestjs/common';

import { AuthRepository } from './auth.repository';

import {
  AuthRegistrationRepository,
  REGISTRATION_CHALLENGE_TTL_SECONDS,
  REGISTRATION_RESEND_SECONDS,
} from './auth-registration.repository';

import { AuthSessionRepository } from './auth-session.repository';

import {
  AuthTokenService,
  REFRESH_TOKEN_TTL_SECONDS,
} from './auth-token.service';

import { FirebaseTokenService } from './firebase-token.service';
import { PinService } from './pin.service';

import type { AuthTokenPair } from './auth.service';

import type {
  StartRegistrationDto,
  RegisterDto,
} from './dto/registration.dto';

export interface RegistrationChallengeResponse {
  challengeId: string;
  expiresAt: string;
  expiresIn: number;
  resendAfter: number;
}

@Injectable()
export class AuthRegistrationService {
  constructor(
    private readonly accounts: AuthRepository,
    private readonly registrations: AuthRegistrationRepository,
    private readonly sessions: AuthSessionRepository,
    private readonly pins: PinService,
    private readonly firebase: FirebaseTokenService,
    private readonly credentials: AuthTokenService,
  ) {}

  private reject(): never {
    throw new UnauthorizedException(
      'Invalid or expired registration verification',
    );
  }

  private unavailable(): never {
    throw new ServiceUnavailableException(
      'Registration temporarily unavailable',
    );
  }

  private getPepper(): string {
    const pepper = process.env.AUTH_PIN_PEPPER;

    if (!pepper || !/^[0-9a-f]{64}$/i.test(pepper)) {
      return this.unavailable();
    }

    return pepper;
  }

  async start(
    dto: StartRegistrationDto,
  ): Promise<RegistrationChallengeResponse> {
    const result = await this.accounts.withTransaction(
      async (tx) =>
        this.registrations.createChallenge(
          tx,
          dto.phone,
          dto.device_id,
        ),
    );

    if (result.status === 'RATE_LIMITED') {
      throw new HttpException(
        {
          code: 'RATE_LIMITED',
          message: 'Too many registration requests',
          retry_after_seconds: result.retryAfterSeconds,
        },
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }

    return {
      challengeId: result.challenge.id,
      expiresAt: result.challenge.expires_at.toISOString(),
      expiresIn: REGISTRATION_CHALLENGE_TTL_SECONDS,
      resendAfter: REGISTRATION_RESEND_SECONDS,
    };
  }

  async register(
    dto: RegisterDto,
  ): Promise<AuthTokenPair> {
    const acceptedAt = Date.parse(dto.accepted_terms_at);

    if (!Number.isFinite(acceptedAt)) {
      throw new UnprocessableEntityException(
        'Invalid terms acceptance timestamp',
      );
    }

    const snapshot = await this.accounts.withTransaction(
      async (tx) => {
        const challenge =
          await this.registrations.findChallenge(
            tx,
            dto.challenge_id,
            dto.phone,
          );

        const now = await this.accounts.getDatabaseTime(tx);

        if (
          !challenge ||
          !this.registrations.isChallengeUsable(challenge, now)
        ) {
          return this.reject();
        }

        if (acceptedAt > now.getTime()) {
          throw new UnprocessableEntityException(
            'Terms acceptance timestamp cannot be in the future',
          );
        }

        return challenge;
      },
    );

    // Verify Firebase outside the database transaction.

    const identity = await this.firebase.verify(
      dto.firebase_id_token,
      {
        phone: snapshot.phone,
        created_at: snapshot.created_at,
        expires_at: snapshot.expires_at,
      },
    );

    if (identity.phone !== snapshot.phone) {
      return this.reject();
    }

    const pinHash = await this.pins.hashPin(
      dto.pin,
      this.getPepper(),
    );

    const refresh =
      this.credentials.createRefreshCredential();

    return this.accounts.withTransaction(async (tx) => {
      // Lock and recheck after Firebase verification.

      const challenge =
        await this.registrations.lockChallenge(
          tx,
          dto.challenge_id,
          dto.phone,
        );

      const now = await this.accounts.getDatabaseTime(tx);

      if (
        !challenge ||
        !this.registrations.isChallengeUsable(challenge, now) ||
        challenge.phone !== identity.phone ||
        challenge.created_at.getTime() !==
          snapshot.created_at.getTime() ||
        challenge.expires_at.getTime() !==
          snapshot.expires_at.getTime()
      ) {
        return this.reject();
      }

      const consumed =
        await this.registrations.consumeChallenge(
          tx,
          challenge.id,
          challenge.phone,
          identity.authenticated_at,
        );

      if (!consumed) {
        return this.reject();
      }

      const account =
        await this.registrations.createOwnerAndHousehold(
          tx,
          {
            phone: challenge.phone,
            fullName: dto.full_name,
            pinHash,
            taxCode: dto.tax_code,
          },
        );

      if (!account) {
        throw new ConflictException(
          'Registration unavailable for this phone',
        );
      }

      const session = await this.sessions.createSession(
        tx,
        account.id,
        refresh.digest,
        REFRESH_TOKEN_TTL_SECONDS,
        challenge.device_id ?? undefined,
      );

      if (!session) {
        return this.unavailable();
      }

      await this.registrations.revokePendingChallenges(
        tx,
        challenge.phone,
      );

      const access =
        this.credentials.issueAccessCredential(
          account,
          session,
        );

      return {
        accessValue: access.value,
        refreshValue: refresh.raw,
        expiresIn: access.expires_in,
        accountId: account.id,
        householdId: account.household_id,
        role: account.role,
      };
    });
  }
}
