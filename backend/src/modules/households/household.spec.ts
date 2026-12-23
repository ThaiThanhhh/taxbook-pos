import { describe, expect, it } from '@jest/globals';
import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';
import { OnboardingDto } from './household.controller';

describe('OnboardingDto', () => {
  it.each([
    'GOODS_DISTRIBUTION',
    'SERVICE',
    'PRODUCTION_TRANSPORT',
    'RENTAL_AGENT',
    'DIGITAL_CONTENT',
    'OTHER',
  ])('accepts %s and trims before checking character limits', (sector_code) => {
    const dto = plainToInstance(OnboardingDto, {
      shop_name: ' ' + '😀'.repeat(200) + ' ',
      address: 'x'.repeat(500),
      sector_code,
    });
    expect(validateSync(dto)).toHaveLength(0);
    expect(dto.shop_name).toBe('😀'.repeat(200));
  });

  it.each([
    {},
    { shop_name: 'Demo' },
    { sector_code: 'SERVICE' },
    { shop_name: 123, sector_code: 'SERVICE' },
    { shop_name: 'Demo', sector_code: 'service' },
  ])('does not infer missing or malformed values: %j', (input) => {
    expect(
      validateSync(plainToInstance(OnboardingDto, input)).length,
    ).toBeGreaterThan(0);
  });
});
