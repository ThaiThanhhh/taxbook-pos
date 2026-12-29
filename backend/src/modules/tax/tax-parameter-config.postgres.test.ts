import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { sandbox } from '../../rehearsal/sandbox';

const skip = !process.env.TEST_DATABASE_URL;
let scope: Awaited<ReturnType<typeof sandbox>> | undefined;
const oldParameterId = randomUUID();
const newParameterId = randomUUID();
const periodId = randomUUID();

before(async () => {
  if (skip) return;
  const url = new URL(process.env.TEST_DATABASE_URL!);
  if (!['localhost', '127.0.0.1', '::1'].includes(url.hostname)) throw new Error('Tax parameter PostgreSQL test requires loopback host');
  scope = await sandbox();
  await scope.pool.query(await readFile(resolve('src/modules/tax/schema.sql'), 'utf8'));
  await scope.pool.query(await readFile(resolve('migrations/proposals/tax-period-parameter-pin.sql'), 'utf8'));
  await scope.pool.query(`INSERT INTO tax_param_set(id,version,effective_from,status,payload)
    VALUES ($1,'legacy-pinned','2026-01-01','DRAFT_UNVERIFIED','{}'::jsonb),
           ($2,'2026.2-draft','2026-01-01','DRAFT_UNVERIFIED','{}'::jsonb)`, [oldParameterId, newParameterId]);
  await scope.pool.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,param_set_id)
    VALUES ($1,'fixture-house','pinned','2026-01-01','2026-12-31',$2)`, [periodId, oldParameterId]);
});

after(async () => { await scope?.close(); });

test('real PostgreSQL pins period id and parameter payload in an owned disposable schema', { skip }, async () => {
  assert.ok(scope);
  await assert.rejects(
    () => scope!.pool.query('UPDATE tax_period SET param_set_id=$1 WHERE id=$2', [newParameterId, periodId]),
    /parameter version is pinned/,
  );
  await assert.rejects(
    () => scope!.pool.query(`UPDATE tax_param_set SET payload='{"changed":true}'::jsonb WHERE id=$1`, [oldParameterId]),
    /used by an existing period/,
  );
  const result = await scope!.pool.query<{ version: string }>(`SELECT p.version FROM tax_period t
    JOIN tax_param_set p ON p.id=t.param_set_id WHERE t.id=$1`, [periodId]);
  assert.equal(result.rows[0].version, 'legacy-pinned');
});
