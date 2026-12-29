import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import type { INestApplication } from '@nestjs/common';
import { sign } from 'jsonwebtoken';
import { createApp } from '../../app';
import { Database } from '../../common/database';
import { FIREBASE_AUTH_VERIFIER, type FirebaseAuthVerifier } from '../auth/firebase-token.service';
import { PaymentMethod } from '../sales/dto/sync-sales.dto';
import { SalesAccountingContextService } from '../sales/sales-accounting-context.service';
import { INDUSTRY_GROUPS } from '../tax/tax-parameter-config';

const postgres = process.env.DATABASE_URL ? describe : describe.skip;

postgres('Household sales accounting on PostgreSQL', () => {
  const secret = randomUUID();
  const draftId = randomUUID();
  const draftVersion = `household-six-${draftId}`;
  const identities = new Map<string, { phone: string; challenge: string }>();
  let database: Database;
  let app: INestApplication;
  let base: string;

  beforeAll(async () => {
    const url = new URL(process.env.DATABASE_URL!);
    expect(['localhost', '127.0.0.1']).toContain(url.hostname);
    expect(url.pathname).toBe('/taxbook_sales_test');
    Object.assign(process.env, { JWT_SECRET: secret, AUTH_PIN_PEPPER: 'a'.repeat(64), SALES_POSTING_V2: 'true',
      REPORTS_MODE: 'DEMO', TAX_DEMO_ENABLED: 'true', TAX_DEMO_READ_VERSION: draftVersion });
    database = new Database();
    expect((await database.query('SELECT current_database() AS db')).rows[0].db).toBe('taxbook_sales_test');
    const draft = JSON.parse(await readFile('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json', 'utf8'));
    await database.query(`INSERT INTO tax_param_set (id,version,effective_from,status,payload)
      VALUES ($1,$2,$3,'DRAFT_UNVERIFIED',$4::jsonb)`, [draftId, draftVersion, draft.effective_from, JSON.stringify({ ...draft, version: draftVersion })]);
    app = await createApp(database);
    app.get<FirebaseAuthVerifier>(FIREBASE_AUTH_VERIFIER).verifyIdToken = async proof => {
      const identity = identities.get(proof)!;
      expect(identity).toBeDefined();
      return { uid: identity.challenge, phone_number: '+84' + identity.phone.slice(1),
        auth_time: Math.floor(Date.now() / 1000) - 1, firebase: { sign_in_provider: 'phone' } };
    };
    await app.listen(0, '127.0.0.1');
    base = `${await app.getUrl()}/api/v1`;
  });

  afterAll(async () => { if (app) await app.close(); else await database?.onModuleDestroy(); });

  async function request(path: string, status: number, options: { bearer?: string; method?: string; body?: object; key?: string } = {}) {
    const response = await fetch(base + path, { method: options.method, headers: {
      ...(options.bearer ? { authorization: `Bearer ${options.bearer}` } : {}),
      ...(options.key ? { 'idempotency-key': options.key } : {}),
      ...(options.body ? { 'content-type': 'application/json' } : {}),
    }, body: options.body ? JSON.stringify(options.body) : undefined });
    const body = await response.json();
    expect({ status: response.status, error: status < 400 ? body.error : undefined }).toEqual({ status, error: undefined });
    return body;
  }

  async function register() {
    const { rows: [available] } = await database.query<{ phone: string }>(`SELECT '0000000'||lpad(n::text,3,'0') AS phone
      FROM generate_series(0,999) n WHERE NOT EXISTS (SELECT 1 FROM auth_accounts a WHERE a.phone='0000000'||lpad(n::text,3,'0'))
      ORDER BY n LIMIT 1`);
    const { phone } = available;
    const { challenge_id } = await request('/auth/register/start', 200, { method: 'POST', body: { phone } });
    const firebase_id_token = ['eyJhbGciOiJSUzI1NiJ9', Buffer.from(challenge_id).toString('base64url'), 'dGVzdC1zaWduYXR1cmU'].join('.');
    identities.set(firebase_id_token, { phone, challenge: challenge_id });
    await database.query(`UPDATE auth_registration_challenges SET created_at=statement_timestamp()-interval '10 seconds',
      expires_at=statement_timestamp()+interval '290 seconds' WHERE id=$1`, [challenge_id]);
    return request('/auth/register', 201, { method: 'POST', body: { phone, challenge_id, firebase_id_token,
      full_name: 'Sector QA fixture', pin: '126483', accepted_terms_at: new Date().toISOString() } });
  }

  test('registers and onboards all six sectors, then posts and reads Sales v2 by household', async () => {
    let previousBearer: string | undefined;
    for (const [index, sector] of INDUSTRY_GROUPS.entries()) {
      const registered = await register();
      const household = registered.household_id;
      const bearer = registered.access_token;
      const onboarding = { method: 'PUT', bearer, body: { shop_name: sector, sector_code: sector } };
      const setup = await request('/households/me/onboarding', 200, onboarding);
      expect(await request('/households/me/onboarding', 200, onboarding)).toEqual(setup);
      const config = await database.query('SELECT sector_code,time_zone FROM sales_accounting_config WHERE household_id=$1', [household]);
      expect(config.rows).toEqual([{ sector_code: sector, time_zone: 'Asia/Ho_Chi_Minh' }]);
      expect(await app.get(SalesAccountingContextService).resolve(household, {
        client_op_id: randomUUID(), local_seq: 1, client_created_at: new Date().toISOString(),
        items: [], payments: [{ method: PaymentMethod.CASH, amount_vnd: 1 }],
      })).toMatchObject({ sectorCode: sector });
      const fields = { name: sector, unit: 'item', price_vnd: 101 + index, sector_code: sector };
      const product = await request('/products', 201, { method: 'POST', bearer, body: fields });
      const sync = { method: 'POST', bearer, body: { device_id: randomUUID(), sales: [{ posting_version: 2,
        client_op_id: randomUUID(), local_seq: 1, client_created_at: new Date().toISOString(),
        items: [{ product_id: product.id, product_version: 1, qty: 1, unit_price_vnd: fields.price_vnd }],
        payments: [{ method: 'CASH', amount_vnd: fields.price_vnd }] }] } };
      const result = (await request('/sync/sales', 200, sync)).results[0];
      expect(result).toMatchObject({ status: 'SYNCED', duplicate: false });
      expect((await request('/sync/sales', 200, sync)).results[0].duplicate).toBe(true);
      const outbox = await database.query('SELECT invoice_id,amount_vnd::int FROM invoice_outbox WHERE household_id=$1 AND sale_id=$2',
        [household, result.sale_id]);
      expect(outbox.rows).toEqual([{ invoice_id: expect.any(String), amount_vnd: fields.price_vnd }]);
      const ledger = (await request('/ledger?type=REVENUE', 200, { bearer })).items;
      expect(ledger).toHaveLength(1);
      expect(ledger[0]).toMatchObject({ amount_vnd: fields.price_vnd, category: sector });
      const day = ledger[0].entry_date;
      expect(await request(`/reports/daily-profit?date=${day}`, 200, { bearer })).toMatchObject({ revenue_vnd: fields.price_vnd });
      const period = randomUUID();
      await database.query('INSERT INTO tax_period (id,household_id,label,start_date,end_date) VALUES ($1,$2,$3,$4,$4)', [period, household, sector, day]);
      expect(await request(`/tax/periods/${period}`, 200, { bearer })).toMatchObject({ ytd_revenue_vnd: fields.price_vnd });
      if (previousBearer) await request(`/tax/periods/${period}`, 404, { bearer: previousBearer });
      previousBearer = bearer;

      const { server_time } = await request('/sync/changes?since=2026-01-01T00:00:00Z', 200, { bearer });
      await request(`/products/${product.id}`, 404, { method: 'DELETE', bearer });
      await expect(database.query('DELETE FROM products WHERE household_id=$1 AND id=$2', [household, product.id]))
        .rejects.toMatchObject({ constraint: 'products_sales_history_restrict' });
      await request(`/products/${product.id}`, 200, { method: 'PUT', bearer, body: { ...fields, version: 1, is_active: false } });
      expect((await request(`/sync/changes?since=${encodeURIComponent(server_time)}`, 200, { bearer })).products)
        .toEqual([expect.objectContaining({ id: product.id, version: 2, is_active: false })]);
      expect((await database.query(`SELECT sector_code_snapshot, product_version_snapshot FROM sale_items
        WHERE product_id=$1`, [product.id])).rows).toEqual([{ sector_code_snapshot: sector, product_version_snapshot: 1 }]);
      expect((await database.query('SELECT version FROM product_revisions WHERE product_id=$1 ORDER BY version', [product.id])).rows)
        .toEqual([{ version: 1 }, { version: 2 }]);
      expect((await database.query('SELECT invoice_id,amount_vnd::int FROM invoice_outbox WHERE household_id=$1 AND sale_id=$2',
        [household, result.sale_id])).rows).toEqual(outbox.rows);
    }
  }, 30_000);

  test('rolls back onboarding when accounting rejects a write and rejects a different household identity', async () => {
    const registered = await register();
    const household = registered.household_id;
    const bearer = registered.access_token;
    const claims = JSON.parse(Buffer.from(bearer.split('.')[1], 'base64url').toString());
    const forgedScope = sign({ sub: claims.sub, role: 'OWNER', household_id: randomUUID() }, secret, {
      issuer: process.env.JWT_ISSUER ?? 'taxbook-pos', audience: process.env.JWT_AUDIENCE ?? 'taxbook-pos-api', expiresIn: '1m',
    });
    const input = { method: 'PUT', bearer, body: { shop_name: 'Rollback', sector_code: 'DIGITAL_CONTENT' } };
    await request('/households/me/onboarding', 404, { ...input, bearer: forgedScope });
    const constraint = `qa_${randomUUID().replaceAll('-', '')}`;
    expect(household).toMatch(/^[a-zA-Z0-9_-]+$/);
    await database.query(`ALTER TABLE sales_accounting_config ADD CONSTRAINT ${constraint} CHECK (household_id <> '${household}')`);
    try {
      await request('/households/me/onboarding', 500, input);
      expect(await request('/households/me', 200, { bearer })).toMatchObject({ household_setup_done: false });
    } finally { await database.query(`ALTER TABLE sales_accounting_config DROP CONSTRAINT ${constraint}`); }
    expect(await request('/households/me/onboarding', 200, input)).toMatchObject({ sector_code: 'DIGITAL_CONTENT' });
  });

  test('forward migration repairs an old completed household and preserves an existing timezone', async () => {
    const missing = await register();
    const configured = await register();
    const incomplete = await register();
    await database.query(`UPDATE households SET shop_name='Existing shop',sector_code='RENTAL_AGENT',onboarding_completed_at=now()
      WHERE household_id IN ($1,$2)`, [missing.household_id, configured.household_id]);
    await database.query(`INSERT INTO sales_accounting_config (household_id,sector_code,time_zone,configured_at)
      VALUES ($1,'SERVICE','UTC','2026-01-01T00:00:00Z')`, [configured.household_id]);
    const migration = await readFile('migrations/026_sales_accounting_six_sectors.sql', 'utf8');
    const read = () => database.query(`SELECT household_id,sector_code,time_zone,configured_at FROM sales_accounting_config
      WHERE household_id IN ($1,$2,$3) ORDER BY household_id`, [missing.household_id, configured.household_id, incomplete.household_id]);
    const before = (await read()).rows;
    await database.query(migration);
    const after = (await read()).rows;
    expect(after).toHaveLength(2);
    expect(after).toContainEqual(before[0]);
    expect(after).toContainEqual(expect.objectContaining({ household_id: missing.household_id,
      sector_code: 'RENTAL_AGENT', time_zone: 'Asia/Ho_Chi_Minh' }));
    await database.query(migration);
    expect((await read()).rows).toEqual(after);
  });
});
