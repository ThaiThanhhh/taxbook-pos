import { jest } from '@jest/globals';
import { AuthController } from './auth.controller';
import type {
  AuthTokenPair,
  VerifiedLoginTokenPair,
} from './auth.service';

const tokenPair: AuthTokenPair = {
  accessValue: 'access-credential',
  refreshValue: 'refresh-credential',
  expiresIn: 900,
  accountId: 'account-1',
  householdId: 'household-1',
  role: 'STAFF',
};

const verifiedPair: VerifiedLoginTokenPair = {
  ...tokenPair,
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
      firebase_id_token: 'firebase-id-token',
    });

    expect(response).toEqual({
      access_token: verifiedPair.accessValue,
      refresh_token: verifiedPair.refreshValue,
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
      firebase_id_token: 'firebase-id-token',
    });
  });

  it('keeps refresh response token fields unchanged and does not add user data', async () => {
    const auth = {
      verifyFirebaseOtp: jest.fn(),
      login: jest.fn(),
      refresh: jest.fn().mockResolvedValue(tokenPair),
    } as never;
    const controller = new AuthController(auth);

    const response = await controller.refresh({
      refresh_token: 'refresh-credential',
    });

    expect(response).toEqual({
      access_token: tokenPair.accessValue,
      refresh_token: tokenPair.refreshValue,
      expires_in: tokenPair.expiresIn,
      household_id: tokenPair.householdId,
      role: tokenPair.role,
    });
    expect(response).not.toHaveProperty('user');
  });
});
