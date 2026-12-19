const assert = require('node:assert/strict');
const { randomUUID, randomBytes } = require('node:crypto');
const { Client } = require('pg');

const {
  AuthRegistrationRepository,
} = require('../../dist/modules/auth/auth-registration.repository.js');

const {
  PinService,
} = require('../../dist/modules/auth/pin.service.js');

const delay = (ms) =>
  new Promise((resolve) => setTimeout(resolve, ms));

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

  const repo = new AuthRegistrationRepository();
  const pins = new PinService();

  const options = {
    connectionString: process.env.DATABASE_URL,
  };

  const a = new Client(options);
  const b = new Client(options);
  const observer = new Client(options);

  const marker =
    'demo-registration-concurrency-' + randomUUID();

  const accountIds = new Set();
  let passed = 0;

  function pass(message) {
    passed++;
    console.log(`PASS ${passed}: ${message}`);
  }

  async function waitBlocked(blocked, blocker) {
    for (let i = 0; i < 120; i++) {
      const result = await observer.query(
        `SELECT $1::integer =
          ANY(pg_blocking_pids($2::integer)) AS blocked`,
        [blocker.processID, blocked.processID],
      );

      if (result.rows[0].blocked) {
        return;
      }

      await delay(25);
    }

    throw new Error('Expected transaction lock not detected');
  }

  async function createOwner(client, phone, digest) {
    const account = await repo.createOwnerAndHousehold(
      client,
      {
        phone,
        fullName: 'Concurrency Test Owner',
        pinHash: digest,
      },
    );

    if (account) {
      accountIds.add(account.id);
    }

    return account;
  }

  try {
    await Promise.all([
      a.connect(),
      b.connect(),
      observer.connect(),
    ]);

    for (const client of [a, b, observer]) {
      await client.query(
        "SET statement_timeout = '15000ms'",
      );
    }

    const candidates = await observer.query(`
      SELECT candidate.phone
      FROM (
        SELECT
          '0000000' || lpad(i::text, 3, '0') AS phone
        FROM generate_series(100, 999) AS g(i)
      ) AS candidate
      WHERE NOT EXISTS (
        SELECT 1
        FROM public.auth_accounts AS accounts
        WHERE accounts.phone = candidate.phone
      )
      AND NOT EXISTS (
        SELECT 1
        FROM public.auth_registration_challenges AS challenges
        WHERE challenges.phone = candidate.phone
      )
      ORDER BY candidate.phone
      LIMIT 2
    `);

    assert.equal(candidates.rows.length, 2);

    const phone = candidates.rows[0].phone;
    const secondPhone = candidates.rows[1].phone;

    const demoDigest = await pins.hashPin(
      String(123456),
      randomBytes(32).toString('hex'),
    );

    // TEST 1-3: Concurrent challenge creation.

    await a.query('BEGIN');
    await b.query('BEGIN');

    const first = await repo.createChallenge(
      a,
      phone,
      marker,
    );

    assert.equal(first.status, 'CREATED');

    const pendingChallenge = repo.createChallenge(
      b,
      phone,
      marker,
    );

    pendingChallenge.catch(() => {});

    await waitBlocked(b, a);

    pass('Concurrent requests compete for phone lock');

    await a.query('COMMIT');

    const second = await pendingChallenge;

    assert.equal(second.status, 'RATE_LIMITED');

    await b.query('COMMIT');

    pass('Only one concurrent challenge is created');

    const count = await observer.query(
      `SELECT count(*)::integer AS total
       FROM public.auth_registration_challenges
       WHERE phone = $1 AND device_id = $2`,
      [phone, marker],
    );

    assert.equal(count.rows[0].total, 1);

    pass('Exactly one challenge persists');

    // Age the test challenge to simulate completed OTP.

    await observer.query(
      `UPDATE public.auth_registration_challenges
       SET created_at = created_at - interval '5 seconds',
           expires_at = expires_at - interval '5 seconds'
       WHERE id = $1 AND device_id = $2`,
      [first.challenge.id, marker],
    );

    const time = await observer.query(
      'SELECT clock_timestamp() AS now',
    );

    const authenticatedAt = new Date(
      time.rows[0].now.getTime() - 1000,
    );

    // TEST 4-6: Concurrent challenge consumption.

    await a.query('BEGIN');
    await b.query('BEGIN');

    const consumed = await repo.consumeChallenge(
      a,
      first.challenge.id,
      phone,
      authenticatedAt,
    );

    assert.equal(consumed, true);

    const owner = await createOwner(
      a,
      phone,
      demoDigest,
    );

    assert.ok(owner);

    const pendingConsume = repo.consumeChallenge(
      b,
      first.challenge.id,
      phone,
      authenticatedAt,
    );

    pendingConsume.catch(() => {});

    await waitBlocked(b, a);

    pass('Concurrent challenge consumption is serialized');

    await a.query('COMMIT');

    const replay = await pendingConsume;

    assert.equal(replay, false);

    await b.query('COMMIT');

    pass('Only one request consumes the challenge');

    const profile = await observer.query(
      `SELECT
         accounts.id,
         households.household_id
       FROM public.auth_accounts AS accounts
       JOIN public.households AS households
         ON households.owner_account_id = accounts.id
       WHERE accounts.phone = $1`,
      [phone],
    );

    assert.equal(profile.rows.length, 1);
    assert.equal(profile.rows[0].id, owner.id);

    pass('One owner and one household persist');

    // TEST 7-9: Concurrent account creation.

    await a.query('BEGIN');
    await b.query('BEGIN');

    const firstOwner = await createOwner(
      a,
      secondPhone,
      demoDigest,
    );

    assert.ok(firstOwner);

    const pendingOwner = createOwner(
      b,
      secondPhone,
      demoDigest,
    );

    pendingOwner.catch(() => {});

    await waitBlocked(b, a);

    pass('Concurrent owner creation is serialized');

    await a.query('COMMIT');

    const duplicate = await pendingOwner;

    assert.equal(duplicate, null);

    await b.query('COMMIT');

    pass('Duplicate owner registration is rejected');

    const finalCount = await observer.query(
      `SELECT count(*)::integer AS total
       FROM public.auth_accounts AS accounts
       JOIN public.households AS households
         ON households.owner_account_id = accounts.id
       WHERE accounts.phone = $1`,
      [secondPhone],
    );

    assert.equal(finalCount.rows[0].total, 1);

    pass('No duplicate account or household exists');

    assert.equal(passed, 9);

    console.log(
      'AUTH REGISTRATION CONCURRENCY: 9/9 PASS',
    );
  } finally {
    try {
      await a.query('ROLLBACK').catch(() => {});
      await b.query('ROLLBACK').catch(() => {});

      await observer.query('BEGIN');

      const ids = [...accountIds];

      await observer.query(
        `DELETE FROM public.households
         WHERE owner_account_id = ANY($1::uuid[])`,
        [ids],
      );

      await observer.query(
        `DELETE FROM public.auth_accounts
         WHERE id = ANY($1::uuid[])`,
        [ids],
      );

      await observer.query(
        `DELETE FROM public.auth_registration_challenges
         WHERE device_id = $1`,
        [marker],
      );

      await observer.query('COMMIT');

      console.log('TEST FIXTURE CLEANUP SUCCESS');
    } finally {
      await Promise.allSettled([
        a.end(),
        b.end(),
        observer.end(),
      ]);
    }
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
