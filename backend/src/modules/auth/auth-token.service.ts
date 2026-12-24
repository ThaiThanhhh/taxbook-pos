import {
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';

import {
  randomBytes,
  randomUUID,
  createHash,
} from 'node:crypto';

import { sign } from 'jsonwebtoken';

import type {
  AuthAccount,
} from './auth.repository';

import type {
  AuthSession,
} from './auth-session.repository';

export const ACCESS_TOKEN_TTL_SECONDS = 15 * 60;

export const REFRESH_TOKEN_TTL_SECONDS =
  30 * 24 * 60 * 60;

const REFRESH_BYTES = 32;

const REFRESH_PATTERN =
  /^[A-Za-z0-9_-]{43}$/;

export interface RefreshCredential {
  raw: string;
  digest: string;
}

export interface AccessCredential {
  value: string;
  expires_in: number;
}

type AccessIdentity = Pick<
  AuthAccount,
  'id' | 'household_id' | 'role'
>;

@Injectable()
export class AuthTokenService {
  private getJwtConfig() {
    const signingKey = process.env.JWT_SECRET;

    const issuer =
      process.env.JWT_ISSUER ?? 'taxbook-pos';

    const audience =
      process.env.JWT_AUDIENCE ?? 'taxbook-pos-api';

    if (
      !signingKey ||
      signingKey.length < 32
    ) {
      throw new Error(
        'JWT signing configuration is invalid',
      );
    }

    if (
      !issuer.trim() ||
      !audience.trim()
    ) {
      throw new Error(
        'JWT issuer or audience is invalid',
      );
    }

    return {
      signingKey,
      issuer,
      audience,
    };
  }

  hashRefreshCredential(
    raw: unknown,
  ): string | null {
    if (
      typeof raw !== 'string' ||
      !REFRESH_PATTERN.test(raw)
    ) {
      return null;
    }

    const decoded = Buffer.from(
      raw,
      'base64url',
    );

    if (
      decoded.length !== REFRESH_BYTES ||
      decoded.toString('base64url') !== raw
    ) {
      return null;
    }

    return createHash('sha256')
      .update(raw, 'utf8')
      .digest('hex');
  }

  createRefreshCredential(): RefreshCredential {
    const raw = randomBytes(
      REFRESH_BYTES,
    ).toString('base64url');

    const digest =
      this.hashRefreshCredential(raw);

    if (!digest) {
      throw new Error(
        'Failed to generate refresh credential',
      );
    }

    return { raw, digest };
  }

  issueAccessCredential(
    account: AccessIdentity,
    session: AuthSession,
  ): AccessCredential {
    if (
      !account.id ||
      !account.household_id.trim() ||
      account.household_id.length > 200 ||
      ![
        'OWNER',
        'STAFF',
        'ACCOUNTANT',
        'ADMIN',
      ].includes(account.role)
    ) {
      throw new UnauthorizedException(
        'Invalid account identity',
      );
    }

    if (
      session.account_id !== account.id ||
      session.consumed_at !== null ||
      session.revoked_at !== null
    ) {
      throw new UnauthorizedException(
        'Invalid authentication session',
      );
    }

    const remainingSeconds = Math.floor(
      (
        session.expires_at.getTime() -
        Date.now()
      ) / 1000,
    );

    if (
      !Number.isFinite(remainingSeconds) ||
      remainingSeconds <= 0
    ) {
      throw new UnauthorizedException(
        'Authentication session expired',
      );
    }

    const expiresIn = Math.min(
      ACCESS_TOKEN_TTL_SECONDS,
      remainingSeconds,
    );

    const config = this.getJwtConfig();

    const value = sign(
      {
        household_id: account.household_id,
        role: account.role,
        sid: session.id,
      },
      config.signingKey,
      {
        algorithm: 'HS256',
        issuer: config.issuer,
        audience: config.audience,
        subject: account.id,
        jwtid: randomUUID(),
        expiresIn,
      },
    );

    return {
      value,
      expires_in: expiresIn,
    };
  }
}