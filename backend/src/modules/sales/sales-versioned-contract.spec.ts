import { expect, it } from '@jest/globals';
import { PaymentMethod, type SyncSaleDto } from './dto/sync-sales.dto';
import {
  assertAcceptedSaleContract,
  salesRequestFingerprint,
  validateSalesContract,
} from './sales-versioned-contract';

const sale: SyncSaleDto = {
  posting_version: 2,
  client_op_id: 'aabbccdd-0011-4233-8455-667788990011',
  client_created_at: '2026-12-25T01:00:00.123456Z',
  local_seq: 1,
  items: [
    { product_id: 'a', product_version: 1, qty: 1, unit_price_vnd: 5 },
    { product_id: 'b', product_version: 3, qty: 1, unit_price_vnd: 10 },
  ],
  payments: [{ method: PaymentMethod.CASH, amount_vnd: 15 }],
};

it('normalizes field order, UUID casing and omitted zero discount', () => {
  const equivalent = {
    payments: sale.payments,
    items: sale.items.map(({ qty, unit_price_vnd, product_version, product_id }) =>
      ({ unit_price_vnd, qty, product_version, product_id })),
    local_seq: sale.local_seq,
    discount_vnd: 0,
    client_created_at: sale.client_created_at,
    client_op_id: sale.client_op_id.toUpperCase(),
    posting_version: 2 as const,
  };
  expect(salesRequestFingerprint(equivalent)).toBe(salesRequestFingerprint(sale));
});

it('distinguishes changes to line order, revision and timestamp precision', () => {
  const saved = salesRequestFingerprint(sale);
  for (const changed of [
    { ...sale, items: [...sale.items].reverse() },
    { ...sale, items: [{ ...sale.items[0], product_version: 2 }, sale.items[1]] },
    { ...sale, client_created_at: '2026-12-25T01:00:00.123457Z' },
  ]) {
    expect(() => assertAcceptedSaleContract(saved, changed)).toThrow('different request');
  }
});

it('requires a revision on every v2 line and rejects legacy downgrade with revision fields', () => {
  expect(() => validateSalesContract(sale)).not.toThrow();
  expect(() => validateSalesContract({ ...sale, posting_version: 1 })).toThrow('requires posting_version 2');
  const items = sale.items.map(({ product_version: _version, ...item }) => item);
  expect(() => validateSalesContract({ ...sale, items })).toThrow('requires product_version');
  expect(() => validateSalesContract({ ...sale, items, posting_version: 1 })).not.toThrow();
  expect(() => assertAcceptedSaleContract(null, { ...sale, items, posting_version: 1 })).not.toThrow();
  expect(() => assertAcceptedSaleContract(null, sale)).toThrow('different request');
});
