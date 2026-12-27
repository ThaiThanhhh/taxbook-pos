const assert = require('node:assert/strict');
const { execFile } = require('node:child_process');
const { randomBytes, randomInt, randomUUID } = require('node:crypto');
const { readFile } = require('node:fs/promises');
const { resolve } = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { promisify } = require('node:util');
const { test } = require('node:test');
const { Client } = require('pg');
const { createApp } = require('../../dist/app.js');
const { FIREBASE_AUTH_VERIFIER } = require('../../dist/modules/auth/firebase-token.service.js');
const { PinService } = require('../../dist/modules/auth/pin.service.js');
const { SalesOfflineRoutingService } = require('../../dist/modules/sales/sales-offline-routing.service.js');

test('QA #104 and idempotency over NestJS and local PostgreSQL', async () => {
  assert.equal(process.env.NODE_ENV, 'test');
  const url = new URL(process.env.DATABASE_URL);
  assert.equal(url.hostname, '127.0.0.1');
  assert.equal(url.pathname, '/taxbook_sales_test');
  assert.equal(url.search, '');
  process.env.JWT_SECRET = randomBytes(32).toString('hex');
  process.env.AUTH_PIN_PEPPER = randomBytes(32).toString('hex');
  process.env.SALES_POSTING_V2 = 'false';

  const database = new Client({ connectionString: url.toString() });
  await database.connect();
  let app;
  try {
    const empty = await database.query('SELECT count(*)::int AS count FROM public.auth_accounts');
    assert.equal(empty.rows[0].count, 0, 'Use a freshly migrated QA database');
    const draftId = randomUUID();
    const version = 'qa104-' + draftId;
    const draft = JSON.parse(await readFile(resolve(__dirname,
      '../../../config/tax/fixtures/tax-params.2026.2-draft.fixture.json'), 'utf8'));
    await database.query(`INSERT INTO tax_param_set(id,version,effective_from,status,payload)
      VALUES ($1,$2,$3,'DRAFT_UNVERIFIED',$4::jsonb)`,
    [draftId, version, draft.effective_from, JSON.stringify({ ...draft, version })]);
    process.env.TAX_DEMO_ENABLED = 'true';
    process.env.TAX_DEMO_READ_VERSION = version;
    const pinService = new PinService();
    const proofClaims = new Map();
    const accounts = [];
    for (const suffix of ['1', '2']) {
      const phone = '000000000' + suffix;
      const household = 'qa104-' + randomUUID();
      const pin = String(randomInt(100000, 1000000));
      const hash = await pinService.hashPin(pin, process.env.AUTH_PIN_PEPPER);
      const proof = 'eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiJxYSJ9.' + randomBytes(24).toString('base64url');
      await database.query(`WITH account AS (
        INSERT INTO public.auth_accounts(phone,pin_hash,household_id,role,full_name,terms_accepted_at)
        VALUES ($1,$2,$3,'OWNER','QA Fixture',now()) RETURNING id
      ) INSERT INTO public.households(household_id,owner_account_id,owner_name)
        SELECT $3,id,'QA Fixture' FROM account`, [phone, hash, household]);
      proofClaims.set(proof, { uid: household, phone_number: '+84' + phone.slice(1) });
      accounts.push({ phone, pin, testProof: proof, household });
    }
    await database.query(`INSERT INTO public.sales_accounting_config(household_id,sector_code,time_zone)
      VALUES ($1,'GOODS_DISTRIBUTION','Asia/Ho_Chi_Minh')`, [accounts[0].household]);
    await database.query(`INSERT INTO public.products(id,household_id,name,unit,price_vnd,sector_code)
      VALUES ('p-001',$1,'QA Product','piece',45000,'GOODS_DISTRIBUTION')`, [accounts[0].household]);
    await database.query(`INSERT INTO public.inventory_balances(household_id,product_id,quantity)
      VALUES ($1,'p-001',10)`, [accounts[0].household]);

    app = await createApp();
    app.get(FIREBASE_AUTH_VERIFIER).verifyIdToken = async (proof, checkRevoked) => {
      assert.equal(checkRevoked, true);
      const claims = proofClaims.get(proof);
      if (!claims) throw Object.assign(new Error('Unknown test proof'), { code: 'auth/invalid-id-token' });
      await delay(1100); // The verifier requires auth_time to be strictly newer than the challenge.
      return { ...claims, auth_time: Math.floor(Date.now() / 1000), firebase: { sign_in_provider: 'phone' } };
    };
    await app.listen(0, '127.0.0.1');
    const base = (await app.getUrl()) + '/api/v1';
    const [a, b] = accounts;
    const routing = app.get(SalesOfflineRoutingService);
    const decide = routing.decide.bind(routing);
    routing.decide = (household, device, sale, receivedAt) => decide(household, device, sale,
      household === a.household && device === 'qa-bank' && sale.client_created_at === '2026-11-19T05:12:44Z'
        ? new Date('2026-11-19T05:13:44Z') : receivedAt);
    const qaEnv = { ...process.env, BACKEND_URL: base, QA_PHONE: a.phone, QA_PIN: a.pin,
      QA_FIREBASE_ID_TOKEN: a.testProof, QA_PHONE_B: b.phone, QA_PIN_B: b.pin, QA_FIREBASE_ID_TOKEN_B: b.testProof };
    const run = async (file, expected) => {
      // The child must run asynchronously so the local NestJS server can serve it.
      const result = await promisify(execFile)(process.env.QA_PYTHON || 'python',
        [resolve(__dirname, '../../../tests/acceptance', file)], { env: qaEnv }).catch(error => {
        process.stderr.write(error.stderr || '');
        throw new Error(file + ' exited with status ' + error.code);
      });
      const output = result.stderr;
      process.stdout.write(output);
      assert.match(output, new RegExp(`Ran ${expected} tests?`));
      assert.match(output.trimEnd(), /\nOK$/);
    };
    await run('test_dang_nhap_doi_changes.py', 7);
    for (const [account, key] of [[a, 'BACKEND_TOKEN'], [b, 'BACKEND_TOKEN_B']]) {
      const post = async (route, body) => {
        const response = await fetch(base + route, { method: 'POST',
          headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
        assert.equal(response.status, 200);
        return response.json();
      };
      const challenge = await post('/auth/login', { phone: account.phone, pin: account.pin });
      const session = await post('/auth/otp/verify', { challenge_id: challenge.challenge_id,
        firebase_id_token: account.testProof });
      qaEnv[key] = session.access_token;
    }
    await run('test_idempotency_phan_trang.py', 8);
  } finally {
    if (app) await app.close();
    await database.end();
  }
});
