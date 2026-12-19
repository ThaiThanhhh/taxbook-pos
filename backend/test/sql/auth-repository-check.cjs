const assert = require('node:assert/strict');
const { Client } = require('pg');

const {
  AuthRepository,
  MAX_FAILED_LOGIN_ATTEMPTS,
  LOGIN_LOCK_MINUTES,
} = require('../../dist/modules/auth/auth.repository.js');

async function main() {
  if (!process.env.DATABASE_URL) {
    throw new Error('DATABASE_URL is required');
  }

  const url = new URL(process.env.DATABASE_URL);

  if (
    url.pathname !== '/taxbook_sales_test' ||
    url.hostname !== '127.0.0.1' ||
    url.port !== '5432'
  ) {
    throw new Error('WRONG DATABASE');
  }

  const client = new Client({
    connectionString: process.env.DATABASE_URL,
  });

  await client.connect();

  let passed = 0;

  function pass(message) {
    passed += 1;
    console.log(`PASS ${passed}: ${message}`);
  }

  // Transaction adapter for sandbox testing.
  // Always rollback all test data.
  const database = {
    transaction: async (work) => {
      await client.query('BEGIN');

      try {
        return await work(client);
      } finally {
        await client.query('ROLLBACK');
      }
    },
  };

  const repository = new AuthRepository(database);

  try {
    await repository.withTransaction(async (tx) => {
      assert.equal(MAX_FAILED_LOGIN_ATTEMPTS, 5);
      assert.equal(LOGIN_LOCK_MINUTES, 5);

      pass('Login policy: 5 attempts, 5 minutes');

      // Find an unused synthetic phone number.
      const phoneResult = await tx.query(`
        SELECT '0000000' || lpad(n::text, 3, '0')
          AS phone
        FROM generate_series(0, 999) AS n
        WHERE NOT EXISTS (
          SELECT 1
          FROM public.auth_accounts a
          WHERE a.phone =
            '0000000' || lpad(n::text, 3, '0')
        )
        LIMIT 1
      `);

      assert.equal(phoneResult.rows.length, 1);

      const phone = phoneResult.rows[0].phone;

      const inserted = await tx.query(
        `
        INSERT INTO public.auth_accounts (
          phone,
          pin_hash,
          household_id,
          role
        )
        VALUES (
          $1,
          repeat('x', 80),
          'auth-repository-test',
          'OWNER'
        )
        RETURNING id
        `,
        [phone],
      );

      const accountId = inserted.rows[0].id;

      // TEST 02: Account lookup.

      let account =
        await repository.lockAccountByPhone(
          tx,
          phone,
        );

      assert.equal(account.id, accountId);

      pass('Find account by phone');

      // TEST 03: Account lookup by ID.

      account = await repository.lockAccountById(
        tx,
        accountId,
      );

      assert.equal(account.phone, phone);

      pass('Find account by ID');

      // Create a pending Firebase challenge.

      const challenge = await tx.query(
        `
        INSERT INTO public.auth_otp_challenges (
          account_id,
          created_at,
          expires_at
        )
        VALUES (
          $1,
          statement_timestamp(),
          statement_timestamp()
            + INTERVAL '5 minutes'
        )
        RETURNING id
        `,
        [accountId],
      );

      const challengeId = challenge.rows[0].id;

      // TEST 04: First four failed attempts.

      for (let attempt = 1; attempt <= 4; attempt++) {
        account = await repository.recordFailedLogin(
          tx,
          accountId,
        );

        assert.equal(
          account.failed_login_count,
          attempt,
        );

        assert.equal(account.locked_until, null);
      }

      pass('First 4 failed attempts do not lock account');

      // TEST 05: Fifth failed attempt.

      account = await repository.recordFailedLogin(
        tx,
        accountId,
      );

      assert.equal(account.failed_login_count, 5);
      assert.ok(account.locked_until);

      const databaseTime =
        await repository.getDatabaseTime(tx);

      assert.equal(
        repository.isAccountLocked(
          account,
          databaseTime,
        ),
        true,
      );

      pass('Account locked on fifth failed attempt');

      // TEST 06: Exact lock duration.

      const duration =
        account.locked_until.getTime() -
        account.updated_at.getTime();

      assert.equal(duration, 300_000);

      pass('Lock duration is exactly 5 minutes');

      // TEST 07: Pending OTP challenge revoked.

      const revoked = await tx.query(
        `
        SELECT revoked_at
        FROM public.auth_otp_challenges
        WHERE id = $1
        `,
        [challengeId],
      );

      assert.ok(revoked.rows[0].revoked_at);

      pass('Pending Firebase challenge revoked');

      // TEST 08: Reject changes while locked.

      const blocked =
        await repository.recordFailedLogin(
          tx,
          accountId,
        );

      assert.equal(blocked, null);

      assert.equal(
        await repository.resetFailedLogin(
          tx,
          accountId,
        ),
        false,
      );

      pass('Locked account cannot reset login attempts');

      // Simulate lock expiration without waiting.

      await tx.query(
        `
        UPDATE public.auth_accounts
        SET locked_until =
          clock_timestamp() - INTERVAL '1 second'
        WHERE id = $1
        `,
        [accountId],
      );

      // TEST 09: Retry after lock expires.

      account = await repository.recordFailedLogin(
        tx,
        accountId,
      );

      assert.equal(account.failed_login_count, 1);
      assert.equal(account.locked_until, null);

      pass('Retry allowed after lock expiration');

      // TEST 10: Successful PIN resets failures.

      assert.equal(
        await repository.resetFailedLogin(
          tx,
          accountId,
        ),
        true,
      );

      account = await repository.lockAccountById(
        tx,
        accountId,
      );

      assert.equal(account.failed_login_count, 0);
      assert.equal(account.locked_until, null);

      pass('Successful PIN resets failed attempts');

      // TEST 11: Inactive account.

      await tx.query(
        `
        UPDATE public.auth_accounts
        SET is_active = FALSE
        WHERE id = $1
        `,
        [accountId],
      );

      assert.equal(
        await repository.recordFailedLogin(
          tx,
          accountId,
        ),
        null,
      );

      assert.equal(
        await repository.resetFailedLogin(
          tx,
          accountId,
        ),
        false,
      );

      pass('Inactive account cannot modify login state');
    });

    assert.equal(passed, 11);

    console.log('AUTH REPOSITORY: 11/11 PASS');
    console.log('ROLLBACK SUCCESS');
  } finally {
    await client.end();
  }
}

main().catch((error) => {
  console.error('AUTH REPOSITORY TEST FAILED');
  console.error(error);
  process.exitCode = 1;
});