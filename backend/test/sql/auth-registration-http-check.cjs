const assert = require('node:assert/strict');
const { randomUUID, randomBytes } = require('node:crypto');
const { Client } = require('pg');

const { createApp } = require('../../dist/app.js');

const { FIREBASE_AUTH_VERIFIER } =
  require('../../dist/modules/auth/firebase-token.service.js');

async function main() {
  const url = new URL(process.env.DATABASE_URL);

  assert.equal(url.hostname, '127.0.0.1');
  assert.equal(url.port, '5432');
  assert.equal(url.pathname, '/taxbook_sales_test');

  process.env.JWT_SECRET = randomBytes(48).toString('hex');
  process.env.AUTH_PIN_PEPPER = randomBytes(32).toString('hex');

  delete process.env.FIREBASE_PROJECT_ID;
  delete process.env.FIREBASE_AUTH_EMULATOR_HOST;

  const observer = new Client({
    connectionString: process.env.DATABASE_URL,
  });

  const marker = 'registration-http-' + randomUUID();
  const fullName = 'Test HTTP Owner ' + randomUUID();
  const demoPin = String(123456);

  const demoFirebaseProof = [
    'eyJhbGciOiJSUzI1NiJ9',
    'eyJzdWIiOiJ0ZXN0LXVzZXIifQ',
    'dGVzdC1zaWduYXR1cmU',
  ].join('.');

  let app;
  let phone;
  let passed = 0;

  function pass(message) {
    console.log(`PASS ${++passed}: ${message}`);
  }

  await observer.connect();

  try {
    const db = await observer.query(
      'SELECT current_database() AS name',
    );

    assert.equal(db.rows[0].name, 'taxbook_sales_test');

    const available = await observer.query(`
      SELECT p.phone
      FROM (
        SELECT '0000000' || lpad(i::text,3,'0') AS phone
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
      LIMIT 1
    `);

    assert.equal(available.rows.length, 1);
    phone = available.rows[0].phone;

    app = await createApp();
    await app.listen(0, '127.0.0.1');

    const base = (await app.getUrl()) + '/api/v1';

    async function request(path, body, accessValue) {
      const headers = {};

      if (body !== undefined) {
        headers['content-type'] = 'application/json';
      }

      if (accessValue) {
        headers.authorization = 'Bearer ' + accessValue;
      }

      const response = await fetch(base + path, {
        method: body === undefined ? 'GET' : 'POST',
        headers,
        body: body === undefined
          ? undefined
          : JSON.stringify(body),
      });

      const raw = await response.text();

      return {
        status: response.status,
        body: response.headers
          .get('content-type')
          ?.includes('application/json')
          ? JSON.parse(raw)
          : raw,
        cacheControl: response.headers.get('cache-control'),
        retryAfter: response.headers.get('retry-after'),
      };
    }

    const root = await request('/');

    assert.equal(root.status, 200);

    pass('Backend starts with Registration module');

    const invalidPhone = await request('/auth/register/start', {
      phone: '123',
    });

    assert.equal(invalidPhone.status, 422);

    pass('Reject invalid registration phone');

    const invalidRole = await request('/auth/register/start', {
      phone,
      role: 'ADMIN',
    });

    assert.equal(invalidRole.status, 422);

    pass('Reject caller-supplied role');

    const started = await request('/auth/register/start', {
      phone,
      device_id: marker,
    });

    assert.equal(started.status, 200);
    assert.equal(started.cacheControl, 'no-store');
    assert.equal(started.body.otp_required, true);
    assert.equal(started.body.expires_in, 300);
    assert.equal(started.body.resend_after_seconds, 30);
    assert.equal(started.body.access_token, undefined);

    const challengeId = started.body.challenge_id;

    assert.ok(challengeId);

    pass('Registration start returns challenge only');

    const limited = await request('/auth/register/start', {
      phone,
      device_id: marker,
    });

    assert.equal(limited.status, 429);
    assert.equal(limited.body.error.code, 'RATE_LIMITED');
    assert.ok(Number(limited.retryAfter) > 0);

    pass('Rate limit returns HTTP 429 and Retry-After');

    function payload() {
      return {
        phone,
        full_name: fullName,
        pin: demoPin,
        challenge_id: challengeId,
        firebase_id_token: demoFirebaseProof,
        accepted_terms_at: new Date().toISOString(),
        tax_code: '0123456789',
      };
    }

    const missingProof = payload();
    delete missingProof.firebase_id_token;

    assert.equal(
      (await request('/auth/register', missingProof)).status,
      422,
    );

    pass('Reject registration without Firebase proof');

    assert.equal(
      (await request('/auth/register', {
        ...payload(),
        pin: String(123),
      })).status,
      422,
    );

    pass('Require exactly six PIN digits');

    await observer.query(
      `UPDATE auth_registration_challenges
       SET created_at=statement_timestamp()-interval '10 seconds',
           expires_at=statement_timestamp()+interval '290 seconds'
       WHERE id=$1 AND device_id=$2`,
      [challengeId, marker],
    );

    const unavailable =
      await request('/auth/register', payload());

    assert.equal(unavailable.status, 503);

    const pending = await observer.query(
      'SELECT consumed_at FROM auth_registration_challenges WHERE id=$1',
      [challengeId],
    );

    assert.equal(pending.rows[0].consumed_at, null);

    pass('Missing Firebase configuration preserves challenge');

    const verifier = app.get(FIREBASE_AUTH_VERIFIER);

    let claimPhone = '+84999999999';

    verifier.verifyIdToken = async (demoValue, checkRevoked) => {
      assert.equal(demoValue, demoFirebaseProof);
      assert.equal(checkRevoked, true);

      return {
        uid: 'demo-registration-http',
        phone_number: claimPhone,
        auth_time: Math.floor(Date.now() / 1000) - 1,
        firebase: {
          sign_in_provider: 'phone',
        },
      };
    };

    assert.equal(
      (await request('/auth/register', payload())).status,
      401,
    );

    pass('Reject mismatched Firebase phone over HTTP');

    claimPhone = '+84' + phone.slice(1);

    const registered =
      await request('/auth/register', payload());

    assert.equal(registered.status, 201);
    assert.equal(registered.cacheControl, 'no-store');
    assert.equal(registered.body.role, 'OWNER');
    assert.equal(registered.body.onboarding_required, true);
    assert.ok(registered.body.account_id);
    assert.ok(registered.body.household_id);
    assert.ok(registered.body.access_token);
    assert.ok(registered.body.refresh_token);

    pass('Valid OTP creates registration and returns HTTP 201');

    const ledger = await request(
      '/ledger',
      undefined,
      registered.body.access_token,
    );

    assert.equal(ledger.status, 200);

    pass('Registration access token authorizes Ledger');

    assert.equal(
      (await request('/auth/register', payload())).status,
      401,
    );

    pass('Reject registration OTP replay over HTTP');

    const { refresh_token } = registered.body;

    const rotated = await request('/auth/refresh', {
      refresh_token,
    });

    assert.equal(rotated.status, 200);

    assert.notEqual(
      rotated.body.refresh_token,
      registered.body.refresh_token,
    );

    pass('Registration session supports refresh rotation');

    assert.equal(passed, 13);

    console.log('AUTH REGISTRATION HTTP: 13/13 PASS');
  } finally {
    try {
      if (app) await app.close();
    } finally {
      try {
        await observer.query('BEGIN');

        const owned = await observer.query(
          `SELECT id FROM auth_accounts
           WHERE full_name=$1 AND phone=$2`,
          [fullName, phone ?? null],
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
      }
    }
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
