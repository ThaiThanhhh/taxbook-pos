const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { Client } = require('pg');

const { Database } =
  require('../../dist/common/database.js');

const { AuthRepository } =
  require('../../dist/modules/auth/auth.repository.js');

const { AuthChallengeRepository } =
  require('../../dist/modules/auth/auth-challenge.repository.js');

const { AuthSessionRepository } =
  require('../../dist/modules/auth/auth-session.repository.js');

const { AuthTokenService } =
  require('../../dist/modules/auth/auth-token.service.js');

const { PinService } =
  require('../../dist/modules/auth/pin.service.js');

const { FirebaseTokenService } =
  require('../../dist/modules/auth/firebase-token.service.js');

const { AuthService } =
  require('../../dist/modules/auth/auth.service.js');

function expectStatus(status) {
  return (error) => {
    assert.equal(error.getStatus(), status);
    return true;
  };
}

async function main() {
  if (!process.env.DATABASE_URL) {
    throw new Error('DATABASE_URL is required');
  }

  const url = new URL(process.env.DATABASE_URL);

  if (
    url.hostname !== '127.0.0.1' ||
    url.port !== '5432' ||
    url.pathname !== '/taxbook_sales_test'
  ) {
    throw new Error('WRONG DATABASE');
  }

  process.env.AUTH_PIN_PEPPER = 'a'.repeat(64);

  process.env.JWT_SECRET =
    'test-auth-service-signing-key-not-production';

  process.env.JWT_ISSUER = 'taxbook-pos';
  process.env.JWT_AUDIENCE = 'taxbook-pos-api';

  const observer = new Client({
    connectionString: process.env.DATABASE_URL,
  });

  await observer.connect();

  const database = new Database();
  const accounts = new AuthRepository(database);
  const challenges = new AuthChallengeRepository();
  const sessions = new AuthSessionRepository();
  const credentials = new AuthTokenService();
  const pins = new PinService();

  const marker = 'auth-service-test-' + randomUUID();

  const correctPin = '126483';
  const wrongPin = '987654';

  let accountId;
  let phone;
  let missingPhone;
  let verificationCalls = 0;
  let passed = 0;

  function pass(message) {
    passed++;
    console.log(`PASS ${passed}: ${message}`);
  }

  function validClaims() {
    return {
      uid: 'test-firebase-user',
      phone_number: '+84' + phone.slice(1),
      auth_time: Math.floor(Date.now() / 1000) - 1,
      firebase: {
        sign_in_provider: 'phone',
      },
    };
  }

  let providerBehavior = async () => validClaims();

  const firebase = new FirebaseTokenService({
    async verifyIdToken(demoInput, checkRevoked) {
      assert.equal(checkRevoked, true);
      assert.ok(demoInput);

      verificationCalls++;

      return providerBehavior();
    },
  });

  const auth = new AuthService(
    accounts,
    challenges,
    sessions,
    pins,
    firebase,
    credentials,
  );

  const demoFirebaseInput = 'demo-firebase-proof';

  function login(pin = correctPin) {
    return auth.login({
      phone,
      pin,
      device_id: 'test-auth-device',
    });
  }

  function verifyOtp(challengeId) {
    return auth.verifyFirebaseOtp({
      challenge_id: challengeId,
      firebase_id_token: demoFirebaseInput,
    });
  }

  function refresh(demoRefreshValue) {
    return auth.refresh({
      refresh_token: demoRefreshValue,
    });
  }

  async function accountRow() {
    const result = await observer.query(
      `
      SELECT *
      FROM public.auth_accounts
      WHERE id = $1
      `,
      [accountId],
    );

    return result.rows[0];
  }

  async function challengeRow(id) {
    const result = await observer.query(
      `
      SELECT *
      FROM public.auth_otp_challenges
      WHERE id = $1
      `,
      [id],
    );

    return result.rows[0];
  }

  async function sessionCount() {
    const result = await observer.query(
      `
      SELECT count(*)::integer AS total
      FROM public.auth_sessions
      WHERE account_id = $1
      `,
      [accountId],
    );

    return result.rows[0].total;
  }

  async function sessionByCredential(value) {
    const digest =
      credentials.hashRefreshCredential(value);

    const result = await observer.query(
      `
      SELECT *
      FROM public.auth_sessions
      WHERE account_id = $1
        AND refresh_token_hash = $2
      `,
      [accountId, digest],
    );

    return result.rows[0];
  }

  async function backdateChallenge(id) {
    await observer.query(
      `
      UPDATE public.auth_otp_challenges

      SET created_at =
        statement_timestamp() - INTERVAL '10 seconds',

          expires_at =
        statement_timestamp() + INTERVAL '290 seconds'

      WHERE id = $1
        AND account_id = $2
        AND consumed_at IS NULL
        AND revoked_at IS NULL
      `,
      [id, accountId],
    );
  }

  try {
    const available = await observer.query(`
      SELECT
        '0000000' || lpad(n::text, 3, '0') AS phone

      FROM generate_series(0, 999) AS n

      WHERE NOT EXISTS (
        SELECT 1
        FROM public.auth_accounts a
        WHERE a.phone =
          '0000000' || lpad(n::text, 3, '0')
      )

      ORDER BY n
      LIMIT 2
    `);

    assert.equal(available.rows.length, 2);

    phone = available.rows[0].phone;
    missingPhone = available.rows[1].phone;

    const pinHash = await pins.hashPin(
      correctPin,
      process.env.AUTH_PIN_PEPPER,
    );

    const fullName = 'Test Household Owner';
    const created = await observer.query(
      `
      WITH owner_account AS (
        INSERT INTO public.auth_accounts (
          phone, pin_hash, household_id, role, full_name, terms_accepted_at
        )
        VALUES ($1, $2, $3, 'OWNER', $4, NOW())
        RETURNING id, household_id, full_name
      )
      INSERT INTO public.households (household_id, owner_account_id, owner_name)
      SELECT household_id, id, full_name FROM owner_account
      RETURNING owner_account_id AS id
      `,
      [phone, pinHash, marker, fullName],
    );

    accountId = created.rows[0].id;

    // TEST 1: Unknown account.

    await assert.rejects(
      auth.login({
        phone: missingPhone,
        pin: correctPin,
      }),
      expectStatus(401),
    );

    pass('Reject unknown account');

    // TEST 2: Wrong PIN must persist failed attempt.

    await assert.rejects(
      login(wrongPin),
      expectStatus(401),
    );

    assert.equal(
      (await accountRow()).failed_login_count,
      1,
    );

    assert.equal(await sessionCount(), 0);

    pass('Commit failed PIN attempt');

    // TEST 3: Fifth failed PIN locks account.

    for (let i = 0; i < 4; i++) {
      await assert.rejects(
        login(wrongPin),
        expectStatus(401),
      );
    }

    const locked = await accountRow();

    assert.equal(locked.failed_login_count, 5);

    assert.ok(locked.locked_until);

    assert.equal(
      locked.locked_until.getTime() -
        locked.updated_at.getTime(),
      300000,
    );

    pass('Lock account for 5 minutes on fifth failure');

    // TEST 4: Correct PIN while locked.

    await assert.rejects(
      login(),
      expectStatus(401),
    );

    assert.equal(
      (await accountRow()).failed_login_count,
      5,
    );

    pass('Reject correct PIN while account is locked');

    // TEST 5: Login after lock expiration.

    await observer.query(
      `
      UPDATE public.auth_accounts

      SET locked_until =
        statement_timestamp() - INTERVAL '1 second'

      WHERE id = $1
      `,
      [accountId],
    );

    const first = await login();

    assert.equal(first.expiresIn, 300);
    assert.ok(first.challengeId);

    assert.equal(
      (await accountRow()).failed_login_count,
      0,
    );

    assert.equal(
      (await accountRow()).locked_until,
      null,
    );

    assert.equal(await sessionCount(), 0);

    pass('Successful PIN resets lock and creates challenge only');

    // TEST 6: Revoke previous challenge.

    const current = await login();

    assert.notEqual(
      current.challengeId,
      first.challengeId,
    );

    assert.ok(
      (await challengeRow(first.challengeId)).revoked_at,
    );

    const callsBefore = verificationCalls;

    await assert.rejects(
      verifyOtp(first.challengeId),
      expectStatus(401),
    );

    assert.equal(
      verificationCalls,
      callsBefore,
    );

    pass('Replace old challenge and reject it before Firebase call');

    await backdateChallenge(current.challengeId);

    // TEST 7: Wrong Firebase provider.

    providerBehavior = async () => ({
      ...validClaims(),
      firebase: {
        sign_in_provider: 'password',
      },
    });

    await assert.rejects(
      verifyOtp(current.challengeId),
      expectStatus(401),
    );

    assert.equal(
      (await challengeRow(current.challengeId)).consumed_at,
      null,
    );

    pass('Reject non-phone Firebase provider');

    // TEST 8: Wrong Firebase phone.

    providerBehavior = async () => ({
      ...validClaims(),
      phone_number: '+84999999999',
    });

    await assert.rejects(
      verifyOtp(current.challengeId),
      expectStatus(401),
    );

    assert.equal(await sessionCount(), 0);

    pass('Reject mismatched Firebase phone');

    // TEST 9: Firebase provider unavailable.

    providerBehavior = async () => {
      throw new Error('Test network unavailable');
    };

    await assert.rejects(
      verifyOtp(current.challengeId),
      expectStatus(503),
    );

    assert.equal(
      (await challengeRow(current.challengeId)).consumed_at,
      null,
    );

    pass('Provider failure does not consume OTP challenge');

    // TEST 10: Successful Firebase OTP.

    providerBehavior = async () => validClaims();

    const authenticated =
      await verifyOtp(current.challengeId);

    assert.equal(
      authenticated.accountId,
      accountId,
    );

    assert.equal(authenticated.householdId, marker);
    assert.deepEqual(authenticated.user, {
      id: accountId,
      phone,
      full_name: fullName,
      role: 'OWNER',
      householdSetupDone: false,
    });
    assert.equal(authenticated.role, 'OWNER');

    assert.ok(authenticated.accessValue);
    assert.ok(authenticated.refreshValue);

    assert.ok(
      (await challengeRow(current.challengeId)).consumed_at,
    );

    const firstSession = await sessionByCredential(
      authenticated.refreshValue,
    );

    assert.ok(firstSession);
    assert.equal(firstSession.device_id, 'test-auth-device');

    assert.equal(await sessionCount(), 1);

    pass('Consume valid OTP and create session atomically');

    // TEST 11: OTP replay.

    await assert.rejects(
      verifyOtp(current.challengeId),
      expectStatus(401),
    );

    assert.equal(await sessionCount(), 1);

    pass('Reject OTP replay without creating another session');

    // TEST 12: Successful refresh rotation.

    const rotated = await refresh(
      authenticated.refreshValue,
    );
    assert.equal(Object.hasOwn(rotated, 'user'), false);

    const replacement = await sessionByCredential(
      rotated.refreshValue,
    );

    assert.ok(replacement);

    assert.notEqual(
      rotated.refreshValue,
      authenticated.refreshValue,
    );

    assert.equal(
      replacement.family_id,
      firstSession.family_id,
    );

    assert.equal(
      replacement.expires_at.getTime(),
      firstSession.expires_at.getTime(),
    );

    const consumed = await sessionByCredential(
      authenticated.refreshValue,
    );

    assert.ok(consumed.consumed_at);

    assert.equal(await sessionCount(), 2);

    pass('Refresh rotates session and preserves expiration');

    // TEST 13: Refresh replay revokes family permanently.

    await assert.rejects(
      refresh(authenticated.refreshValue),
      expectStatus(401),
    );

    assert.ok(
      (
        await sessionByCredential(
          rotated.refreshValue,
        )
      ).revoked_at,
    );

    await assert.rejects(
      refresh(rotated.refreshValue),
      expectStatus(401),
    );

    assert.equal(await sessionCount(), 2);

    pass('Refresh replay revocation survives transaction commit');

    // TEST 14: Malformed refresh credential.

    await assert.rejects(
      refresh('demo-malformed'),
      expectStatus(401),
    );

    assert.equal(await sessionCount(), 2);

    pass('Reject malformed refresh credential');

    // TEST 15: Challenge changes during Firebase request.

    const racingChallenge = await login();

    await backdateChallenge(
      racingChallenge.challengeId,
    );

    let replacementChallenge;

    providerBehavior = async () => {
      replacementChallenge = await login();
      return validClaims();
    };

    await assert.rejects(
      verifyOtp(racingChallenge.challengeId),
      expectStatus(401),
    );

    assert.ok(replacementChallenge);

    assert.ok(
      (
        await challengeRow(
          racingChallenge.challengeId,
        )
      ).revoked_at,
    );

    assert.equal(await sessionCount(), 2);

    pass('Recheck challenge after Firebase verification');

    // TEST 16: JWT issuance failure rolls back consumption.

    providerBehavior = async () => validClaims();

    await backdateChallenge(
      replacementChallenge.challengeId,
    );

    const demoSigningKey = process.env.JWT_SECRET;

    try {
      delete process.env.JWT_SECRET;

      await assert.rejects(
        verifyOtp(
          replacementChallenge.challengeId,
        ),
        /JWT signing configuration is invalid/,
      );
    } finally {
      process.env.JWT_SECRET = demoSigningKey;
    }

    assert.equal(
      (
        await challengeRow(
          replacementChallenge.challengeId,
        )
      ).consumed_at,
      null,
    );

    assert.equal(await sessionCount(), 2);

    const retried = await verifyOtp(
      replacementChallenge.challengeId,
    );

    assert.ok(retried.accessValue);
    assert.equal(await sessionCount(), 3);

    pass('Rollback OTP consumption when JWT issuance fails');

    // TEST 17: Concurrent OTP verification.

    const parallelChallenge = await login();

    await backdateChallenge(
      parallelChallenge.challengeId,
    );

    let arrivals = 0;
    let release;

    const gate = new Promise((resolve) => {
      release = resolve;
    });

    providerBehavior = async () => {
      arrivals++;

      if (arrivals === 2) {
        release();
      }

      let timer;

      try {
        await Promise.race([
          gate,
          new Promise((_, reject) => {
            timer = setTimeout(
              () => reject(
                new Error('Test concurrency timeout'),
              ),
              10000,
            );
          }),
        ]);

        return validClaims();
      } finally {
        clearTimeout(timer);
      }
    };

    const results = await Promise.allSettled([
      verifyOtp(parallelChallenge.challengeId),
      verifyOtp(parallelChallenge.challengeId),
    ]);

    const successful = results.filter(
      (result) => result.status === 'fulfilled',
    );

    const rejected = results.filter(
      (result) => result.status === 'rejected',
    );

    assert.equal(successful.length, 1);
    assert.equal(rejected.length, 1);

    assert.equal(
      rejected[0].reason.getStatus(),
      401,
    );

    assert.equal(await sessionCount(), 4);

    pass('Concurrent OTP verification creates only one session');

    assert.equal(passed, 17);

    console.log('AUTH SERVICE: 17/17 PASS');
  } finally {
    try {
      if (accountId) {
        await observer.query('BEGIN');

        try {
          await observer.query(
            `
            DELETE FROM public.auth_otp_challenges c
            USING public.auth_accounts a
            WHERE c.account_id = a.id
              AND a.id = $1
              AND a.household_id = $2
            `,
            [accountId, marker],
          );

          await observer.query(
            `
            DELETE FROM public.auth_sessions s
            USING public.auth_accounts a
            WHERE s.account_id = a.id
              AND a.id = $1
              AND a.household_id = $2
            `,
            [accountId, marker],
          );

          await observer.query(
            `
            DELETE FROM public.households
            WHERE owner_account_id = $1
              AND household_id = $2
            `,
            [accountId, marker],
          );

          await observer.query(
            `
            DELETE FROM public.auth_accounts
            WHERE id = $1
              AND household_id = $2
            `,
            [accountId, marker],
          );

          await observer.query('COMMIT');

          console.log('TEST FIXTURE CLEANUP SUCCESS');
        } catch (error) {
          await observer.query('ROLLBACK');
          throw error;
        }
      }
    } finally {
      await observer.end();
      await database.onModuleDestroy();
    }
  }
}

main().catch((error) => {
  console.error('AUTH SERVICE TEST FAILED');
  console.error(error);
  process.exitCode = 1;
});
