import { jest } from '@jest/globals';
import { AuthController } from './auth.controller';
import type {
  AuthTokenPair,
  VerifiedLoginTokenPair,
} from './auth.service';

const testProof = 'fake-firebase-proof';
const testPair: AuthTokenPair = {
  accessValue: 'fake-access-credential',
  refreshValue: 'fake-rotated-credential',
  expiresIn: 900,
  accountId: 'account-1',
  householdId: 'household-1',
  role: 'STAFF',
};

const verifiedPair: VerifiedLoginTokenPair = {
  ...testPair,
  user: {
    id: 'account-1',
    phone: '0901234567',
    full_name: 'Nguyen Van An',
    role: 'STAFF',
    householdSetupDone: true,
  },
};

describe('AuthController response contracts', () => {
  it('returns PostgreSQL-backed user identity only after OTP verification', async () => {
    const auth = {
      verifyFirebaseOtp: jest.fn().mockResolvedValue(verifiedPair),
      login: jest.fn(),
      refresh: jest.fn(),
    } as never;
    const controller = new AuthController(auth);

    const response = await controller.verifyOtp({
      challenge_id: 'challenge-1',
      firebase_id_token: testProof,
    });

    expect(response).toEqual({
      access_token: testPair.accessValue,
      refresh_token: testPair.refreshValue,
      expires_in: verifiedPair.expiresIn,
      household_id: verifiedPair.householdId,
      role: verifiedPair.role,
      user: {
        id: verifiedPair.user.id,
        phone: verifiedPair.user.phone,
        full_name: verifiedPair.user.full_name,
        role: verifiedPair.user.role,
        householdSetupDone: verifiedPair.user.householdSetupDone,
      },
    });
    expect(response.user).not.toHaveProperty('pin');
    expect(response.user).not.toHaveProperty('pin_hash');
    expect(auth.verifyFirebaseOtp).toHaveBeenCalledWith({
      challenge_id: 'challenge-1',
      firebase_id_token: testProof,
    });
  });

  it('keeps refresh response token fields unchanged and does not add user data', async () => {
    const auth = {
      verifyFirebaseOtp: jest.fn(),
      login: jest.fn(),
      refresh: jest.fn().mockResolvedValue(testPair),
    } as never;
    const controller = new AuthController(auth);

    const response = await controller.refresh({
      refresh_token: 'fake-original-credential',
    });

    expect(response).toEqual({
      access_token: testPair.accessValue,
      refresh_token: testPair.refreshValue,
      expires_in: testPair.expiresIn,
      household_id: testPair.householdId,
      role: testPair.role,
    });
    expect(response).not.toHaveProperty('user');
  });

  it('returns no content for logout without requiring an access token', async () => {
    const auth = {
      verifyFirebaseOtp: jest.fn(),
      login: jest.fn(),
      refresh: jest.fn(),
      logout: jest.fn().mockResolvedValue(undefined),
    } as never;
    const controller = new AuthController(auth);

    await expect(controller.logout({
      refresh_token: 'fake-refresh-credential',
    })).resolves.toBeUndefined();

    expect(auth.logout).toHaveBeenCalledWith({
      refresh_token: 'fake-refresh-credential',
    });
  });
});
