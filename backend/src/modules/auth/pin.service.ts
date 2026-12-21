import { Injectable } from '@nestjs/common';

import {
  createHmac,
  randomBytes,
  scrypt,
  timingSafeEqual,
} from 'node:crypto';

const PIN_PATTERN = /^[0-9]{6}$/;

const HASH_PATTERN =
  /^scrypt-v1\$([0-9a-f]{32})\$([0-9a-f]{64})$/;

const KEY_LENGTH = 32;
const SALT_LENGTH = 16;

const SCRYPT_OPTIONS = {
  N: 32768,
  r: 8,
  p: 3,
  maxmem: 64 * 1024 * 1024,
};

@Injectable()
export class PinService {
  private validatePepper(pepper: string): void {
    if (
      typeof pepper !== 'string' ||
      !/^[0-9a-f]{64}$/i.test(pepper)
    ) {
      throw new Error(
        'AUTH_PIN_PEPPER must be a 32-byte hexadecimal secret',
      );
    }
  }

  private deriveKey(
    pin: string,
    salt: Buffer,
    pepper: string,
  ): Promise<Buffer> {
    const input = createHmac(
      'sha256',
      Buffer.from(pepper, 'hex'),
    )
      .update(pin, 'utf8')
      .digest();

    return new Promise((resolve, reject) => {
      scrypt(
        input,
        salt,
        KEY_LENGTH,
        SCRYPT_OPTIONS,
        (error, derivedKey) => {
          if (error) {
            reject(error);
            return;
          }

          resolve(derivedKey);
        },
      );
    });
  }

  async hashPin(
    pin: string,
    pepper: string,
  ): Promise<string> {
    this.validatePepper(pepper);

    if (
      typeof pin !== 'string' ||
      !PIN_PATTERN.test(pin)
    ) {
      throw new Error(
        'PIN must contain exactly 6 digits',
      );
    }

    const salt = randomBytes(SALT_LENGTH);

    const hash = await this.deriveKey(
      pin,
      salt,
      pepper,
    );

    return [
      'scrypt-v1',
      salt.toString('hex'),
      hash.toString('hex'),
    ].join('$');
  }

  async verifyPin(
    pin: string,
    storedHash: string,
    pepper: string,
  ): Promise<boolean> {
    this.validatePepper(pepper);

    if (
      typeof pin !== 'string' ||
      !PIN_PATTERN.test(pin) ||
      typeof storedHash !== 'string'
    ) {
      return false;
    }

    const match = HASH_PATTERN.exec(storedHash);

    if (!match) {
      return false;
    }

    const salt = Buffer.from(match[1], 'hex');
    const expected = Buffer.from(match[2], 'hex');

    const actual = await this.deriveKey(
      pin,
      salt,
      pepper,
    );

    return timingSafeEqual(actual, expected);
  }
}