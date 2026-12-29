require('reflect-metadata');

const assert = require('node:assert/strict');
const { randomBytes } = require('node:crypto');
const { Client } = require('pg');

const {
  AuthRepository,
} = require('../../dist/modules/auth/auth.repository.js');

const {
  PinService,
} = require('../../dist/modules/auth/pin.service.js');

const {
  AuthRegistrationRepository,
  REGISTRATION_CHALLENGE_TTL_SECONDS,
  REGISTRATION_RESEND_SECONDS,
  REGISTRATION_MAX_CHALLENGES,
} = require('../../dist/modules/auth/auth-registration.repository.js');

async function main() {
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
  const registration = new AuthRegistrationRepository();
  const pins = new PinService();

  try {
    await accounts.withTransaction(async (tx) => {
      const available = await tx.query(`
        SELECT '0000000' || lpad(n::text, 3, '0') AS phone

        FROM generate_series(0, 999) AS n

        WHERE NOT EXISTS (
          SELECT 1
          FROM public.auth_accounts a
          WHERE a.phone =
            '0000000' || lpad(n::text, 3, '0')
        )

        AND NOT EXISTS (
          SELECT 1
          FROM public.auth_registration_challenges c
          WHERE c.phone =
            '0000000' || lpad(n::text, 3, '0')
        )

        ORDER BY n
        LIMIT 3
      `);

      assert.equal(available.rows.length, 3);

      const [phone, otherPhone, failedPhone] =
        available.rows.map(row => row.phone);

      async function ageChallenges(target, seconds) {
        await tx.query(
          `
          UPDATE public.auth_registration_challenges

          SET created_at =
                created_at - make_interval(secs => $2::integer),
              expires_at =
                expires_at - make_interval(secs => $2::integer)

          WHERE phone = $1
          `,
          [target, seconds],
        );
      }

      // TEST 01: Registration policy.

      assert.equal(REGISTRATION_CHALLENGE_TTL_SECONDS, 300);
      assert.equal(REGISTRATION_RESEND_SECONDS, 30);
      assert.equal(REGISTRATION_MAX_CHALLENGES, 3);

      pass('Registration challenge policy');

      // TEST 02: Create challenge.

      const first = await registration.createChallenge(
        tx, phone, 'demo-device',
      );

      assert.equal(first.status, 'CREATED');
      assert.equal(first.challenge.phone, phone);
      assert.equal(first.challenge.device_id, 'demo-device');

      pass('Create challenge for unregistered phone');

      // TEST 03: Exact TTL.

      assert.equal(
        first.challenge.expires_at.getTime() -
        first.challenge.created_at.getTime(),
        300000,
      );

      pass('Challenge TTL is exactly five minutes');

      // TEST 04: Phone isolation.

      assert.ok(
        await registration.findChallenge(
          tx, first.challenge.id, phone,
        ),
      );

      assert.equal(
        await registration.findChallenge(
          tx, first.challenge.id, otherPhone,
        ),
        null,
      );

      pass('Find challenge with phone isolation');

      // TEST 05: Resend cooldown.

      const blocked = await registration.createChallenge(
        tx, phone,
      );

      assert.equal(blocked.status, 'RATE_LIMITED');
      assert.ok(blocked.retryAfterSeconds > 0);
      assert.ok(blocked.retryAfterSeconds <= 30);

      pass('Reject immediate repeated challenge');

      // TEST 06: Retry after cooldown.

      await ageChallenges(phone, 31);

      const second = await registration.createChallenge(
        tx, phone,
      );

      assert.equal(second.status, 'CREATED');

      const oldChallenge = await registration.findChallenge(
        tx, first.challenge.id, phone,
      );

      assert.equal(oldChallenge.revoked_at, null);

      assert.ok(registration.isChallengeUsable(
        oldChallenge,
        await accounts.getDatabaseTime(tx),
      ));

      pass('Retry after cooldown without revoking earlier challenge');

      // TEST 07: Third challenge.

      await ageChallenges(phone, 31);

      const third = await registration.createChallenge(
        tx, phone,
      );

      assert.equal(third.status, 'CREATED');

      pass('Create third allowed challenge');

      // TEST 08: Five-minute rate limit.

      await ageChallenges(phone, 31);

      const limited = await registration.createChallenge(
        tx, phone,
      );

      assert.equal(limited.status, 'RATE_LIMITED');
      assert.ok(limited.retryAfterSeconds > 30);

      pass('Reject fourth challenge within five minutes');

      // TEST 09: Independent phone.

      const other = await registration.createChallenge(
        tx, otherPhone,
      );

      assert.equal(other.status, 'CREATED');

      pass('Independent phone is not rate limited');

      const current = await registration.lockChallenge(
        tx, first.challenge.id, phone,
      );

      assert.ok(current);

      const now = await accounts.getDatabaseTime(tx);
      const authenticatedAt = new Date(now.getTime() - 1000);

      // TEST 10: Wrong phone.

      assert.equal(
        await registration.consumeChallenge(
          tx, current.id, otherPhone, authenticatedAt,
        ),
        false,
      );

      pass('Reject challenge consumption by another phone');

      // TEST 11: Old authentication.

      assert.equal(
        await registration.consumeChallenge(
          tx, current.id, phone, current.created_at,
        ),
        false,
      );

      pass('Reject stale Firebase authentication');

      // TEST 12: Future authentication.

      assert.equal(
        await registration.consumeChallenge(
          tx, current.id, phone,
          new Date(now.getTime() + 60000),
        ),
        false,
      );

      pass('Reject future Firebase authentication');

      // TEST 13: Valid consumption.

      assert.equal(
        await registration.consumeChallenge(
          tx, current.id, phone, authenticatedAt,
        ),
        true,
      );

      pass('Consume valid registration challenge');

      // TEST 14: Replay.

      assert.equal(
        await registration.consumeChallenge(
          tx, current.id, phone, authenticatedAt,
        ),
        false,
      );

      pass('Reject registration challenge replay');

      // TEST 15: Revoke pending challenges.

      assert.equal(
        await registration.revokePendingChallenges(tx, phone),
        2,
      );

      const unaffected = await registration.findChallenge(
        tx, other.challenge.id, otherPhone,
      );

      assert.equal(unaffected.revoked_at, null);

      pass('Revoke pending challenges with phone isolation');

      // TEST 16: Expired challenge.

      await ageChallenges(otherPhone, 301);

      const expired = await registration.findChallenge(
        tx, other.challenge.id, otherPhone,
      );

      assert.equal(
        registration.isChallengeUsable(
          expired,
          await accounts.getDatabaseTime(tx),
        ),
        false,
      );

      assert.equal(
        await registration.consumeChallenge(
          tx,
          expired.id,
          otherPhone,
          new Date(expired.created_at.getTime() + 1000),
        ),
        false,
      );

      pass('Reject expired challenge');

      // TEST 17: Rate-limit window expires.

      const fresh = await registration.createChallenge(
        tx, otherPhone,
      );

      assert.equal(fresh.status, 'CREATED');

      pass('Allow fresh challenge after rate-limit window');

      // TEST 18: Create owner.

      const demoPepper = randomBytes(32).toString('hex');

      const digest = await pins.hashPin(
        '012345', demoPepper,
      );

      const ownerInput = {
        phone,
        fullName: 'Demo Owner',
        pinHash: digest,
        taxCode: '0123456789',
      };

      const owner = await registration.createOwnerAndHousehold(
        tx, ownerInput,
      );

      assert.ok(owner);
      assert.equal(owner.phone, phone);
      assert.equal(owner.role, 'OWNER');
      assert.equal(owner.full_name, 'Demo Owner');
      assert.notEqual(owner.pin_hash, '012345');

      assert.equal(
        await pins.verifyPin(
          '012345',
          owner.pin_hash,
          demoPepper,
        ),
        true,
      );

      pass('Create owner with hashed PIN');

      // TEST 19: Household profile.

      const profile = await tx.query(
        `
        SELECT *
        FROM public.households
        WHERE household_id = $1
        `,
        [owner.household_id],
      );

      assert.equal(profile.rows.length, 1);
      assert.equal(profile.rows[0].owner_account_id, owner.id);
      assert.equal(profile.rows[0].owner_name, 'Demo Owner');
      assert.equal(profile.rows[0].tax_code, '0123456789');
      assert.equal(profile.rows[0].onboarding_completed_at, null);

      pass('Create matching pending household profile');

      // TEST 20: Duplicate phone.

      assert.equal(
        await registration.createOwnerAndHousehold(
          tx, ownerInput,
        ),
        null,
      );

      const count = await tx.query(
        `
        SELECT COUNT(*)::integer AS total
        FROM public.auth_accounts
        WHERE phone = $1
        `,
        [phone],
      );

      assert.equal(count.rows[0].total, 1);

      pass('Reject duplicate registration');

      // TEST 21: Reject invalid PIN hash.

      await assert.rejects(
        registration.createOwnerAndHousehold(tx, {
          phone: failedPhone,
          fullName: 'Demo Failed Owner',
          pinHash: 'demo-invalid-hash',
        }),
        /Invalid PIN hash/,
      );

      pass('Reject invalid PIN hash before creating account');

      // TEST 22: Rollback failed household insertion.

      await tx.query('SAVEPOINT registration_failure');

      try {
        await assert.rejects(
          registration.createOwnerAndHousehold(tx, {
            phone: failedPhone,
            fullName: 'Demo Failed Owner',
            pinHash: digest,
            taxCode: 'invalid',
          }),
          { code: '23514' },
        );
      } finally {
        await tx.query(
          'ROLLBACK TO SAVEPOINT registration_failure',
        );

        await tx.query(
          'RELEASE SAVEPOINT registration_failure',
        );
      }

      const orphan = await tx.query(
        `
        SELECT id
        FROM public.auth_accounts
        WHERE phone = $1
        `,
        [failedPhone],
      );

      assert.equal(orphan.rows.length, 0);

      pass('Rollback account when household insertion fails');
    });

    assert.equal(passed, 22);

    console.log(
      'AUTH REGISTRATION REPOSITORY: 22/22 PASS',
    );

    console.log('ROLLBACK SUCCESS');
  } finally {
    await client.end();
  }
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
