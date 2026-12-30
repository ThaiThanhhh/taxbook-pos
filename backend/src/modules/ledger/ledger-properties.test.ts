import 'reflect-metadata';
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { PGlite } from '@electric-sql/pglite';
import fc from 'fast-check';
import { QueryResult, QueryResultRow } from 'pg';
import { Database, SqlClient } from '../../common/database';
import { LedgerService } from './ledger.service';
import { LedgerSummaryService } from './ledger-summary.service';
import { TaxPeriodService } from '../tax/tax-period.service';

class PropertyDatabase extends Database {
  readonly engine = new PGlite();

  override async query<T extends QueryResultRow = QueryResultRow>(
    sql: string,
    values?: unknown[],
  ): Promise<QueryResult<T>> {
    const result = await this.engine.query<T>(sql, values);
    return {
      rows: result.rows,
      command: result.command ?? 'SELECT',
      rowCount: result.affectedRows ?? null,
      oid: 0,
      fields: [],
    };
  }

  override async transaction<T>(work: (client: SqlClient) => Promise<T>) {
    return this.engine.transaction(async (client) =>
      work({
        query: async <R extends QueryResultRow>(
          sql: string,
          values?: unknown[],
        ) => {
          const result = await client.query<R>(sql, values);
          return { rows: result.rows };
        },
      }),
    );
  }

  override async onModuleDestroy() {
    await this.engine.close();
    await super.onModuleDestroy();
  }
}

const database = new PropertyDatabase();
const ledger = new LedgerService(database);
const summary = new LedgerSummaryService(database);
const periods = new TaxPeriodService(database, summary);
const day = '2026-12-20';

function sale(id: string, amount: number) {
  return {
    sale_id: id,
    entry_date: day,
    amount_vnd: amount,
    sector_code: 'SERVICE' as const,
    payments: [{ method: 'CASH' as const, amount_vnd: amount }],
  };
}

before(async () => {
  for (const module of ['ledger', 'tax']) {
    await database.engine.exec(
      await readFile(resolve('src/modules', module, 'schema.sql'), 'utf8'),
    );
  }
  await database.engine.exec(
    await readFile(resolve('migrations/proposals/tax-draft-snapshot.sql'), 'utf8'),
  );
  await database.engine.exec(
    await readFile(resolve('migrations/proposals/snapshot-list-index.sql'), 'utf8'),
  );
  await database.engine.exec(
    await readFile(resolve('migrations/proposals/tax-demo-confirmation.sql'), 'utf8'),
  );
  await database.engine.exec(
    await readFile(resolve('migrations/027_tax_declaration_inputs.sql'), 'utf8'),
  );
});

after(async () => {
  await database.onModuleDestroy();
});

test('property: duplicate sale retries post once and reversal balances the original', async () => {
  await fc.assert(
    fc.asyncProperty(
      fc.integer({ min: 1, max: 1_000_000_000 }),
      async (amount) => {
        const household = 'pbt-reversal-' + randomUUID();
        const saleId = randomUUID();
        const input = sale(saleId, amount);
        assert.deepEqual(await ledger.recordSale(household, input), {
          duplicate: false,
        });
        assert.deepEqual(await ledger.recordSale(household, input), {
          duplicate: true,
        });
        const count = await database.query<{ count: string }>(
          "SELECT count(*)::text AS count FROM ledger_entry WHERE household_id=$1 AND ref_type='SALE' AND ref_id=$2",
          [household, saleId],
        );
        assert.equal(count.rows[0].count, '1');

        assert.deepEqual(
          await ledger.reverseSale(household, saleId, 'property test'),
          { duplicate: false },
        );
        assert.deepEqual(
          await ledger.reverseSale(household, saleId, 'property retry'),
          { duplicate: true },
        );
        const balance = await database.query<{ balance: string }>(
          'SELECT COALESCE(SUM(amount_vnd),0)::text AS balance FROM ledger_entry WHERE household_id=$1',
          [household],
        );
        assert.equal(balance.rows[0].balance, '0');
      },
    ),
    { numRuns: 30 },
  );
});

test('property: keyset pagination returns every household entry once for generated sizes', async () => {
  await fc.assert(
    fc.asyncProperty(
      fc.integer({ min: 1, max: 25 }),
      fc.integer({ min: 1, max: 9 }),
      async (count, limit) => {
        const household = 'pbt-page-' + randomUUID();
        const saleIds = Array.from({ length: count }, () => randomUUID());
        for (const saleId of saleIds) {
          await ledger.recordSale(household, sale(saleId, 10));
        }
        const expected = (
          await database.query<{ id: string }>(
            'SELECT id FROM ledger_entry WHERE household_id=$1 ORDER BY entry_date,id',
            [household],
          )
        ).rows.map((row) => row.id);
        const seen: string[] = [];
        let cursor: string | undefined;
        do {
          const result = await ledger.list(household, { limit, cursor });
          seen.push(...result.items.map((item: { id: string }) => item.id));
          cursor = result.next_cursor ?? undefined;
        } while (cursor);
        assert.deepEqual(seen, expected);
        assert.equal(new Set(seen).size, expected.length);
        assert.deepEqual(
          (await ledger.list(household + '-other', { limit })).items,
          [],
        );
      },
    ),
    { numRuns: 20 },
  );
});

test('property: caller transaction failures leave no Ledger entries', async () => {
  await fc.assert(
    fc.asyncProperty(
      fc.integer({ min: 1, max: 1_000_000 }),
      async (amount) => {
        const household = 'pbt-rollback-' + randomUUID();
        const saleId = randomUUID();
        await assert.rejects(
          () =>
            database.transaction(async (client) => {
              await ledger.recordSale(household, sale(saleId, amount), client);
              throw new Error('generated rollback');
            }),
          /generated rollback/,
        );
        const count = await database.query<{ count: string }>(
          'SELECT count(*)::text AS count FROM ledger_entry WHERE household_id=$1',
          [household],
        );
        assert.equal(count.rows[0].count, '0');
      },
    ),
    { numRuns: 20 },
  );
});

test('property: a committed Ledger edit always makes its saved snapshot stale', async () => {
  await fc.assert(
    fc.asyncProperty(
      fc.integer({ min: 1, max: 1_000_000 }),
      async (amount) => {
        const household = 'pbt-freshness-' + randomUUID();
        const periodId = randomUUID();
        await database.query(
          "INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,$2,'PBT','2026-12-01','2026-12-31')",
          [periodId, household],
        );
        await ledger.recordSale(household, sale(randomUUID(), amount));
        const snapshot = await periods.prepareSnapshot(household, periodId);
        await database.query(
          "UPDATE ledger_entry SET note='generated edit' WHERE household_id=$1 AND type='CASH'",
          [household],
        );
        const loaded = await periods.readSnapshot(household, snapshot.id);
        assert.equal(loaded.stale, true);
        assert.deepEqual(loaded.stale_reasons, ['LEDGER_REVISION_CHANGED']);
      },
    ),
    { numRuns: 20 },
  );
});
