const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { createHash } = require('node:crypto');

// Keep this order aligned with backend-sales.yml; CI and local compose call this runner.
const files = [
  'migrations/001_sales_invoice.sql',
  'migrations/002_sales_household.sql',
  'migrations/003_invoice_outbox.sql',
  'migrations/proposals/ledger-tax-sandbox-guard.sql',
  'src/modules/ledger/schema.sql',
  'src/modules/tax/schema.sql',
  'migrations/006_sales_accounting_config.sql',
  'migrations/007_sales_sync_review.sql',
  'migrations/008_catalog_products.sql',
  'migrations/009_inventory.sql',
  'migrations/012_auth.sql',
  'migrations/013_auth_firebase.sql',
  'migrations/014_auth_registration_households.sql',
  'migrations/015_sales_accounting_config_backfill.sql',
  'migrations/016_catalog_product_revisions.sql',
  'migrations/017_sales_versioned_snapshots.sql',
  'migrations/018_catalog_product_history_delete_guard.sql',
  'migrations/019_ledger_tax_sandbox_compatibility.sql',
  'migrations/020_sales_v2_posting_date_and_review.sql',
  'migrations/021_sales_cancellation.sql',
  'migrations/022_invoice_reconciliation.sql',
  'migrations/023_sales_full_refunds.sql',
  'migrations/024_sales_payment_layout.sql',
  'migrations/025_sales_ba_sector_codes.sql',
  'migrations/026_sales_accounting_six_sectors.sql',
  'migrations/proposals/tax-draft-snapshot.sql',
  'migrations/proposals/snapshot-list-index.sql',
  'migrations/proposals/tax-demo-confirmation.sql',
  'migrations/027_tax_declaration_inputs.sql',
];

async function main() {
  const raw = process.env.DATABASE_URL;
  if (!raw) throw new Error('DATABASE_URL required');
  const url = new URL(raw);
  if (!['postgres:', 'postgresql:'].includes(url.protocol) ||
      !['localhost', '127.0.0.1'].includes(url.hostname) ||
      url.port !== '5432' ||
      url.pathname !== '/taxbook_sales_test' || url.search || url.hash) {
    throw new Error('Migration target must be loopback:5432/taxbook_sales_test');
  }
  const max = process.argv[2] === '--through' ? Number(process.argv[3]) : files.length;
  if (!Number.isInteger(max) || max < 1 || max > files.length) throw new Error('Invalid --through step');
  const { Client } = require('pg');
  const client = new Client({ connectionString: raw });
  await client.connect();
  try {
    const identity = await client.query('SELECT current_database() AS db, inet_server_addr() AS addr');
    if (identity.rows[0].db !== 'taxbook_sales_test') throw new Error('Wrong database');
    await client.query('SELECT pg_advisory_lock(20261229, 2)');
    try {
      const exists = await client.query("SELECT to_regclass('public.sales_migration_history') IS NOT NULL AS present");
      if (!exists.rows[0].present) {
        const tables = await client.query("SELECT count(*)::int AS n FROM pg_tables WHERE schemaname='public'");
        if (tables.rows[0].n !== 0) throw new Error('Nonempty DB without migration history: refuse automatic baseline');
        await client.query(`CREATE TABLE public.sales_migration_history (
          step integer PRIMARY KEY, path text NOT NULL UNIQUE, sha256 char(64) NOT NULL,
          applied_at timestamptz NOT NULL DEFAULT now())`);
      }
      const prior = await client.query('SELECT step, path, sha256 FROM public.sales_migration_history ORDER BY step');
      for (let index = 0; index < prior.rows.length; index++) {
        const row = prior.rows[index];
        if (row.step !== index + 1 || row.path !== files[index]) throw new Error(`Migration history gap/mismatch at step ${index + 1}`);
      }
      if (prior.rows.length > max) throw new Error('Database has more steps than requested');
      for (let i = 0; i < max; i++) {
        const path = files[i];
        const source = readFileSync(resolve(__dirname, '..', path), 'utf8');
        const sha256 = createHash('sha256').update(source).digest('hex');
        if (i < prior.rows.length) {
          if (prior.rows[i].sha256.trim() !== sha256) throw new Error(`Checksum mismatch: ${path}`);
          console.log(`Verified ${i + 1}/29 ${path}`);
          continue;
        }
        // Several historical files include top-level BEGIN/COMMIT. Remove only
        // those standalone statements so the SQL and history row share one tx.
        const sql = source.replace(/^BEGIN;\s*$/gim, '').replace(/^COMMIT;\s*$/gim, '');
        await client.query('BEGIN');
        try {
          await client.query(sql);
          await client.query('INSERT INTO public.sales_migration_history(step,path,sha256) VALUES($1,$2,$3)', [i + 1, path, sha256]);
          await client.query('COMMIT');
          console.log(`Applied ${i + 1}/29 ${path}`);
        } catch (error) {
          await client.query('ROLLBACK');
          throw error;
        }
      }
    } finally {
      await client.query('SELECT pg_advisory_unlock(20261229, 2)');
    }
  } finally {
    await client.end();
  }
}

if (require.main === module) main().catch(error => { console.error(error.message); process.exitCode = 1; });
module.exports = { files };
