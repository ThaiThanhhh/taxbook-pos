const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { Client } = require('pg');

const { createApp } =
  require('../../dist/app.js');

const { PinService } =
  require('../../dist/modules/auth/pin.service.js');

const { AuthTokenService } =
  require('../../dist/modules/auth/auth-token.service.js');

const { FIREBASE_AUTH_VERIFIER } =
  require('../../dist/modules/auth/firebase-token.service.js');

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

  process.env.JWT_SECRET =
    'test-auth-http-signing-key-not-production';

  process.env.JWT_ISSUER = 'taxbook-pos';
  process.env.JWT_AUDIENCE = 'taxbook-pos-api';
  process.env.AUTH_PIN_PEPPER = 'a'.repeat(64);

  delete process.env.FIREBASE_PROJECT_ID;
  delete process.env.FIREBASE_AUTH_EMULATOR_HOST;

  const observer = new Client({
    connectionString: process.env.DATABASE_URL,
  });

  await observer.connect();

  const marker = 'auth-http-test-' + randomUUID();

  const pins = new PinService();
  const credentials = new AuthTokenService();

  const correctPin = '126483';

  let app;
  let accountId;
  let phone;
  let passed = 0;

  function pass(message) {
    passed++;
    console.log(`PASS ${passed}: ${message}`);
  }

  const demoFirebaseProof = [
    'eyJhbGciOiJSUzI1NiJ9',
    'eyJzdWIiOiJ0ZXN0LXVzZXIifQ',
    'dGVzdC1zaWduYXR1cmU',
  ].join('.');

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
      LIMIT 1
    `);

    assert.equal(available.rows.length, 1);

    phone = available.rows[0].phone;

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

    app = await createApp();

    await app.listen(0, '127.0.0.1');

    const base = (await app.getUrl()) + '/api/v1';

    async function request(
      path,
      body,
      demoAccessValue,
    ) {
      const headers = {};

      if (body !== undefined) {
        headers['content-type'] = 'application/json';
      }

      if (demoAccessValue) {
        headers.authorization =
          'Bearer ' + demoAccessValue;
      }

      const response = await fetch(
        base + path,
        {
          method:
            body === undefined ? 'GET' : 'POST',

          headers,

          body:
            body === undefined
              ? undefined
              : JSON.stringify(body),
        },
      );

      const raw = await response.text();

      const contentType =
        response.headers.get('content-type') ?? '';

      return {
        status: response.status,

        body: contentType.includes('application/json')
          ? JSON.parse(raw)
          : raw,

        cacheControl:
          response.headers.get('cache-control'),
      };
    }

    function refresh(demoRefreshValue) {
      return request('/auth/refresh', {
        refresh_token: demoRefreshValue,
      });
    }

    function logout(demoRefreshValue) {
      return request('/auth/logout', {
        refresh_token: demoRefreshValue,
      });
    }

    function verifyOtp(challengeId) {
      return request('/auth/otp/verify', {
        challenge_id: challengeId,
        firebase_id_token: demoFirebaseProof,
      });
    }

    // TEST 1: Full backend starts without Firebase configuration.

    const root = await request('/');

    assert.equal(root.status, 200);
    assert.equal(root.body, 'Hello World!');

    pass('Backend starts without Firebase configuration');

    // TEST 2: Validate PIN format.

    const invalidPin = await request('/auth/login', {
      phone,
      pin: '123',
    });

    assert.equal(invalidPin.status, 422);

    pass('Reject invalid PIN format');

    // TEST 3: Reject caller-supplied role.

    const invalidRole = await request('/auth/login', {
      phone,
      pin: correctPin,
      role: 'ADMIN',
    });

    assert.equal(invalidRole.status, 422);

    pass('Reject unexpected role field');

    // TEST 4: Invalid credentials.

    const wrongPin = await request('/auth/login', {
      phone,
      pin: '987654',
    });

    assert.equal(wrongPin.status, 401);

    assert.equal(
      wrongPin.body.error.code,
      'UNAUTHENTICATED',
    );

    pass('Return HTTP 401 for invalid credentials');

    // TEST 5: Valid PIN returns OTP challenge only.

    const login = await request('/auth/login', {
      phone,
      pin: correctPin,
      device_id: 'test-http-device',
    });

    assert.equal(login.status, 200);
    assert.equal(login.body.otp_required, true);
    assert.equal(login.body.expires_in, 300);

    assert.ok(login.body.challenge_id);

    assert.equal(
      Object.hasOwn(login.body, 'access_token'),
      false,
    );

    assert.equal(
      Object.hasOwn(login.body, 'refresh_token'),
      false,
    );

    assert.equal(login.cacheControl, 'no-store');

    const challengeId = login.body.challenge_id;

    pass('Login returns challenge without access credentials');

    // TEST 6: Reject legacy OTP payload.

    const invalidOtp = await request('/auth/otp/verify', {
      phone,
      otp: '123456',
    });

    assert.equal(invalidOtp.status, 422);

    pass('Reject OTP payload without Firebase proof');

    // Prepare deterministic Firebase authentication time.

    await observer.query(
      `
      UPDATE public.auth_otp_challenges

      SET created_at =
        statement_timestamp() - INTERVAL '10 seconds',

          expires_at =
        statement_timestamp() + INTERVAL '290 seconds'

      WHERE id = $1
        AND account_id = $2
      `,
      [challengeId, accountId],
    );

    // TEST 7: Missing Firebase config fails only OTP request.

    const firebaseUnavailable =
      await verifyOtp(challengeId);

    assert.equal(
      firebaseUnavailable.status,
      503,
    );

    const activeChallenge = await observer.query(
      `
      SELECT consumed_at
      FROM public.auth_otp_challenges
      WHERE id = $1
      `,
      [challengeId],
    );

    assert.equal(
      activeChallenge.rows[0].consumed_at,
      null,
    );

    pass('Missing Firebase config returns 503 without consuming challenge');

    // TEST 8: Replace verifier in this test process only.

    const verifier = app.get(
      FIREBASE_AUTH_VERIFIER,
    );

    verifier.verifyIdToken = async (
      demoInput,
      checkRevoked,
    ) => {
      assert.equal(demoInput, demoFirebaseProof);
      assert.equal(checkRevoked, true);

      return {
        uid: 'test-http-firebase-user',
        phone_number: '+84' + phone.slice(1),

        auth_time:
          Math.floor(Date.now() / 1000) - 1,

        firebase: {
          sign_in_provider: 'phone',
        },
      };
    };

    const verified = await verifyOtp(challengeId);

    assert.equal(verified.status, 200);
    assert.ok(verified.body.access_token);
    assert.ok(verified.body.refresh_token);
    assert.equal(verified.body.expires_in, 900);
    assert.equal(verified.body.role, 'OWNER');
    assert.equal(verified.body.household_id, marker);
    assert.deepEqual(verified.body.user, {
      id: accountId,
      phone,
      full_name: fullName,
      role: 'OWNER',
      householdSetupDone: false,
    });
    assert.equal(verified.cacheControl, 'no-store');

    pass('Verify OTP and return HTTP authentication response');

    // TEST 9: JWT works with existing Ledger Guard.

    const ledger = await request(
      '/ledger',
      undefined,
      verified.body.access_token,
    );

    assert.equal(ledger.status, 200);

    const unauthorized = await request('/ledger');

    assert.equal(unauthorized.status, 401);

    pass('Issued JWT authorizes Ledger while unauthenticated access is rejected');

    // TEST 10: OTP challenge cannot be reused.

    const replayOtp = await verifyOtp(challengeId);

    assert.equal(replayOtp.status, 401);

    pass('Reject OTP challenge replay over HTTP');

    // TEST 11: Refresh rotation over HTTP.

    const rotated = await refresh(
      verified.body.refresh_token,
    );

    assert.equal(rotated.status, 200);

    assert.notEqual(
      rotated.body.refresh_token,
      verified.body.refresh_token,
    );

    assert.equal(rotated.body.household_id, marker);
    assert.equal(Object.hasOwn(rotated.body, 'user'), false);
    assert.equal(rotated.cacheControl, 'no-store');

    pass('Rotate refresh credential over HTTP');

    // TEST 12: Logout revokes only the selected session family.

    const loggedOut = await logout(
      rotated.body.refresh_token,
    );

    assert.equal(loggedOut.status, 204);
    assert.equal(loggedOut.body, '');
    assert.equal(loggedOut.cacheControl, 'no-store');

    const loggedOutAgain = await logout(
      rotated.body.refresh_token,
    );

    assert.equal(loggedOutAgain.status, 204);

    const unknownLogout = await logout(
      credentials.createRefreshCredential().raw,
    );

    assert.equal(unknownLogout.status, 204);

    const postLogoutRefresh = await refresh(
      rotated.body.refresh_token,
    );

    assert.equal(postLogoutRefresh.status, 401);

    const accessAfterLogout = await request(
      '/ledger',
      undefined,
      rotated.body.access_token,
    );

    assert.equal(accessAfterLogout.status, 200);

    pass('Logout is idempotent and revokes the selected family');

    // TEST 13: Replay revocation persists.

    const refreshReplay = await refresh(
      verified.body.refresh_token,
    );

    assert.equal(refreshReplay.status, 401);

    const replacementRejected = await refresh(
      rotated.body.refresh_token,
    );

    assert.equal(replacementRejected.status, 401);

    const digest =
      credentials.hashRefreshCredential(
        rotated.body.refresh_token,
      );

    const revoked = await observer.query(
      `
      SELECT revoked_at
      FROM public.auth_sessions
      WHERE account_id = $1
        AND refresh_token_hash = $2
      `,
      [accountId, digest],
    );

    assert.ok(revoked.rows[0].revoked_at);

    pass('Refresh replay revokes replacement session permanently');

    // TEST 13: Refresh input validation.

    const malformed = await refresh(
      'demo-malformed',
    );

    assert.equal(malformed.status, 401);

    const missing = await request(
      '/auth/refresh',
      {},
    );

    assert.equal(missing.status, 422);

    const missingLogout = await request(
      '/auth/logout',
      {},
    );

    assert.equal(missingLogout.status, 422);

    pass('Reject malformed refresh and missing logout credential');

    assert.equal(passed, 14);

    console.log('AUTH HTTP INTEGRATION: 14/14 PASS');
  } finally {
    try {
      if (app) {
        await app.close();
      }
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
      }
    }
  }
}

main().catch((error) => {
  console.error('AUTH HTTP TEST FAILED');
  console.error(error);
  process.exitCode = 1;
});
