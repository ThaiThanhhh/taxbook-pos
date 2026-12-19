const assert = require('node:assert/strict');
const { Client } = require('pg');

const {
  AuthRepository,
} = require('../../dist/modules/auth/auth.repository.js');

const {
  AuthChallengeRepository,
  OTP_CHALLENGE_TTL_SECONDS,
} = require('../../dist/modules/auth/auth-challenge.repository.js');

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

  const client = new Client({
    connectionString: process.env.DATABASE_URL,
  });

  await client.connect();

  let passed = 0;

  function pass(message) {
    passed++;
    console.log(`PASS ${passed}: ${message}`);
  }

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

  const accounts = new AuthRepository(database);
  const challenges = new AuthChallengeRepository();

  try {
    await accounts.withTransaction(async (tx) => {
      const phones = await tx.query(`
        SELECT '0000000' || lpad(n::text, 3, '0')
          AS phone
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

      assert.equal(phones.rows.length, 2);

      async function createAccount(phone) {
        const result = await tx.query(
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
            'auth-challenge-test',
            'OWNER'
          )
          RETURNING id
          `,
          [phone],
        );

        return result.rows[0].id;
      }

      const accountId = await createAccount(
        phones.rows[0].phone,
      );

      const otherAccountId = await createAccount(
        phones.rows[1].phone,
      );

      await accounts.lockAccountById(tx, accountId);
      await accounts.lockAccountById(tx, otherAccountId);

      // TEST 01: Create valid challenge.

      const first = await challenges.createChallenge(
        tx,
        accountId,
        'test-device',
      );

      assert.ok(first);
      assert.equal(first.account_id, accountId);
      assert.equal(first.device_id, 'test-device');
      assert.equal(first.consumed_at, null);
      assert.equal(first.revoked_at, null);

      pass('Create valid Firebase challenge');

      // TEST 02: Exact TTL.

      assert.equal(OTP_CHALLENGE_TTL_SECONDS, 300);

      assert.equal(
        first.expires_at.getTime() -
          first.created_at.getTime(),
        300_000,
      );

      pass('Challenge TTL is exactly 5 minutes');

      // TEST 03: Find account by challenge.

      assert.equal(
        await challenges.findAccountIdByChallengeId(
          tx,
          first.id,
        ),
        accountId,
      );

      pass('Find account by challenge ID');

      // TEST 04: Challenge account isolation.

      assert.equal(
        await challenges.lockChallengeById(
          tx,
          otherAccountId,
          first.id,
        ),
        null,
      );

      pass('Reject challenge of another account');

      // TEST 05: Challenge replacement.

      const second = await challenges.createChallenge(
        tx,
        accountId,
        'second-device',
      );

      assert.ok(second);
      assert.notEqual(first.id, second.id);

      const old = await challenges.lockChallengeById(
        tx,
        accountId,
        first.id,
      );

      assert.ok(old.revoked_at);

      pass('New challenge revokes previous challenge');

      // TEST 06: Reject revoked challenge.

      assert.equal(
        await challenges.consumeChallenge(
          tx,
          accountId,
          first.id,
          new Date(),
        ),
        false,
      );

      pass('Reject revoked challenge');

      // Backdate challenge for deterministic tests.
      // No need to wait for real OTP authentication.

      await tx.query(
        `
        UPDATE public.auth_otp_challenges
        SET
          created_at = statement_timestamp()
            - INTERVAL '10 seconds',

          expires_at = statement_timestamp()
            + INTERVAL '290 seconds'

        WHERE id = $1
        `,
        [second.id],
      );

      const active =
        await challenges.lockChallengeById(
          tx,
          accountId,
          second.id,
        );

      const databaseTime =
        await accounts.getDatabaseTime(tx);

      const validAuthTime = new Date(
        Math.floor(
          databaseTime.getTime() / 1000,
        ) * 1000 - 1000,
      );

      // TEST 07: Challenge is usable.

      assert.equal(
        challenges.isChallengeUsable(
          active,
          databaseTime,
        ),
        true,
      );

      pass('Active challenge is usable');

      // TEST 08: Reject old authentication.

      assert.equal(
        await challenges.consumeChallenge(
          tx,
          accountId,
          second.id,
          new Date(
            active.created_at.getTime() - 1000,
          ),
        ),
        false,
      );

      pass('Reject old Firebase authentication');

      // TEST 09: Reject future authentication.

      assert.equal(
        await challenges.consumeChallenge(
          tx,
          accountId,
          second.id,
          new Date(
            databaseTime.getTime() + 60_000,
          ),
        ),
        false,
      );

      pass('Reject future authentication timestamp');

      // TEST 10: Consume valid challenge.

      assert.equal(
        await challenges.consumeChallenge(
          tx,
          accountId,
          second.id,
          validAuthTime,
        ),
        true,
      );

      const consumed =
        await challenges.lockChallengeById(
          tx,
          accountId,
          second.id,
        );

      assert.ok(consumed.consumed_at);

      pass('Consume valid challenge successfully');

      // TEST 11: Prevent challenge replay.

      assert.equal(
        await challenges.consumeChallenge(
          tx,
          accountId,
          second.id,
          validAuthTime,
        ),
        false,
      );

      pass('Reject challenge replay');

      // TEST 12: Expired challenge.

      const expired =
        await challenges.createChallenge(
          tx,
          accountId,
        );

      assert.ok(expired);

      await tx.query(
        `
        UPDATE public.auth_otp_challenges
        SET
          created_at = statement_timestamp()
            - INTERVAL '301 seconds',

          expires_at = statement_timestamp()
            - INTERVAL '1 second'

        WHERE id = $1
        `,
        [expired.id],
      );

      const expiredRow =
        await challenges.lockChallengeById(
          tx,
          accountId,
          expired.id,
        );

      assert.equal(
        challenges.isChallengeUsable(
          expiredRow,
          await accounts.getDatabaseTime(tx),
        ),
        false,
      );

      assert.equal(
        await challenges.consumeChallenge(
          tx,
          accountId,
          expired.id,
          validAuthTime,
        ),
        false,
      );

      pass('Reject expired challenge');

      // TEST 13: Locked and inactive accounts.

      const pending =
        await challenges.createChallenge(
          tx,
          accountId,
        );

      assert.ok(pending);

      await tx.query(
        `
        UPDATE public.auth_otp_challenges
        SET
          created_at = statement_timestamp()
            - INTERVAL '10 seconds',
          expires_at = statement_timestamp()
            + INTERVAL '290 seconds'
        WHERE id = $1
        `,
        [pending.id],
      );

      const pendingAuthTime = new Date(
        (await accounts.getDatabaseTime(tx))
          .getTime() - 1000,
      );

      await tx.query(
        `
        UPDATE public.auth_accounts
        SET locked_until =
          statement_timestamp()
          + INTERVAL '5 minutes'
        WHERE id = $1
        `,
        [accountId],
      );

      assert.equal(
        await challenges.createChallenge(
          tx,
          accountId,
        ),
        null,
      );

      assert.equal(
        await challenges.consumeChallenge(
          tx,
          accountId,
          pending.id,
          pendingAuthTime,
        ),
        false,
      );

      await tx.query(
        `
        UPDATE public.auth_accounts
        SET
          is_active = FALSE,
          locked_until = NULL
        WHERE id = $1
        `,
        [accountId],
      );

      assert.equal(
        await challenges.createChallenge(
          tx,
          accountId,
        ),
        null,
      );

      assert.equal(
        await challenges.consumeChallenge(
          tx,
          accountId,
          pending.id,
          pendingAuthTime,
        ),
        false,
      );

      pass('Reject locked and inactive accounts');
    });

    assert.equal(passed, 13);

    console.log(
      'AUTH CHALLENGE REPOSITORY: 13/13 PASS',
    );

    console.log('ROLLBACK SUCCESS');
  } finally {
    await client.end();
  }
}

main().catch((error) => {
  console.error('AUTH CHALLENGE TEST FAILED');
  console.error(error);
  process.exitCode = 1;
});