import 'reflect-metadata';

import { describe, expect, it } from '@jest/globals';
import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';

import { LoginDto, RefreshTokenDto } from './auth.dto';

describe('Authentication DTO', () => {
  const validLogin = {
    phone: '0901234567',
    pin: '123456',
    device_id: 'demo-device-001',
  };

  function validateLogin(data: object) {
    return validateSync(
      plainToInstance(LoginDto, data),
      {
        whitelist: true,
        forbidNonWhitelisted: true,
      },
    );
  }

  function validateRefresh(data: object) {
    return validateSync(
      plainToInstance(RefreshTokenDto, data),
      {
        whitelist: true,
        forbidNonWhitelisted: true,
      },
    );
  }

  it('Chap nhan thong tin dang nhap hop le', () => {
    expect(validateLogin(validLogin)).toHaveLength(0);
  });

  it('Tu choi so dien thoai khong hop le', () => {
    expect(
      validateLogin({
        ...validLogin,
        phone: '1234567890',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi PIN chi co 4 chu so', () => {
    expect(
      validateLogin({
        ...validLogin,
        pin: '1234',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi PIN co 7 chu so', () => {
    expect(
      validateLogin({
        ...validLogin,
        pin: '1234567',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi PIN chua chu cai', () => {
    expect(
      validateLogin({
        ...validLogin,
        pin: '12345A',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi PIN kieu number', () => {
    expect(
      validateLogin({
        ...validLogin,
        pin: 123456,
      }),
    ).not.toHaveLength(0);
  });

  it('Chap nhan PIN bat dau bang so 0', () => {
    expect(
      validateLogin({
        ...validLogin,
        pin: '012345',
      }),
    ).toHaveLength(0);
  });

  it('Tu choi role do client tu cung cap', () => {
    expect(
      validateLogin({
        ...validLogin,
        role: 'ADMIN',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi household_id do client cung cap', () => {
    expect(
      validateLogin({
        ...validLogin,
        household_id: 'other-household',
      }),
    ).not.toHaveLength(0);
  });

  it('Chap nhan khi khong co device_id', () => {
    expect(
      validateLogin({
        phone: '0901234567',
        pin: '123456',
      }),
    ).toHaveLength(0);
  });

  it('Tu choi device_id null', () => {
    expect(
      validateLogin({
        ...validLogin,
        device_id: null,
      }),
    ).not.toHaveLength(0);
  });

  it('Chap nhan refresh token hop le ve dinh dang', () => {
    expect(
      validateRefresh({
        refresh_token: 'demo-refresh-token',
      }),
    ).toHaveLength(0);
  });

  it('Tu choi refresh token rong', () => {
    expect(
      validateRefresh({
        refresh_token: '',
      }),
    ).not.toHaveLength(0);
  });

  it('Tu choi khi thieu refresh token', () => {
    expect(
      validateRefresh({}),
    ).not.toHaveLength(0);
  });
});