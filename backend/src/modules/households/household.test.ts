import 'reflect-metadata';
import { after, before, test, mock } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
import type { INestApplication } from '@nestjs/common';
import type { QueryResultRow } from 'pg';
import { sign } from 'jsonwebtoken';
import request from 'supertest';
import { createApp } from '../../app';
import { Database, type SqlClient } from '../../common/database';
import { AuthService } from '../auth/auth.service';
import { FirebaseTokenService } from '../auth/firebase-token.service';
import { HouseholdService } from './household.service';

let db: PGlite;
let app: INestApplication;
const owner = randomUUID();
const other = randomUUID();
const third = randomUUID();
const secret = randomUUID();
const path = '/api/v1/households/me';
const body = {
  shop_name: '  Demo  ',
  address: '  Street  ',
  business_phone: '0900000000',
  sector_code: 'SERVICE',
};

function token(household_id = 'one', role = 'OWNER', sub: string = owner) {
  return sign({ household_id, role, sub }, secret, {
    issuer: process.env.JWT_ISSUER ?? 'taxbook-pos',
    audience: process.env.JWT_AUDIENCE ?? 'taxbook-pos-api',
    expiresIn: 900,
  });
}
function put(data: object, jwt = token()) {
  return request(app.getHttpServer())
    .put(path + '/onboarding')
    .auth(jwt, { type: 'bearer' })
    .send(data);
}
function get(jwt = token()) {
  return request(app.getHttpServer()).get(path).auth(jwt, { type: 'bearer' });
}

before(async () => {
  process.env.JWT_SECRET = secret;
  // Two in-memory instances only: preserve the migrations' current_database() checks.
  const bootstrap = new PGlite();
  await bootstrap.exec('CREATE DATABASE taxbook_sales_test');
  const loadDataDir = await bootstrap.dumpDataDir();
  await bootstrap.close();
  db = new PGlite({ loadDataDir, database: 'taxbook_sales_test' });
  for (const name of [
    '012_auth',
    '013_auth_firebase',
    '014_auth_registration_households',
    '015_household_other_sector',
  ]) {
    await db.exec(await readFile('migrations/' + name + '.sql', 'utf8'));
  }
  for (const [id, household, phone] of [
    [owner, 'one', '0900000001'],
    [other, 'two', '0900000002'],
    [third, 'three', '0900000003'],
  ]) {
    await db.query(
      `INSERT INTO auth_accounts(id, household_id, phone, pin_hash, role, full_name, terms_accepted_at)
      VALUES ($1,$2,$3,repeat('x',60),'OWNER','Demo Owner',now())`,
      [id, household, phone],
    );
    await db.query(
      `INSERT INTO households(household_id,owner_account_id,owner_name,tax_code)
      VALUES ($1,$2,'Demo Owner','1234567890')`,
      [household, id],
    );
  }
  const database = {
    transaction<T>(work: (tx: SqlClient) => Promise<T>) {
      return db.transaction((tx) =>
        work({
          query: <R extends QueryResultRow>(sql: string, values?: unknown[]) =>
            tx.query<R>(sql, values),
        }),
      );
    },
  } as Database;
  app = await createApp(database);
  await app.init();
});
after(async () => {
  await app?.close();
  await db?.close();
});

test('reads only the owner profile before setup', async () => {
  const { body: profile } = await get().expect(200);
  assert.deepEqual(profile, {
    household_id: 'one',
    owner_name: 'Demo Owner',
    shop_name: null,
    business_phone: null,
    address: null,
    tax_code: '1234567890',
    sector_code: null,
    household_setup_done: false,
    onboarding_completed_at: null,
    updated_at: profile.updated_at,
  });
});
test('requires bearer and account identity', async () => {
  await request(app.getHttpServer())
    .put(path + '/onboarding')
    .send(body)
    .expect(401);
  await get(token('one', 'OWNER', '')).expect(401);
});
test('rejects wrong role, cross-household read/write and missing profile', async () => {
  await put(body, token('one', 'ACCOUNTANT')).expect(403);
  await get(token('two')).expect(404);
  await put(body, token('two')).expect(404);
  await put(body, token('missing')).expect(404);
  await db.exec(
    "UPDATE auth_accounts SET role='STAFF' WHERE household_id='two'",
  );
  await put(body, token('two', 'OWNER', other)).expect(404);
  await db.exec(
    "UPDATE auth_accounts SET role='OWNER' WHERE household_id='two'",
  );
});
for (const invalid of [
  { shop_name: ' ' },
  { shop_name: 'x'.repeat(201) },
  { address: 'x'.repeat(501) },
  { business_phone: '1234567890' },
  { business_phone: '0123' },
  { sector_code: 'UNKNOWN' },
  { sector_code: null },
  ...[
    'household_id',
    'owner_account_id',
    'owner_name',
    'role',
    'onboarding_completed_at',
    'tax_code',
  ].map((key) => ({ [key]: 'fake' })),
]) {
  test(
    'rejects invalid input: ' + JSON.stringify(invalid).slice(0, 40),
    async () => {
      await put({ ...body, ...invalid }).expect(422);
    },
  );
}
test('rolls back a failure after UPDATE', async () => {
  await db.exec(`CREATE FUNCTION fail_setup() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN RAISE EXCEPTION 'simulated failure'; END $$;
    CREATE TRIGGER fail_setup AFTER UPDATE ON households FOR EACH ROW EXECUTE FUNCTION fail_setup()`);
  try {
    await assert.rejects(
      app
        .get(HouseholdService)
        .profile({ sub: owner, household_id: 'one', role: 'OWNER' }, body),
      /simulated failure/,
    );
  } finally {
    await db.exec('DROP TRIGGER fail_setup ON households');
  }
  assert.equal((await get().expect(200)).body.household_setup_done, false);
});
test('onboarding accepts OTHER as a configured sixth household sector', async () => {
  const { body: saved } = await put(
    { ...body, sector_code: 'OTHER' },
    token('three', 'OWNER', third),
  ).expect(200);
  assert.equal(saved.sector_code, 'OTHER');
  assert.equal(saved.household_setup_done, true);
});
test('normalizes blanks and serializes competing completions', async () => {
  const jwt = token('two', 'OWNER', other);
  const results = await Promise.all(
    ['First', 'Second'].map((shop_name) =>
      put({ ...body, shop_name, address: ' ', business_phone: '' }, jwt).expect(
        200,
      ),
    ),
  );
  assert.deepEqual(results[0].body, results[1].body);
  assert.equal(results[0].body.address, null);
  assert.equal(results[0].body.business_phone, null);
});
test('saves first completion, preserves tax code and never overwrites subsequent edits', async () => {
  const { body: saved } = await put(body).expect(200);
  assert.equal(saved.shop_name, 'Demo');
  assert.equal(saved.address, 'Street');
  assert.equal(saved.business_phone, body.business_phone);
  assert.equal(saved.sector_code, 'SERVICE');
  assert.equal(saved.tax_code, '1234567890');
  assert.ok(saved.onboarding_completed_at);
  assert.equal(saved.household_setup_done, true);
  assert.deepEqual((await put(body).expect(200)).body, saved);
  await db.exec(
    "UPDATE households SET shop_name='New' WHERE household_id='one'",
  );
  assert.deepEqual((await put(body).expect(200)).body, {
    ...saved,
    shop_name: 'New',
  });
});
test('OTP login reads completion from PostgreSQL with only Firebase mocked', async () => {
  const challenge = await db.query<{ id: string }>(
    `INSERT INTO auth_otp_challenges(account_id,expires_at)
    VALUES ($1,now()+interval '4 minutes') RETURNING id`,
    [owner],
  );
  mock.method(app.get(FirebaseTokenService), 'verify', async () => ({
    uid: 'test',
    phone: '0900000001',
    authenticated_at: new Date(),
  }));
  const result = await app.get(AuthService).verifyFirebaseOtp({
    challenge_id: challenge.rows[0].id,
    firebase_id_token: 'test',
  });
  assert.equal(result.user.householdSetupDone, true);
});
