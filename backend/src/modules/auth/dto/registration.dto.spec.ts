import 'reflect-metadata';

import {
  describe,
  expect,
  it,
} from '@jest/globals';

import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';

import {
  StartRegistrationDto,
  RegisterDto,
} from './registration.dto';

const validationOptions = {
  whitelist: true,
  forbidNonWhitelisted: true,
};

describe('StartRegistrationDto', () => {
  const valid = {
    phone: '0901234567',
    device_id: 'demo-device',
  };

  function validate(payload: object) {
    return validateSync(
      plainToInstance(StartRegistrationDto, payload),
      validationOptions,
    );
  }

  it('Accepts valid registration challenge', () => {
    expect(validate(valid)).toHaveLength(0);
  });

  it('Accepts omitted device ID', () => {
    expect(
      validate({ phone: valid.phone }),
    ).toHaveLength(0);
  });

  it.each([
    { phone: undefined },
    { phone: 901234567 },
    { phone: '9012345678' },
    { phone: '090123456' },
    { phone: '0901234567\n' },
    { device_id: null },
    { device_id: '' },
    { device_id: '   ' },
    { device_id: 'x'.repeat(201) },
    { role: 'ADMIN' },
    { pin: '123456' },
  ])('Rejects invalid challenge payload %#', (patch) => {
    expect(
      validate({ ...valid, ...patch }),
    ).not.toHaveLength(0);
  });
});

describe('RegisterDto', () => {
  // Synthetic JWT for format validation only.
  const demoFirebaseIdToken = [
    'eyJhbGciOiJSUzI1NiJ9',
    'eyJzdWIiOiJ0ZXN0LXVzZXIifQ',
    'dGVzdC1zaWduYXR1cmU',
  ].join('.');

  const valid = {
    challenge_id: '550e8400-e29b-41d4-a716-446655440000',
    firebase_id_token: demoFirebaseIdToken,
    phone: '0901234567',
    full_name: 'Nguyen Van An',
    pin: '012345',
    accepted_terms_at: '2026-12-19T09:00:00.000Z',
  };

  function validate(payload: object) {
    return validateSync(
      plainToInstance(RegisterDto, payload),
      validationOptions,
    );
  }

  it('Accepts valid registration', () => {
    expect(validate(valid)).toHaveLength(0);
  });

  it('Accepts ten-digit tax code', () => {
    expect(
      validate({
        ...valid,
        tax_code: '0123456789',
      }),
    ).toHaveLength(0);
  });

  it('Accepts thirteen-digit tax code', () => {
    expect(
      validate({
        ...valid,
        tax_code: '0123456789001',
      }),
    ).toHaveLength(0);
  });

  it('Normalizes full name whitespace', () => {
    const dto = plainToInstance(RegisterDto, {
      ...valid,
      full_name: '  Nguyen   Van   An  ',
    });

    expect(dto.full_name).toBe('Nguyen Van An');

    expect(
      validateSync(dto, validationOptions),
    ).toHaveLength(0);
  });

  it('Accepts Vietnamese Unicode names', () => {
    expect(
      validate({
        ...valid,
        full_name: 'Nguyen Van \u00c2n',
      }),
    ).toHaveLength(0);
  });

  it.each([
    { challenge_id: undefined },
    { challenge_id: 'invalid-uuid' },
    { firebase_id_token: void 0 },
    { firebase_id_token: null },
    { firebase_id_token: 'demo-invalid-token' },
    { phone: '1234567890' },
    { phone: '0901234567\n' },
    { full_name: undefined },
    { full_name: ' ' },
    { full_name: 'A' },
    { full_name: '123456' },
    { full_name: 'x'.repeat(61) },
    { full_name: 123 },
    { pin: '1234' },
    { pin: '1234567' },
    { pin: 123456 },
    { pin: '12345A' },
    { pin: '123456\n' },
    { tax_code: '12345' },
    { tax_code: '0123456789\n' },
    { tax_code: null },
    { tax_code: 1234567890 },
    { accepted_terms_at: undefined },
    { accepted_terms_at: 'invalid-date' },
    { accepted_terms_at: '2026-02-30T09:00:00Z' },
    { accepted_terms_at: '2026-12-19' },
    { accepted_terms_at: '2026-12-19T09:00:00' },
    { role: 'ADMIN' },
    { household_id: 'another-household' },
    { is_active: true },
    { pin_hash: 'demo-invalid-hash' },
  ])('Rejects invalid registration payload %#', (patch) => {
    expect(
      validate({ ...valid, ...patch }),
    ).not.toHaveLength(0);
  });
});
