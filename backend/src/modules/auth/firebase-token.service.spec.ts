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
  UnauthorizedException,
  ServiceUnavailableException,
} from '@nestjs/common';

import {
  FirebaseTokenService,
  type FirebaseClaims,
  type FirebaseChallenge,
} from './firebase-token.service';

describe('FirebaseTokenService', () => {
  const now = Date.parse(
    '2026-12-17T12:00:00.000Z',
  );

  const token = 'fake-firebase-token';

  const challenge: FirebaseChallenge = {
    phone: '0901234567',
    created_at: new Date(now - 30_000),
    expires_at: new Date(now + 270_000),
  };

  const validClaims: FirebaseClaims = {
    uid: 'firebase-test-user',
    phone_number: '+84901234567',
    auth_time: Math.floor(now / 1000) - 10,

    firebase: {
      sign_in_provider: 'phone',
    },
  };

  const verifyIdToken = jest.fn<
    (
      idTokenValue: string,
      checkRevoked: boolean,
    ) => Promise<FirebaseClaims>
  >();

  const service = new FirebaseTokenService({
    verifyIdToken,
  });

  beforeEach(() => {
    jest.spyOn(Date, 'now')
      .mockReturnValue(now);

    verifyIdToken.mockReset();

    verifyIdToken.mockResolvedValue(
      validClaims,
    );
  });

  afterEach(() => {
    jest.restoreAllMocks();
  });

  it('Chap nhan Firebase identity hop le', async () => {
    const result = await service.verify(
      token,
      challenge,
    );

    expect(result.uid)
      .toBe('firebase-test-user');

    expect(result.phone)
      .toBe('0901234567');

    expect(verifyIdToken)
      .toHaveBeenCalledWith(token, true);
  });

  it('Tu choi sai so dien thoai', async () => {
    verifyIdToken.mockResolvedValue({
      ...validClaims,
      phone_number: '+84999999999',
    });

    await expect(
      service.verify(token, challenge),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });

  it('Tu choi token khong co so dien thoai', async () => {
    verifyIdToken.mockResolvedValue({
      ...validClaims,
      phone_number: undefined,
    });

    await expect(
      service.verify(token, challenge),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });

  it('Tu choi dang nhap bang provider khac', async () => {
    verifyIdToken.mockResolvedValue({
      ...validClaims,
      firebase: {
        sign_in_provider: 'password',
      },
    });

    await expect(
      service.verify(token, challenge),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });

  it('Tu choi phien Firebase cu', async () => {
    verifyIdToken.mockResolvedValue({
      ...validClaims,
      auth_time: Math.floor(now / 1000) - 60,
    });

    await expect(
      service.verify(token, challenge),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });

  it('Tu choi auth_time cung giay tao challenge', async () => {
    verifyIdToken.mockResolvedValue({
      ...validClaims,
      auth_time: Math.floor(
        challenge.created_at.getTime() / 1000,
      ),
    });

    await expect(
      service.verify(token, challenge),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });

  it('Tu choi auth_time trong tuong lai', async () => {
    verifyIdToken.mockResolvedValue({
      ...validClaims,
      auth_time: Math.floor(now / 1000) + 60,
    });

    await expect(
      service.verify(token, challenge),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });

  it('Tu choi challenge het han', async () => {
    await expect(
      service.verify(token, {
        ...challenge,
        expires_at: new Date(now - 1000),
      }),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );

    expect(verifyIdToken)
      .not.toHaveBeenCalled();
  });

  it('Tu choi challenge dai hon 5 phut', async () => {
    await expect(
      service.verify(token, {
        ...challenge,
        expires_at: new Date(now + 600_000),
      }),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });

  it('Tu choi so dien thoai sai dinh dang', async () => {
    await expect(
      service.verify(token, {
        ...challenge,
        phone: '123456',
      }),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });

  it.each([
    'auth/invalid-id-token',
    'auth/id-token-expired',
    'auth/id-token-revoked',
    'auth/user-disabled',
  ])('Tu choi Firebase error: %s', async (code) => {
    verifyIdToken.mockRejectedValue({
      code,
    });

    await expect(
      service.verify(token, challenge),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });

  it('Tra 503 khi Firebase khong kha dung', async () => {
    verifyIdToken.mockRejectedValue(
      new Error('Network unavailable'),
    );

    await expect(
      service.verify(token, challenge),
    ).rejects.toBeInstanceOf(
      ServiceUnavailableException,
    );
  });

  it('Tu choi challenge het han trong luc verify', async () => {
    verifyIdToken.mockImplementation(
      async () => {
        jest.spyOn(Date, 'now')
          .mockReturnValue(now + 300_000);

        return validClaims;
      },
    );

    await expect(
      service.verify(token, challenge),
    ).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });
});