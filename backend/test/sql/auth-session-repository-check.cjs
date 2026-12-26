const assert = require('node:assert/strict');
const {
  randomBytes,
  createHash,
} = require('node:crypto');

const { Client } = require('pg');

const {
  AuthRepository,
} = require('../../dist/modules/auth/auth.repository.js');

const {
  AuthSessionRepository,
} = require('../../dist/modules/auth/auth-session.repository.js');

function credentialFixture() {
  const raw = randomBytes(32).toString('base64url');

  const digest = createHash('sha256')
    .update(raw)
    .digest('hex');

  return { raw, digest };
}

function newHash() {
  return credentialFixture().digest;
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
  const sessions = new AuthSessionRepository();

  try {
    await accounts.withTransaction(async (tx) => {
      const phones = await tx.query(`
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
            'auth-session-test',
            'OWNER'
          )
          RETURNING id
          `,
          [phone],
        );

        return result.rows[0].id;
      }

      async function readSession(id) {
        const result = await tx.query(
          `
          SELECT *
          FROM public.auth_sessions
          WHERE id = $1
          `,
          [id],
        );

        assert.equal(result.rows.length, 1);

        return result.rows[0];
      }

      const accountId = await createAccount(
        phones.rows[0].phone,
      );

      const otherAccountId = await createAccount(
        phones.rows[1].phone,
      );

      const ttlSeconds = 3600;
      const firstCredential = credentialFixture();

      // TEST 1: Create valid session.

      const first = await sessions.createSession(
        tx,
        accountId,
        firstCredential.digest,
        ttlSeconds,
        'test-device',
      );

      assert.ok(first);
      assert.equal(first.account_id, accountId);
      assert.equal(first.device_id, 'test-device');
      assert.equal(first.consumed_at, null);
      assert.equal(first.revoked_at, null);

      assert.equal(
        first.expires_at.getTime() -
          first.created_at.getTime(),
        ttlSeconds * 1000,
      );

      pass('Create session with correct TTL');

      // TEST 2: Store digest only.

      const storedFirst = await readSession(first.id);

      assert.equal(
        storedFirst.refresh_token_hash,
        firstCredential.digest,
      );

      assert.notEqual(
        storedFirst.refresh_token_hash,
        firstCredential.raw,
      );

      assert.equal(
        Object.hasOwn(first, 'refresh_token_hash'),
        false,
      );

      pass('Only credential hash is stored');

      // TEST 3: Find correct account.

      assert.equal(
        await sessions.findAccountIdByRefreshHash(
          tx,
          firstCredential.digest,
        ),
        accountId,
      );

      assert.equal(
        await sessions.findAccountIdByRefreshHash(
          tx,
          newHash(),
        ),
        null,
      );

      pass('Find account by credential hash');

      // TEST 4: Independent session families.

      const independentHash = newHash();

      const independent = await sessions.createSession(
        tx,
        accountId,
        independentHash,
        ttlSeconds,
      );

      const other = await sessions.createSession(
        tx,
        otherAccountId,
        newHash(),
        ttlSeconds,
      );

      assert.ok(independent);
      assert.ok(other);

      assert.notEqual(
        first.family_id,
        independent.family_id,
      );

      assert.notEqual(
        first.family_id,
        other.family_id,
      );

      pass('Create independent session families');

      // TEST 5: Refresh rotation.

      const replacementHash = newHash();

      const rotated = await sessions.rotateSession(
        tx,
        firstCredential.digest,
        replacementHash,
      );

      assert.equal(rotated.status, 'ROTATED');

      const replacement = rotated.session;

      assert.notEqual(replacement.id, first.id);
      assert.equal(replacement.account_id, accountId);
      assert.equal(replacement.family_id, first.family_id);
      assert.equal(replacement.device_id, first.device_id);

      assert.equal(
        replacement.expires_at.getTime(),
        first.expires_at.getTime(),
      );

      assert.ok(
        (await readSession(first.id)).consumed_at,
      );

      pass('Rotate session and preserve original expiration');

      // TEST 6: Unknown credential.

      const unknown = await sessions.rotateSession(
        tx,
        newHash(),
        newHash(),
      );

      assert.equal(unknown.status, 'INVALID');

      pass('Reject unknown credential');

      // TEST 7: Detect replay and revoke its family.

      const replayed = await sessions.rotateSession(
        tx,
        firstCredential.digest,
        newHash(),
      );

      assert.equal(
        replayed.status,
        'REUSE_DETECTED',
      );

      assert.ok(
        (await readSession(first.id)).revoked_at,
      );

      assert.ok(
        (await readSession(replacement.id)).revoked_at,
      );

      assert.equal(
        (await readSession(independent.id)).revoked_at,
        null,
      );

      assert.equal(
        (await readSession(other.id)).revoked_at,
        null,
      );

      const revokedReplacement =
        await sessions.rotateSession(
          tx,
          replacementHash,
          newHash(),
        );

      assert.equal(
        revokedReplacement.status,
        'INVALID',
      );

      pass('Detect replay and revoke only affected family');

      // TEST 8: Expired session.

      const expiredHash = newHash();

      const expired = await sessions.createSession(
        tx,
        accountId,
        expiredHash,
        ttlSeconds,
      );

      assert.ok(expired);

      await tx.query(
        `
        UPDATE public.auth_sessions

        SET created_at =
          statement_timestamp() - INTERVAL '2 hours',

            expires_at =
          statement_timestamp() - INTERVAL '1 second'

        WHERE id = $1
        `,
        [expired.id],
      );

      const expiredResult = await sessions.rotateSession(
        tx,
        expiredHash,
        newHash(),
      );

      assert.equal(expiredResult.status, 'INVALID');

      assert.equal(
        (await readSession(expired.id)).consumed_at,
        null,
      );

      pass('Reject expired session');

      // TEST 9: Scoped revoke family.

      assert.equal(
        await sessions.revokeFamily(
          tx,
          otherAccountId,
          independent.family_id,
        ),
        0,
      );

      assert.equal(
        (await readSession(independent.id)).revoked_at,
        null,
      );

      assert.equal(
        await sessions.revokeFamily(
          tx,
          accountId,
          independent.family_id,
        ),
        1,
      );

      assert.equal(
        await sessions.revokeFamily(
          tx,
          accountId,
          independent.family_id,
        ),
        0,
      );

      pass('Revoke family with account isolation');

      // TEST 10: Rollback on duplicate digest.

      const rollbackHash = newHash();
      const duplicateHash = newHash();

      const rollbackSession =
        await sessions.createSession(
          tx,
          accountId,
          rollbackHash,
          ttlSeconds,
        );

      const duplicateSession =
        await sessions.createSession(
          tx,
          accountId,
          duplicateHash,
          ttlSeconds,
        );

      assert.ok(rollbackSession);
      assert.ok(duplicateSession);

      await tx.query('SAVEPOINT rotation_check');

      try {
        await assert.rejects(
          sessions.rotateSession(
            tx,
            rollbackHash,
            duplicateHash,
          ),
          { code: '23505' },
        );
      } finally {
        await tx.query(
          'ROLLBACK TO SAVEPOINT rotation_check',
        );

        await tx.query(
          'RELEASE SAVEPOINT rotation_check',
        );
      }

      const rollbackRow = await readSession(
        rollbackSession.id,
      );

      assert.equal(rollbackRow.consumed_at, null);
      assert.equal(rollbackRow.revoked_at, null);

      pass('Rollback failed rotation atomically');

      // TEST 11: Revoke all sessions.

      const revokedCount =
        await sessions.revokeAllSessions(
          tx,
          accountId,
        );

      assert.ok(revokedCount > 0);

      assert.equal(
        await sessions.revokeAllSessions(
          tx,
          accountId,
        ),
        0,
      );

      const remaining = await tx.query(
        `
        SELECT count(*)::integer AS total
        FROM public.auth_sessions
        WHERE account_id = $1
          AND revoked_at IS NULL
        `,
        [accountId],
      );

      assert.equal(remaining.rows[0].total, 0);

      assert.equal(
        (await readSession(other.id)).revoked_at,
        null,
      );

      pass('Revoke all sessions without affecting another account');

      // TEST 12: Reject locked account.

      const pendingHash = newHash();

      const pending = await sessions.createSession(
        tx,
        accountId,
        pendingHash,
        ttlSeconds,
      );

      assert.ok(pending);

      await tx.query(
        `
        UPDATE public.auth_accounts

        SET locked_until =
          statement_timestamp() + INTERVAL '5 minutes'

        WHERE id = $1
        `,
        [accountId],
      );

      assert.equal(
        await sessions.createSession(
          tx,
          accountId,
          newHash(),
          ttlSeconds,
        ),
        null,
      );

      const lockedResult =
        await sessions.rotateSession(
          tx,
          pendingHash,
          newHash(),
        );

      assert.equal(lockedResult.status, 'INVALID');

      pass('Reject session creation and rotation while locked');

      // TEST 13: Reject inactive account.

      await tx.query(
        `
        UPDATE public.auth_accounts

        SET is_active = FALSE,
            locked_until = NULL

        WHERE id = $1
        `,
        [accountId],
      );

      assert.equal(
        await sessions.createSession(
          tx,
          accountId,
          newHash(),
          ttlSeconds,
        ),
        null,
      );

      const inactiveResult =
        await sessions.rotateSession(
          tx,
          pendingHash,
          newHash(),
        );

      assert.equal(inactiveResult.status, 'INVALID');

      assert.equal(
        (await readSession(pending.id)).consumed_at,
        null,
      );

      assert.equal(
        await sessions.revokeAllSessions(
          tx,
          accountId,
        ),
        1,
      );

      pass('Reject inactive account but allow session revocation');

      // TEST 14: Invalid repository input.

      await assert.rejects(
        sessions.createSession(
          tx,
          accountId,
          'invalid-hash',
          ttlSeconds,
        ),
        TypeError,
      );

      await assert.rejects(
        sessions.createSession(
          tx,
          accountId,
          newHash(),
          0,
        ),
        TypeError,
      );

      const sameHash = newHash();

      await assert.rejects(
        sessions.rotateSession(
          tx,
          sameHash,
          sameHash,
        ),
        TypeError,
      );

      pass('Reject invalid hash, lifetime and unchanged credential');
    });

    assert.equal(passed, 14);

    console.log(
      'AUTH SESSION REPOSITORY: 14/14 PASS',
    );

    console.log('ROLLBACK SUCCESS');
  } finally {
    await client.end();
  }
}

main().catch((error) => {
  console.error('AUTH SESSION TEST FAILED');
  console.error(error);
  process.exitCode = 1;
});