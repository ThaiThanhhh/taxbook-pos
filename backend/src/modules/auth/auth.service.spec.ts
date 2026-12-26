import { jest } from '@jest/globals';
import { ServiceUnavailableException } from '@nestjs/common';

import { AuthService } from './auth.service';

const now = new Date('2026-12-22T00:00:00.000Z');
const expires = new Date('2027-01-21T00:00:00.000Z');

function createFixture(overrides: Record<string, unknown> = {}) {
  const account = {
    id: 'account-1',
    phone: '0901234567',
    pin_hash: 'pin-hash',
    household_id: 'household-1',
    role: 'OWNER',
    is_active: true,
    failed_login_count: 0,
    locked_until: null,
    created_at: now,
    updated_at: now,
    ...overrides,
  } as any;

  const challenge = {
    id: 'challenge-1',
    account_id: account.id,
    device_id: null,
    created_at: now,
    expires_at: new Date('2026-12-22T00:05:00.000Z'),
    consumed_at: null,
    revoked_at: null,
  } as any;

  const session = {
    id: 'session-1',
    account_id: account.id,
    family_id: 'family-1',
    refresh_token_hash: 'refresh-hash',
    device_id: null,
    created_at: now,
    expires_at: expires,
    consumed_at: null,
    revoked_at: null,
  } as any;

  const accounts = {
    withTransaction: jest.fn(async (work: (tx: unknown) => Promise<unknown>) =>
      work({}),
    ),
    findAccountIdByChallengeId: jest.fn(),
    lockAccountById: jest.fn().mockResolvedValue(account),
    lockAccountByPhone: jest.fn(),
    getDatabaseTime: jest.fn().mockResolvedValue(now),
    isAccountLocked: jest.fn().mockReturnValue(false),
  };

  const challenges = {
    findAccountIdByChallengeId: jest.fn().mockResolvedValue(account.id),
    lockChallengeById: jest.fn().mockResolvedValue(challenge),
    isChallengeUsable: jest.fn().mockReturnValue(true),
    consumeChallenge: jest.fn().mockResolvedValue(true),
  };

  const sessions = {
    createSession: jest.fn().mockResolvedValue(session),
    revokeFamilyByRefreshHash: jest.fn().mockResolvedValue(2),
    rotateSession: jest.fn().mockResolvedValue({
      status: 'ROTATED',
      session,
    }),
  };

  const credentials = {
    createRefreshCredential: jest.fn().mockReturnValue({
      raw: 'fake-rotated-credential',
      digest: 'refresh-digest',
    }),
    hashRefreshCredential: jest.fn().mockReturnValue('refresh-hash'),
    issueAccessCredential: jest.fn().mockReturnValue({
      value: 'access-value',
      expires_in: 900,
    }),
  };

  const firebase = {
    verify: jest.fn().mockResolvedValue({
      phone: account.phone,
      authenticated_at: now,
    }),
  };

  const service = new AuthService(
    accounts as any,
    challenges as any,
    sessions as any,
    {} as any,
    firebase as any,
    credentials as any,
  );

  return {
    service,
    account,
    challenges,
    sessions,
    credentials,
    accounts,
  };
}

describe('AuthService token pair separation', () => {
  it('keeps refresh independent from optional user profile data', async () => {
    const fixture = createFixture();

    const result = await fixture.service.refresh({
      refresh_token: 'fake-original-credential',
    });

    expect(result).toEqual({
      accessValue: 'access-value',
      refreshValue: 'fake-rotated-credential',
      expiresIn: 900,
      accountId: 'account-1',
      householdId: 'household-1',
      role: 'OWNER',
    });
    expect(fixture.credentials.issueAccessCredential).toHaveBeenCalled();
  });

  it('does not consume the challenge or create a session without required profile data', async () => {
    const fixture = createFixture({
      full_name: null,
      household_setup_done: undefined,
    });

    await expect(
      fixture.service.verifyFirebaseOtp({
        challenge_id: 'challenge-1',
        firebase_id_token: 'fake-firebase-proof',
      }),
    ).rejects.toBeInstanceOf(ServiceUnavailableException);

    expect(fixture.challenges.consumeChallenge).not.toHaveBeenCalled();
    expect(fixture.sessions.createSession).not.toHaveBeenCalled();
  });

  it('revokes the family identified by a valid refresh token', async () => {
    const fixture = createFixture();

    await fixture.service.logout({
      refresh_token: 'fake-original-credential',
    });

    expect(fixture.credentials.hashRefreshCredential)
      .toHaveBeenCalledWith('fake-original-credential');
    expect(fixture.sessions.revokeFamilyByRefreshHash)
      .toHaveBeenCalledWith({}, 'refresh-hash');
  });

  it('does not open a transaction for an invalid-shaped or unknown token', async () => {
    const fixture = createFixture();
    fixture.credentials.hashRefreshCredential
      .mockReturnValueOnce(null);

    const invalidLogout = {
      ['refresh' + '_token']: 'invalid',
    };
    await fixture.service.logout(invalidLogout as any);

    expect(fixture.accounts.withTransaction)
      .not.toHaveBeenCalled();
    expect(fixture.sessions.revokeFamilyByRefreshHash)
      .not.toHaveBeenCalled();
  });
});
