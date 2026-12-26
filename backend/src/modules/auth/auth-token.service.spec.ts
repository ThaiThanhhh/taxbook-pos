import 'reflect-metadata';

import {
  describe,
  expect,
  it,
  jest,
  beforeEach,
  afterEach,
} from '@jest/globals';

import {
  createHash,
} from 'node:crypto';

import {
  verify,
  decode,
  type JwtPayload,
} from 'jsonwebtoken';

import {
  UnauthorizedException,
} from '@nestjs/common';

import {
  AuthTokenService,
  ACCESS_TOKEN_TTL_SECONDS,
  REFRESH_TOKEN_TTL_SECONDS,
} from './auth-token.service';

import type {
  AuthSession,
} from './auth-session.repository';

import type {
  AuthRole,
} from './auth.repository';

describe('AuthTokenService', () => {
  const service = new AuthTokenService();

  const now = Date.parse(
    '2026-12-19T08:00:00.000Z',
  );

  const signingKey =
    'test-auth-jwt-signing-key-not-for-production';

  const issuer = 'taxbook-pos-test';
  const audience = 'taxbook-pos-api-test';

  const account = {
    id: '550e8400-e29b-41d4-a716-446655440000',
    household_id: 'test-household',
    role: 'OWNER' as const,
  };

  const session: AuthSession = {
    id: '550e8400-e29b-41d4-a716-446655440001',
    account_id: account.id,

    family_id:
      '550e8400-e29b-41d4-a716-446655440002',

    device_id: 'test-device',

    created_at: new Date(now),

    expires_at: new Date(
      now + REFRESH_TOKEN_TTL_SECONDS * 1000,
    ),

    consumed_at: null,
    revoked_at: null,
  };

  const keys = [
    'JWT_SECRET',
    'JWT_ISSUER',
    'JWT_AUDIENCE',
  ] as const;

  let previousEnv: Partial<
    Record<(typeof keys)[number], string>
  >;

  beforeEach(() => {
    previousEnv = {};

    for (const key of keys) {
      previousEnv[key] = process.env[key];
    }

    process.env.JWT_SECRET = signingKey;
    process.env.JWT_ISSUER = issuer;
    process.env.JWT_AUDIENCE = audience;

    jest.spyOn(Date, 'now').mockReturnValue(now);
  });

  afterEach(() => {
    for (const key of keys) {
      const previous = previousEnv[key];

      if (previous === undefined) {
        delete process.env[key];
      } else {
        process.env[key] = previous;
      }
    }

    jest.restoreAllMocks();
  });

  function verifyAccess(value: string) {
    return verify(
      value,
      signingKey,
      {
        algorithms: ['HS256'],
        issuer,
        audience,

        clockTimestamp:
          Math.floor(now / 1000),
      },
    ) as JwtPayload;
  }

  it('01 - Uses configured lifetimes', () => {
    expect(ACCESS_TOKEN_TTL_SECONDS)
      .toBe(900);

    expect(REFRESH_TOKEN_TTL_SECONDS)
      .toBe(2592000);
  });

  it('02 - Generates refresh credential and SHA-256 hash', () => {
    const credential =
      service.createRefreshCredential();

    expect(credential.raw)
      .toMatch(/^[A-Za-z0-9_-]{43}$/);

    expect(credential.digest)
      .toMatch(/^[0-9a-f]{64}$/);

    const expected = createHash('sha256')
      .update(credential.raw, 'utf8')
      .digest('hex');

    expect(credential.digest)
      .toBe(expected);

    expect(
      service.hashRefreshCredential(
        credential.raw,
      ),
    ).toBe(expected);

    expect(credential.digest)
      .not.toBe(credential.raw);
  });

  it('03 - Generates unique refresh credentials', () => {
    const values = new Set<string>();
    const digests = new Set<string>();

    for (let i = 0; i < 100; i++) {
      const credential =
        service.createRefreshCredential();

      values.add(credential.raw);
      digests.add(credential.digest);
    }

    expect(values.size).toBe(100);
    expect(digests.size).toBe(100);
  });

  it('04 - Rejects malformed refresh credentials', () => {
    const invalidValues = [
      null,
      undefined,
      123,
      '',
      ' ',
      'demo-malformed',
      'a'.repeat(42),
      'a'.repeat(44),
      '+'.repeat(43),
    ];

    for (const value of invalidValues) {
      expect(
        service.hashRefreshCredential(value),
      ).toBeNull();
    }
  });

  it('05 - Rejects non-canonical base64url', () => {
    const canonical =
      Buffer.alloc(32).toString('base64url');

    const nonCanonical =
      canonical.slice(0, -1) + 'B';

    expect(
      service.hashRefreshCredential(canonical),
    ).not.toBeNull();

    expect(
      service.hashRefreshCredential(nonCanonical),
    ).toBeNull();
  });

  it('06 - Signs valid JWT claims without sensitive data', () => {
    const access =
      service.issueAccessCredential(
        account,
        session,
      );

    const claims = verifyAccess(access.value);

    expect(access.expires_in).toBe(900);

    expect(claims).toMatchObject({
      sub: account.id,
      household_id: account.household_id,
      role: account.role,
      sid: session.id,
      iss: issuer,
      aud: audience,
    });

    expect(claims.jti)
      .toEqual(expect.any(String));

    expect(claims.exp! - claims.iat!)
      .toBe(900);

    expect(
      decode(access.value, { complete: true })
        ?.header.alg,
    ).toBe('HS256');

    expect(claims).not.toHaveProperty('pin');
    expect(claims).not.toHaveProperty('pin_hash');
    expect(claims).not.toHaveProperty('phone');
    expect(claims).not.toHaveProperty('refresh_token');
    expect(claims).not.toHaveProperty('refresh_token_hash');
  });

  it('07 - Uses default issuer and audience', () => {
    delete process.env.JWT_ISSUER;
    delete process.env.JWT_AUDIENCE;

    const access =
      service.issueAccessCredential(
        account,
        session,
      );

    const claims = verify(
      access.value,
      signingKey,
      {
        algorithms: ['HS256'],

        issuer: 'taxbook-pos',
        audience: 'taxbook-pos-api',

        clockTimestamp:
          Math.floor(now / 1000),
      },
    ) as JwtPayload;

    expect(claims.iss).toBe('taxbook-pos');

    expect(claims.aud)
      .toBe('taxbook-pos-api');
  });

  it('08 - Rejects missing or short signing key', () => {
    delete process.env.JWT_SECRET;

    expect(() => {
      service.issueAccessCredential(
        account,
        session,
      );
    }).toThrow();

    process.env.JWT_SECRET = 'short';

    expect(() => {
      service.issueAccessCredential(
        account,
        session,
      );
    }).toThrow();
  });

  it('09 - Rejects invalid issuer or audience', () => {
    process.env.JWT_ISSUER = ' ';

    expect(() => {
      service.issueAccessCredential(
        account,
        session,
      );
    }).toThrow();

    process.env.JWT_ISSUER = issuer;
    process.env.JWT_AUDIENCE = ' ';

    expect(() => {
      service.issueAccessCredential(
        account,
        session,
      );
    }).toThrow();
  });

  it('10 - Rejects session belonging to another account', () => {
    expect(() => {
      service.issueAccessCredential(
        account,
        {
          ...session,
          account_id: 'another-account',
        },
      );
    }).toThrow(UnauthorizedException);
  });

  it('11 - Rejects consumed and revoked sessions', () => {
    expect(() => {
      service.issueAccessCredential(
        account,
        {
          ...session,
          consumed_at: new Date(now),
        },
      );
    }).toThrow(UnauthorizedException);

    expect(() => {
      service.issueAccessCredential(
        account,
        {
          ...session,
          revoked_at: new Date(now),
        },
      );
    }).toThrow(UnauthorizedException);
  });

  it('12 - Rejects expired or invalid session expiration', () => {
    for (const expiresAt of [
      new Date(now),
      new Date(now - 1000),
      new Date(Number.NaN),
    ]) {
      expect(() => {
        service.issueAccessCredential(
          account,
          {
            ...session,
            expires_at: expiresAt,
          },
        );
      }).toThrow(UnauthorizedException);
    }
  });

  it('13 - Does not extend JWT past session expiration', () => {
    const access =
      service.issueAccessCredential(
        account,
        {
          ...session,
          expires_at: new Date(now + 75000),
        },
      );

    expect(access.expires_in).toBe(75);

    const claims = verifyAccess(access.value);

    expect(claims.exp! - claims.iat!)
      .toBe(75);
  });

  it('14 - Generates unique JWT identifiers', () => {
    const first =
      service.issueAccessCredential(
        account,
        session,
      );

    const second =
      service.issueAccessCredential(
        account,
        session,
      );

    expect(first.value)
      .not.toBe(second.value);

    expect(verifyAccess(first.value).jti)
      .not.toBe(
        verifyAccess(second.value).jti,
      );
  });

  it('15 - Rejects invalid account identity', () => {
    const invalidAccounts = [
      { ...account, id: '' },
      { ...account, household_id: ' ' },

      {
        ...account,
        household_id: 'x'.repeat(201),
      },

      {
        ...account,
        role: 'INVALID' as AuthRole,
      },
    ];

    for (const invalidAccount of invalidAccounts) {
      expect(() => {
        service.issueAccessCredential(
          invalidAccount,
          session,
        );
      }).toThrow(UnauthorizedException);
    }
  });

  it('16 - Rejects invalid JWT verification parameters', () => {
    const access =
      service.issueAccessCredential(
        account,
        session,
      );

    const options = {
      algorithms: ['HS256'] as ['HS256'],
      issuer,
      audience,

      clockTimestamp:
        Math.floor(now / 1000),
    };

    expect(() => {
      verify(
        access.value,
        'test-wrong-signing-key',
        options,
      );
    }).toThrow();

    expect(() => {
      verify(
        access.value,
        signingKey,
        {
          ...options,
          issuer: 'wrong-issuer',
        },
      );
    }).toThrow();

    expect(() => {
      verify(
        access.value,
        signingKey,
        {
          ...options,
          audience: 'wrong-audience',
        },
      );
    }).toThrow();

    expect(() => {
      verify(
        access.value,
        signingKey,
        {
          ...options,
          clockTimestamp:
            options.clockTimestamp + 900,
        },
      );
    }).toThrow();
  });
});