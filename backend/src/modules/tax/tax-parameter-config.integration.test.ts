import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { PGlite } from '@electric-sql/pglite';
import { parseTaxParameter, resolvePinnedTaxParameter } from './tax-parameter-config';

const database = new PGlite();
const oldParameterId = '00000000-0000-4000-8000-000000000001';
const nextParameterId = '00000000-0000-4000-8000-000000000002';
const periodId = '00000000-0000-4000-8000-000000000003';

before(async () => {
  await database.exec(await readFile(resolve('src/modules/tax/schema.sql'), 'utf8'));
  await database.exec(await readFile(resolve('migrations/proposals/tax-period-parameter-pin.sql'), 'utf8'));
  const v0 = JSON.parse(await readFile(resolve('../config/tax/tax-params.v0.json'), 'utf8'));
  const v2 = JSON.parse(await readFile(resolve('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json'), 'utf8'));
  const old = parseTaxParameter(v0);
  const next = parseTaxParameter(v2);
  await database.query(`INSERT INTO tax_param_set(id,version,effective_from,status,payload)
    VALUES ($1,$2,$3,$4,$5::jsonb),($6,$7,$8,$9,$10::jsonb)`, [
    oldParameterId, old.version, old.effective_from, old.status, JSON.stringify(old.raw),
    nextParameterId, next.version, next.effective_from, next.status, JSON.stringify(next.raw),
  ]);
  await database.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,param_set_id)
    VALUES ($1,'fixture-house','pinned','2026-01-01','2026-12-31',$2)`, [periodId, oldParameterId]);
});

after(async () => { await database.close(); });

test('period keeps its original parameter version after a newer draft is stored', async () => {
  const before = await database.query<{ version: string }>(`SELECT p.version FROM tax_period t
    JOIN tax_param_set p ON p.id=t.param_set_id WHERE t.id=$1`, [periodId]);
  assert.equal(before.rows[0].version, '2026.0-draft');
  await assert.rejects(() => database.query('UPDATE tax_period SET param_set_id=$1 WHERE id=$2', [nextParameterId, periodId]), /parameter version is pinned/);
  await assert.rejects(() => database.query('UPDATE tax_param_set SET payload=payload || \'{"changed":true}\'::jsonb WHERE id=$1', [oldParameterId]), /used by an existing period/);
  const afterUpdate = await database.query<{ version: string }>(`SELECT p.version FROM tax_period t
    JOIN tax_param_set p ON p.id=t.param_set_id WHERE t.id=$1`, [periodId]);
  assert.equal(afterUpdate.rows[0].version, '2026.0-draft');
  const pinned = resolvePinnedTaxParameter(afterUpdate.rows[0].version, [
    parseTaxParameter(JSON.parse(await readFile(resolve('../config/tax/tax-params.v0.json'), 'utf8'))),
    parseTaxParameter(JSON.parse(await readFile(resolve('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json'), 'utf8'))),
  ]);
  assert.equal(pinned.version, '2026.0-draft');
});
