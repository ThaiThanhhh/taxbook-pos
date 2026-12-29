import 'reflect-metadata';

import {
  describe,
  expect,
  it,
} from '@jest/globals';

import { PinService } from './pin.service';

describe('PinService', () => {
  const service = new PinService();

  // Test secrets only.
  const pepper = 'a'.repeat(64);
  const otherPepper = 'b'.repeat(64);

  const pin = '123456';

  it('Tao PIN hash dung dinh dang', async () => {
    const hash = await service.hashPin(
      pin,
      pepper,
    );

    expect(hash).toMatch(
      /^scrypt-v1\$[0-9a-f]{32}\$[0-9a-f]{64}$/,
    );

    expect(hash).not.toBe(pin);
  });

  it('Xac minh PIN dung', async () => {
    const hash = await service.hashPin(
      pin,
      pepper,
    );

    await expect(
      service.verifyPin(pin, hash, pepper),
    ).resolves.toBe(true);
  });

  it('Tu choi PIN sai', async () => {
    const hash = await service.hashPin(
      pin,
      pepper,
    );

    await expect(
      service.verifyPin(
        '654321',
        hash,
        pepper,
      ),
    ).resolves.toBe(false);
  });

  it('Cung PIN nhung tao hash khac nhau', async () => {
    const first = await service.hashPin(
      pin,
      pepper,
    );

    const second = await service.hashPin(
      pin,
      pepper,
    );

    expect(first).not.toBe(second);
  });

  it('Chap nhan PIN bat dau bang so 0', async () => {
    const hash = await service.hashPin(
      '012345',
      pepper,
    );

    await expect(
      service.verifyPin(
        '012345',
        hash,
        pepper,
      ),
    ).resolves.toBe(true);
  });

  it('Tu choi khi pepper khong dung', async () => {
    const hash = await service.hashPin(
      pin,
      pepper,
    );

    await expect(
      service.verifyPin(
        pin,
        hash,
        otherPepper,
      ),
    ).resolves.toBe(false);
  });

  it('Tu choi bam PIN khong hop le', async () => {
    await expect(
      service.hashPin('1234', pepper),
    ).rejects.toThrow();
  });

  it('Tu choi PIN chua chu cai', async () => {
    await expect(
      service.hashPin('12345A', pepper),
    ).rejects.toThrow();
  });

  it('Tu choi hash sai dinh dang', async () => {
    await expect(
      service.verifyPin(
        pin,
        'invalid-hash',
        pepper,
      ),
    ).resolves.toBe(false);
  });

  it('Tu choi PIN dang plain text', async () => {
    await expect(
      service.verifyPin(
        pin,
        '123456',
        pepper,
      ),
    ).resolves.toBe(false);
  });

  it('Tu choi pepper qua ngan', async () => {
    await expect(
      service.hashPin(pin, 'short-secret'),
    ).rejects.toThrow();
  });

  it('Tu choi pepper khong phai hexadecimal', async () => {
    await expect(
      service.hashPin(
        pin,
        'z'.repeat(64),
      ),
    ).rejects.toThrow();
  });
});