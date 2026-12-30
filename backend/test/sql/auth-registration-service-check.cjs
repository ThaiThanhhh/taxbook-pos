const assert = require('node:assert/strict');
const { randomUUID, randomBytes } = require('node:crypto');
const { Client } = require('pg');

const { Database } =
  require('../../dist/common/database.js');

const { AuthRepository } =
  require('../../dist/modules/auth/auth.repository.js');

const { AuthRegistrationRepository } =
  require('../../dist/modules/auth/auth-registration.repository.js');

const { AuthRegistrationService } =
  require('../../dist/modules/auth/auth-registration.service.js');

const { AuthSessionRepository } =
  require('../../dist/modules/auth/auth-session.repository.js');

const { AuthTokenService } =
  require('../../dist/modules/auth/auth-token.service.js');

const { PinService } =
  require('../../dist/modules/auth/pin.service.js');

const { FirebaseTokenService } =
  require('../../dist/modules/auth/firebase-token.service.js');

async function main() {
  const url = new URL(process.env.DATABASE_URL);

  assert.equal(url.hostname, '127.0.0.1');
  assert.equal(url.port, '5432');
  assert.equal(url.pathname, '/taxbook_sales_test');

  process.env.AUTH_PIN_PEPPER =
    randomBytes(32).toString('hex');

  process.env.JWT_SECRET =
    randomBytes(48).toString('hex');

  const observer = new Client({
    connectionString: process.env.DATABASE_URL,
  });

  const database = new Database();
  const accounts = new AuthRepository(database);
  const registrations = new AuthRegistrationRepository();
  const sessions = new AuthSessionRepository();
  const pins = new PinService();
  const credentials = new AuthTokenService();

  const marker = 'registration-test-' + randomUUID();
  const fullName = 'Test Owner ' + randomUUID();
  const demoPin = String(123456);

  let phones = [];
  let activePhone;
  let calls = 0;
  let passed = 0;

  function pass(message) {
    console.log(`PASS ${++passed}: ${message}`);
  }

  function claims(phone = activePhone) {
    return {
      uid: 'demo-firebase-user',
      phone_number: '+84' + phone.slice(1),
      auth_time: Math.floor(Date.now() / 1000) - 1,
      firebase: {
        sign_in_provider: 'phone',
      },
    };
  }

  let behavior = async () => claims();

  const firebase = new FirebaseTokenService({
    async verifyIdToken(demoValue, checkRevoked) {
      assert.ok(demoValue);
      assert.equal(checkRevoked, true);
      calls++;
      return behavior();
    },
  });

  const service = new AuthRegistrationService(
    accounts,
    registrations,
    sessions,
    pins,
    firebase,
    credentials,
  );

  const status = (expected) => (error) =>
    error.getStatus?.() === expected;

  function start(phone) {
    return service.start({
      phone,
      device_id: marker,
    });
  }

  function payload(phone, challengeId) {
    return {
      phone,
      full_name: fullName,
      pin: demoPin,
      challenge_id: challengeId,
      firebase_id_token: 'demo-firebase-proof',
      accepted_terms_at: new Date().toISOString(),
      tax_code: '0123456789',
    };
  }

  async function age(id, seconds = 10) {
    await observer.query(
      `UPDATE auth_registration_challenges
       SET created_at = statement_timestamp()
         - make_interval(secs => $2::integer),
           expires_at = statement_timestamp()
         + make_interval(secs => 300 - $2::integer)
       WHERE id = $1 AND device_id = $3`,
      [id, seconds, marker],
    );
  }

  async function challengeRow(id) {
    return (
      await observer.query(
        'SELECT * FROM auth_registration_challenges WHERE id=$1',
        [id],
      )
    ).rows[0];
  }

  async function accountRow(phone) {
    return (
      await observer.query(
        'SELECT * FROM auth_accounts WHERE phone=$1',
        [phone],
      )
    ).rows[0];
  }

  async function sessionCount(accountId) {
    return (
      await observer.query(
        `SELECT count(*)::integer AS total
         FROM auth_sessions WHERE account_id=$1`,
        [accountId],
      )
    ).rows[0].total;
  }

  await observer.connect();

  try {
    const db = await observer.query(
      'SELECT current_database() AS name',
    );

    assert.equal(db.rows[0].name, 'taxbook_sales_test');

    const candidates = await observer.query(`
      SELECT p.phone
      FROM (
        SELECT '0000000' || lpad(i::text, 3, '0') AS phone
        FROM generate_series(100,999) AS g(i)
      ) p
      WHERE NOT EXISTS (
        SELECT 1 FROM auth_accounts a WHERE a.phone=p.phone
      )
      AND NOT EXISTS (
        SELECT 1 FROM auth_registration_challenges c
        WHERE c.phone=p.phone
      )
      ORDER BY p.phone
      LIMIT 3
    `);

    phones = candidates.rows.map((row) => row.phone);
    assert.equal(phones.length, 3);

    const [phone, rollbackPhone, concurrentPhone] = phones;
    activePhone = phone;

    const first = await start(phone);

    assert.equal(first.expiresIn, 300);
    assert.equal(first.resendAfter, 30);
    assert.equal(await accountRow(phone), undefined);

    pass('Start registration without creating account');

    await assert.rejects(
      () => start(phone),
      status(429),
    );

    pass('Reject repeated registration request');

    const before = calls;

    await assert.rejects(
      () => service.register(payload(phone, randomUUID())),
      status(401),
    );

    assert.equal(calls, before);

    pass('Reject unknown challenge before Firebase call');

    await age(first.challengeId);

    const future = payload(phone, first.challengeId);
    future.accepted_terms_at =
      new Date(Date.now() + 60000).toISOString();

    await assert.rejects(
      () => service.register(future),
      status(422),
    );

    pass('Reject future terms acceptance timestamp');

    behavior = async () => ({
      ...claims(),
      phone_number: '+84999999999',
    });

    await assert.rejects(
      () => service.register(payload(phone, first.challengeId)),
      status(401),
    );

    pass('Reject mismatched Firebase phone');

    behavior = async () => ({
      ...claims(),
      auth_time: Math.floor(Date.now() / 1000) - 60,
    });

    await assert.rejects(
      () => service.register(payload(phone, first.challengeId)),
      status(401),
    );

    pass('Reject stale Firebase authentication');

    behavior = async () => {
      throw new Error('DEMO_PROVIDER_UNAVAILABLE');
    };

    await assert.rejects(
      () => service.register(payload(phone, first.challengeId)),
      status(503),
    );

    assert.equal(
      (await challengeRow(first.challengeId)).consumed_at,
      null,
    );

    pass('Provider failure preserves registration challenge');

    behavior = async () => claims();

    const pair =
      await service.register(payload(phone, first.challengeId));

    const owner = await accountRow(phone);

    assert.ok(owner);
    assert.equal(owner.role, 'OWNER');
    assert.equal(owner.id, pair.accountId);
    assert.equal(owner.household_id, pair.householdId);
    assert.equal(await sessionCount(owner.id), 1);

    pass('Valid OTP creates owner and session');

    assert.notEqual(owner.pin_hash, demoPin);

    assert.equal(
      await pins.verifyPin(
        demoPin,
        owner.pin_hash,
        process.env.AUTH_PIN_PEPPER,
      ),
      true,
    );

    pass('PIN is hashed and verifiable');

    const household = (
      await observer.query(
        'SELECT * FROM households WHERE owner_account_id=$1',
        [owner.id],
      )
    ).rows[0];

    assert.equal(household.household_id, pair.householdId);
    assert.equal(household.onboarding_completed_at, null);
    assert.equal(household.tax_code, '0123456789');

    assert.ok(pair.accessValue);
    assert.ok(pair.refreshValue);

    const session = (
      await observer.query(
        'SELECT * FROM auth_sessions WHERE account_id=$1',
        [owner.id],
      )
    ).rows[0];

    assert.equal(
      session.refresh_token_hash,
      credentials.hashRefreshCredential(pair.refreshValue),
    );

    pass('Household pending onboarding and refresh hash persisted');

    await assert.rejects(
      () => service.register(payload(phone, first.challengeId)),
      status(401),
    );

    pass('Reject registration challenge replay');

    await age(first.challengeId, 40);

    const duplicate = await start(phone);
    await age(duplicate.challengeId);

    await assert.rejects(
      () => service.register(payload(phone, duplicate.challengeId)),
      status(409),
    );

    assert.equal(await sessionCount(owner.id), 1);

    pass('Reject duplicate account registration');

    activePhone = rollbackPhone;

    const rollback = await start(rollbackPhone);
    await age(rollback.challengeId);

    const originalIssue = credentials.issueAccessCredential;

    credentials.issueAccessCredential = () => {
      throw new Error('TEST_REGISTRATION_JWT_ROLLBACK');
    };

    try {
      await assert.rejects(
        () => service.register(
          payload(rollbackPhone, rollback.challengeId),
        ),
        /TEST_REGISTRATION_JWT_ROLLBACK/,
      );
    } finally {
      credentials.issueAccessCredential = originalIssue;
    }

    assert.equal(await accountRow(rollbackPhone), undefined);
    assert.equal(
      (await challengeRow(rollback.challengeId)).consumed_at,
      null,
    );

    pass('Rollback registration when JWT issuance fails');

    activePhone = concurrentPhone;

    const concurrent = await start(concurrentPhone);
    await age(concurrent.challengeId);

    const results = await Promise.allSettled([
      service.register(payload(concurrentPhone, concurrent.challengeId)),
      service.register(payload(concurrentPhone, concurrent.challengeId)),
    ]);

    assert.equal(
      results.filter((r) => r.status === 'fulfilled').length,
      1,
    );

    const concurrentOwner = await accountRow(concurrentPhone);

    assert.equal(await sessionCount(concurrentOwner.id), 1);

    pass('Concurrent registration creates only one owner and session');

    assert.equal(passed, 14);

    console.log('AUTH REGISTRATION SERVICE: 14/14 PASS');
  } finally {
    try {
      await observer.query('BEGIN');

      const owned = await observer.query(
        `SELECT id FROM auth_accounts
         WHERE full_name=$1 AND phone=ANY($2::text[])`,
        [fullName, phones],
      );

      const ids = owned.rows.map((row) => row.id);

      await observer.query(
        'DELETE FROM auth_sessions WHERE account_id=ANY($1::uuid[])',
        [ids],
      );

      await observer.query(
        'DELETE FROM households WHERE owner_account_id=ANY($1::uuid[])',
        [ids],
      );

      await observer.query(
        'DELETE FROM auth_accounts WHERE id=ANY($1::uuid[])',
        [ids],
      );

      await observer.query(
        'DELETE FROM auth_registration_challenges WHERE device_id=$1',
        [marker],
      );

      await observer.query('COMMIT');

      console.log('TEST FIXTURE CLEANUP SUCCESS');
    } catch (error) {
      await observer.query('ROLLBACK');
      throw error;
    } finally {
      await observer.end();
      await database.onModuleDestroy();
    }
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
