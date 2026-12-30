const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { randomUUID, createHash } = require('node:crypto');
const { isDeepStrictEqual } = require('node:util');
const { Client } = require('pg');
const { parseTaxParameter } = require('../dist/modules/tax/tax-parameter-config.js');
const { files: migrationFiles } = require('./sales-migrations.cjs');

async function main() {
  const raw = process.env.DATABASE_URL;
  if (!raw || process.env.NODE_ENV !== 'development' || process.env.TAX_DEMO_ENABLED !== 'true') {
    throw new Error('Tax draft seed requires the local development sandbox');
  }
  const url = new URL(raw);
  if (!['postgres:', 'postgresql:'].includes(url.protocol) ||
      !['localhost', '127.0.0.1'].includes(url.hostname) ||
      url.port !== '5432' || url.pathname !== '/taxbook_sales_test' || url.search || url.hash) {
    throw new Error('Tax draft seed requires loopback:5432/taxbook_sales_test');
  }

  const fixture = JSON.parse(readFileSync(resolve(__dirname, '../../config/tax/fixtures/tax-params.2026.3-draft.fixture.json'), 'utf8'));
  const parameter = parseTaxParameter(fixture);
  if (parameter.legacy || parameter.version !== '2026.3-draft' || parameter.status !== 'DRAFT_UNVERIFIED') {
    throw new Error('Invalid sandbox tax draft fixture');
  }

  const client = new Client({ connectionString: raw });
  await client.connect();
  try {
    await client.query('BEGIN');
    const identity = await client.query('SELECT current_database() AS name');
    if (identity.rows[0].name !== 'taxbook_sales_test') throw new Error('Wrong database');
    const migrated = await client.query('SELECT step, path, sha256 FROM public.sales_migration_history ORDER BY step');
    if (migrated.rows.length !== migrationFiles.length) throw new Error('Sales migrations are incomplete');
    for (let index = 0; index < migrationFiles.length; index++) {
      const path = migrationFiles[index];
      const checksum = createHash('sha256')
        .update(readFileSync(resolve(__dirname, '..', path), 'utf8')).digest('hex');
      const row = migrated.rows[index];
      if (row.step !== index + 1 || row.path !== path || row.sha256.trim() !== checksum) {
        throw new Error('Sales migration history differs from the runner manifest');
      }
    }
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1),hashtext($2))', ['tax-param-version', parameter.version]);

    let rows = (await client.query(`SELECT id, version, status, approved_by, effective_from::text,
      effective_to::text, payload FROM tax_param_set WHERE version=$1 FOR UPDATE`, [parameter.version])).rows;
    if (!rows.length) {
      const id = randomUUID();
      await client.query(`INSERT INTO tax_param_set(id,version,effective_from,effective_to,status,approved_by,payload)
        VALUES ($1,$2,$3,$4,'DRAFT_UNVERIFIED',NULL,$5::jsonb) ON CONFLICT (version) DO NOTHING`,
      [id, parameter.version, parameter.effective_from, parameter.effective_to,
        JSON.stringify({ ...parameter.raw, id })]);
      rows = (await client.query(`SELECT id, version, status, approved_by, effective_from::text,
        effective_to::text, payload FROM tax_param_set WHERE version=$1 FOR UPDATE`, [parameter.version])).rows;
    }
    const row = rows[0];
    if (!row || row.status !== 'DRAFT_UNVERIFIED' || row.approved_by !== null ||
        row.effective_from !== parameter.effective_from || row.effective_to !== parameter.effective_to ||
        !isDeepStrictEqual(row.payload, { ...parameter.raw, id: row.id })) {
      throw new Error('Existing 2026.3-draft differs from the pinned fixture');
    }
    await client.query('COMMIT');
    console.log('Verified sandbox tax draft 2026.3-draft');
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  } finally {
    await client.end();
  }
}

main().catch(error => { console.error(error.message); process.exitCode = 1; });
