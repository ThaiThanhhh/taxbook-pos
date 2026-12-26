import {
  Injectable,
  UnauthorizedException,
  ServiceUnavailableException,
  UnprocessableEntityException,
} from '@nestjs/common';

import type {
  SqlClient,
} from '../../common/database';

import {
  AuthRepository,
  type AuthAccount,
  type AuthRole,
} from './auth.repository';

import {
  AuthChallengeRepository,
  OTP_CHALLENGE_TTL_SECONDS,
  type AuthOtpChallenge,
} from './auth-challenge.repository';

import {
  AuthSessionRepository,
  type AuthSession,
} from './auth-session.repository';

import {
  AuthTokenService,
  REFRESH_TOKEN_TTL_SECONDS,
} from './auth-token.service';

import { PinService } from './pin.service';

import {
  FirebaseTokenService,
} from './firebase-token.service';

import type {
  LoginDto,
  LogoutDto,
  RefreshTokenDto,
} from './dto/auth.dto';

import type {
  VerifyFirebaseOtpDto,
} from './dto/firebase-otp.dto';

// Dummy hash ensures that unknown accounts still
// undergo an expensive PIN verification operation.
const DUMMY_PIN_HASH =
  'scrypt-v1$' +
  '0'.repeat(32) +
  '$' +
  '0'.repeat(64);

export interface LoginChallenge {
  challengeId: string;
  expiresAt: string;
  expiresIn: number;
}

export interface AuthTokenPair {
  accessValue: string;
  refreshValue: string;
  expiresIn: number;
  accountId: string;
  householdId: string;
  role: AuthRole;
}

export interface VerifiedLoginTokenPair extends AuthTokenPair {
  user: AuthUserResponse;
}

export interface AuthUserResponse {
  id: string;
  phone: string;
  full_name: string;
  role: AuthRole;
  householdSetupDone: boolean;
}

interface OtpContext {
  account: AuthAccount;
  challenge: AuthOtpChallenge;
}

@Injectable()
export class AuthService {
  constructor(
    private readonly accounts: AuthRepository,
    private readonly challenges: AuthChallengeRepository,
    private readonly sessions: AuthSessionRepository,
    private readonly pins: PinService,
    private readonly firebase: FirebaseTokenService,
    private readonly credentials: AuthTokenService,
  ) {}

  private getPepper(): string {
    const pepper = process.env.AUTH_PIN_PEPPER;

    if (
      !pepper ||
      !/^[0-9a-f]{64}$/i.test(pepper)
    ) {
      throw new ServiceUnavailableException(
        'Authentication unavailable',
      );
    }

    return pepper;
  }

  private rejectLogin(): never {
    throw new UnauthorizedException(
      'Invalid phone or PIN',
    );
  }

  private rejectOtp(): never {
    throw new UnauthorizedException(
      'Invalid or expired OTP verification',
    );
  }

  private rejectRefresh(): never {
    throw new UnauthorizedException(
      'Invalid or expired authentication session',
    );
  }

  private issuePair(
    account: AuthAccount,
    session: AuthSession,
    refreshRaw: string,
  ): AuthTokenPair {
    const access =
      this.credentials.issueAccessCredential(
        account,
        session,
      );

    return {
      accessValue: access.value,
      refreshValue: refreshRaw,
      expiresIn: access.expires_in,
      accountId: account.id,
      householdId: account.household_id,
      role: account.role,
    };
  }

  private createVerifiedUser(
    account: AuthAccount,
  ): AuthUserResponse {
    if (
      typeof account.full_name !== 'string' ||
      typeof account.household_setup_done !== 'boolean'
    ) {
      throw new ServiceUnavailableException(
        'Authentication unavailable: required user profile is unavailable',
      );
    }

    return {
      id: account.id,
      phone: account.phone,
      full_name: account.full_name,
      role: account.role,
      householdSetupDone: account.household_setup_done,
    };
  }

  // STEP 1: Verify phone and PIN.
  // Never issue a session before Firebase OTP verification.

  async login(
    dto: LoginDto,
  ): Promise<LoginChallenge> {
    const pepper = this.getPepper();

    if (
      dto.device_id !== undefined &&
      (
        typeof dto.device_id !== 'string' ||
        !dto.device_id.trim() ||
        dto.device_id.length > 200
      )
    ) {
      throw new UnprocessableEntityException(
        'Invalid device identification',
      );
    }

    const result =
      await this.accounts.withTransaction(
        async (tx) => {
          const account =
            await this.accounts.lockAccountByPhone(
              tx,
              dto.phone,
            );

          if (!account) {
            await this.pins.verifyPin(
              dto.pin,
              DUMMY_PIN_HASH,
              pepper,
            );

            return null;
          }

          const databaseTime =
            await this.accounts.getDatabaseTime(tx);

          if (
            !account.is_active ||
            this.accounts.isAccountLocked(
              account,
              databaseTime,
            )
          ) {
            await this.pins.verifyPin(
              dto.pin,
              DUMMY_PIN_HASH,
              pepper,
            );

            return null;
          }

          const valid =
            await this.pins.verifyPin(
              dto.pin,
              account.pin_hash,
              pepper,
            );

          if (!valid) {
            // Return normally so the failed attempt
            // and possible account lock are committed.
            await this.accounts.recordFailedLogin(
              tx,
              account.id,
            );

            return null;
          }

          const reset =
            await this.accounts.resetFailedLogin(
              tx,
              account.id,
            );

          if (!reset) {
            return null;
          }

          const challenge =
            await this.challenges.createChallenge(
              tx,
              account.id,
              dto.device_id,
            );

          if (!challenge) {
            throw new ServiceUnavailableException(
              'Authentication unavailable',
            );
          }

          return {
            challengeId: challenge.id,

            expiresAt:
              challenge.expires_at.toISOString(),

            expiresIn:
              OTP_CHALLENGE_TTL_SECONDS,
          };
        },
      );

    // Throw only after the transaction has committed.
    if (!result) {
      return this.rejectLogin();
    }

    return result;
  }

  // Lock order: account first, challenge second.

  private async loadOtpContext(
    client: SqlClient,
    challengeId: string,
  ): Promise<OtpContext | null> {
    const accountId =
      await this.challenges.findAccountIdByChallengeId(
        client,
        challengeId,
      );

    if (!accountId) {
      return null;
    }

    const account =
      await this.accounts.lockAccountById(
        client,
        accountId,
      );

    if (!account || !account.is_active) {
      return null;
    }

    const challenge =
      await this.challenges.lockChallengeById(
        client,
        accountId,
        challengeId,
      );

    if (!challenge) {
      return null;
    }

    const databaseTime =
      await this.accounts.getDatabaseTime(client);

    if (
      this.accounts.isAccountLocked(
        account,
        databaseTime,
      ) ||
      !this.challenges.isChallengeUsable(
        challenge,
        databaseTime,
      )
    ) {
      return null;
    }

    return { account, challenge };
  }

  // STEP 2: Verify Firebase proof.
  // Do not hold database locks during Firebase network calls.

  async verifyFirebaseOtp(
    dto: VerifyFirebaseOtpDto,
  ): Promise<VerifiedLoginTokenPair> {
    const snapshot =
      await this.accounts.withTransaction(
        async (tx) => {
          const context =
            await this.loadOtpContext(
              tx,
              dto.challenge_id,
            );

          if (!context) {
            return null;
          }

          return {
            accountId: context.account.id,
            phone: context.account.phone,

            createdAt:
              context.challenge.created_at,

            expiresAt:
              context.challenge.expires_at,
          };
        },
      );

    if (!snapshot) {
      return this.rejectOtp();
    }

    // Verify against the Firebase project and
    // the phone number obtained from PostgreSQL.
    const identity =
      await this.firebase.verify(
        dto.firebase_id_token,
        {
          phone: snapshot.phone,

          created_at: snapshot.createdAt,

          expires_at: snapshot.expiresAt,
        },
      );

    const refresh =
      this.credentials.createRefreshCredential();

    const result =
      await this.accounts.withTransaction(
        async (tx) => {
          // Reload and lock after the network call.
          // Prevent concurrent reuse or account changes.
          const context =
            await this.loadOtpContext(
              tx,
              dto.challenge_id,
            );

          if (!context) {
            return null;
          }

          const { account, challenge } = context;

          if (
            account.id !== snapshot.accountId ||
            account.phone !== snapshot.phone ||
            account.phone !== identity.phone ||

            challenge.created_at.getTime() !==
              snapshot.createdAt.getTime() ||

            challenge.expires_at.getTime() !==
              snapshot.expiresAt.getTime()
          ) {
            return null;
          }

          // Profile data is mandatory only for the OTP login response.
          // Validate it before consuming the challenge or creating a session
          // so a missing household profile rolls the transaction back.
          const user = this.createVerifiedUser(account);

          const consumed =
            await this.challenges.consumeChallenge(
              tx,
              account.id,
              challenge.id,
              identity.authenticated_at,
            );

          if (!consumed) {
            return null;
          }

          const session =
            await this.sessions.createSession(
              tx,
              account.id,
              refresh.digest,
              REFRESH_TOKEN_TTL_SECONDS,
              challenge.device_id ?? undefined,
            );

          if (!session) {
            // Throw to roll back consuming the challenge.
            throw new ServiceUnavailableException(
              'Authentication unavailable',
            );
          }

          return {
            ...this.issuePair(
              account,
              session,
              refresh.raw,
            ),
            user,
          };
        },
      );

    if (!result) {
      return this.rejectOtp();
    }

    return result;
  }

  // STEP 3: Refresh the existing authentication session.

  async refresh(
    dto: RefreshTokenDto,
  ): Promise<AuthTokenPair> {
    const currentHash =
      this.credentials.hashRefreshCredential(
        dto.refresh_token,
      );

    if (!currentHash) {
      return this.rejectRefresh();
    }

    const replacement =
      this.credentials.createRefreshCredential();

    const result =
      await this.accounts.withTransaction(
        async (tx) => {
          const rotation =
            await this.sessions.rotateSession(
              tx,
              currentHash,
              replacement.digest,
            );

          if (rotation.status !== 'ROTATED') {
            // INVALID and REUSE_DETECTED return normally.
            // Replay revocation must survive COMMIT.
            return null;
          }

          const account =
            await this.accounts.lockAccountById(
              tx,
              rotation.session.account_id,
            );

          const databaseTime =
            await this.accounts.getDatabaseTime(tx);

          if (
            !account ||
            !account.is_active ||
            this.accounts.isAccountLocked(
              account,
              databaseTime,
            )
          ) {
            // Roll back rotation if the account
            // can no longer receive a session.
            return this.rejectRefresh();
          }

          return this.issuePair(
            account,
            rotation.session,
            replacement.raw,
          );
        },
      );

    // Reject after committing any replay revocation.
    if (!result) {
      return this.rejectRefresh();
    }

    return result;
  }

  async logout(
    dto: LogoutDto,
  ): Promise<void> {
    const refreshHash =
      this.credentials.hashRefreshCredential(
        dto.refresh_token,
      );

    // Logout is idempotent and deliberately does not reveal token state.
    if (!refreshHash) {
      return;
    }

    await this.accounts.withTransaction(
      async (tx) => {
        await this.sessions.revokeFamilyByRefreshHash(
          tx,
          refreshHash,
        );
      },
    );
  }
}
