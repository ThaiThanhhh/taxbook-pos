import 'reflect-metadata';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { PGlite } from '@electric-sql/pglite';
import fc from 'fast-check';
import { money } from '../ledger/helpers';
import { calculateTax } from './tax-engine';
import type { TaxParams } from './tax-params';

const demoParams: TaxParams = {
  version: 'property-demo',
  status: 'DRAFT_UNVERIFIED',
  effective_from: '2026-01-01',
  threshold_vnd: 0,
  vat_base: 'FULL_REVENUE',
  pit_methods: ['RATIO_REVENUE'],
  rates: {
    GOODS_DISTRIBUTION: { vat: 0.01, pit_revenue: 0.005 },
    SERVICE: { vat: 0.05, pit_revenue: 0.02 },
    PRODUCTION_TRANSPORT: { vat: 0.03, pit_revenue: 0.015 },
    OTHER: { vat: 0.02, pit_revenue: 0.01 },
  },
  filing_period: 'TO_BE_CONFIRMED',
  legal_basis: ['SYNTHETIC FIXTURE: arithmetic invariant only'],
};

test('property: signed VND conversion never accepts unsafe integer magnitudes', () => {
  fc.assert(
    fc.property(
      fc.bigInt({
        min: BigInt(Number.MIN_SAFE_INTEGER) - 100n,
        max: BigInt(Number.MAX_SAFE_INTEGER) + 100n,
      }),
      (value) => {
        const amount = Number(value);
        if (
          value >= BigInt(Number.MIN_SAFE_INTEGER) &&
          value <= BigInt(Number.MAX_SAFE_INTEGER)
        ) {
          assert.equal(money(amount, 'amount_vnd', true), amount);
        } else {
          assert.throws(() => money(amount, 'amount_vnd', true));
        }
      },
    ),
    { numRuns: 500 },
  );
});

test('property: DEMO arithmetic is monotonic and bounded by its explicit rate', () => {
  fc.assert(
    fc.property(
      fc.integer({ min: 0, max: 1_000_000_000 }),
      fc.integer({ min: 0, max: 1_000_000 }),
      (base, increment) => {
        const calculate = (amount: number) =>
          calculateTax(
            demoParams,
            [
              {
                sector_code: 'SERVICE',
                vat_base_vnd: amount,
                pit_base_vnd: amount,
              },
            ],
            { mode: 'DEMO', rounding: 'FLOOR' },
          );
        const lower = calculate(base);
        const upper = calculate(base + increment);

        assert.ok(upper.vat_vnd >= lower.vat_vnd);
        assert.ok(upper.pit_vnd >= lower.pit_vnd);
        assert.ok(lower.vat_vnd <= Math.floor(base * 0.05));
        assert.ok(lower.pit_vnd <= Math.floor(base * 0.02));
        assert.equal(lower.mode, 'DEMO');
        assert.equal(lower.status, 'DRAFT_UNVERIFIED');
      },
    ),
    { numRuns: 500 },
  );
});

test('property: parameter versions cannot be changed and approved rows cannot be edited or deleted', async () => {
  const db = new PGlite();
  try {
    await db.exec(await readFile(resolve('src/modules/tax/schema.sql'), 'utf8'));
    await fc.assert(
      fc.asyncProperty(
        fc.integer({ min: 0, max: 1_000_000 }),
        async (sequence) => {
          const id = randomUUID();
          const version = `draft-${sequence}-${id}`;
          await db.query(
            `INSERT INTO tax_param_set (id,version,effective_from,status,payload)
             VALUES ($1,$2,'2026-01-01','DRAFT_UNVERIFIED','{}')`,
            [id, version],
          );
          await assert.rejects(
            () =>
              db.query('UPDATE tax_param_set SET version=$2 WHERE id=$1', [
                id,
                `${version}-changed`,
              ]),
            /Tax parameter versions are immutable/,
          );
          const unchanged = await db.query<{ version: string }>(
            'SELECT version FROM tax_param_set WHERE id=$1',
            [id],
          );
          assert.equal(unchanged.rows[0].version, version);
        },
      ),
      { numRuns: 40 },
    );

    const approvedId = randomUUID();
    await db.query(
      `INSERT INTO tax_param_set
         (id,version,effective_from,status,approved_by,payload)
       VALUES ($1,'approved-fixture','2026-01-01','APPROVED','test-reviewer','{}')`,
      [approvedId],
    );
    await assert.rejects(
      () =>
        db.query("UPDATE tax_param_set SET payload='{}'::jsonb WHERE id=$1", [
          approvedId,
        ]),
      /Approved tax parameters are immutable/,
    );
    await assert.rejects(
      () => db.query('DELETE FROM tax_param_set WHERE id=$1', [approvedId]),
      /Approved tax parameters are immutable/,
    );
  } finally {
    await db.close();
  }
});
