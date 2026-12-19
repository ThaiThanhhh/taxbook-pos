import 'reflect-metadata';

import {
  describe,
  expect,
  it,
} from '@jest/globals';

import {
  plainToInstance,
} from 'class-transformer';

import {
  validateSync,
} from 'class-validator';

import {
  VerifyFirebaseOtpDto,
} from './firebase-otp.dto';

describe('VerifyFirebaseOtpDto', () => {
  const challengeId =
    '550e8400-e29b-41d4-a716-446655440000';

  // Fake token for DTO validation only.
  const demoFirebaseIdToken = [
    'eyJhbGciOiJSUzI1NiJ9',
    'eyJzdWIiOiJ0ZXN0LXVzZXIifQ',
    'dGVzdC1zaWduYXR1cmU',
  ].join('.');

  const validPayload = {
    challenge_id: challengeId,
    firebase_id_token: demoFirebaseIdToken,
  };

  function validate(
    payload: Record<string, unknown>,
  ) {
    const dto = plainToInstance(
      VerifyFirebaseOtpDto,
      payload,
    );

    return validateSync(dto, {
      whitelist: true,
      forbidNonWhitelisted: true,
    });
  }

  it('Chap nhan payload hop le', () => {
    expect(validate(validPayload))
      .toHaveLength(0);
  });

  it('Tu choi thieu challenge_id', () => {
    expect(
      validate({
        firebase_id_token: demoFirebaseIdToken,
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi challenge_id sai dinh dang', () => {
    expect(
      validate({
        ...validPayload,
        challenge_id: 'invalid-id',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi thieu Firebase ID Token', () => {
    expect(
      validate({
        challenge_id: challengeId,
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi token rong', () => {
    expect(
      validate({
        ...validPayload,
        firebase_id_token: '',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi token sai dinh dang JWT', () => {
    expect(
      validate({
        ...validPayload,
        firebase_id_token: 'demo-invalid-token',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi token co gia tri null', () => {
    expect(
      validate({
        ...validPayload,
        firebase_id_token: null,
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi token vuot qua gioi han', () => {
    expect(
      validate({
        ...validPayload,
        firebase_id_token:
          'aaa.bbb.' + 'a'.repeat(8192),
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi gia mao role', () => {
    expect(
      validate({
        ...validPayload,
        role: 'ADMIN',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi gia mao household_id', () => {
    expect(
      validate({
        ...validPayload,
        household_id: 'another-household',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi so dien thoai gui kem', () => {
    expect(
      validate({
        ...validPayload,
        phone: '0901234567',
      }),
    ).not.toHaveLength(0);
  });
});