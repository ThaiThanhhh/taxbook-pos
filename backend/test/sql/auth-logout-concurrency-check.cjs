const assert = require('node:assert/strict');
const { randomBytes, randomUUID, createHash } = require('node:crypto');
const { Client } = require('pg');

const {
  AuthSessionRepository,
} = require('../../dist/modules/auth/auth-session.repository.js');

function credential() {
  const raw = randomBytes(32).toString('base64url');
  return {
    raw,
    digest: createHash('sha256').update(raw).digest('hex'),
  };
}

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function transaction(client, work) {
  await client.query('BEGIN');
  try {
    const result = await work(client);
    await client.query('COMMIT');
    return result;
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  }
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

  const observer = new Client({ connectionString: process.env.DATABASE_URL });
  await observer.connect();

  const sessions = new AuthSessionRepository();
  const marker = 'logout-concurrency-' + randomUUID();
  const clients = [];
  let passed = 0;

  function pass(message) {
    passed++;
    console.log(`PASS ${passed}: ${message}`);
  }

  async function connection() {
    const client = new Client({ connectionString: process.env.DATABASE_URL });
    await client.connect();
    clients.push(client);
    return client;
  }

  async function account() {
    const result = await observer.query(
      `
      INSERT INTO public.auth_accounts (
        phone, pin_hash, household_id, role
      )
      VALUES ($1, repeat('x', 80), $2, 'OWNER')
      RETURNING id
      `,
      [
        '0' + String(Math.floor(Math.random() * 1_000_000_000)).padStart(9, '0'),
        marker,
      ],
    );
    return result.rows[0].id;
  }

  async function session(accountId, familyId, value, lifetime = '30 days') {
    if (lifetime === '-1 second') {
      await observer.query(
        `
        INSERT INTO public.auth_sessions (
          account_id, family_id, refresh_token_hash,
          created_at, expires_at
        )
        VALUES (
          $1, $2, $3,
          statement_timestamp() - INTERVAL '2 seconds',
          statement_timestamp() - INTERVAL '1 second'
        )
        `,
        [accountId, familyId, value.digest],
      );
      return;
    }

    await observer.query(
      `
      INSERT INTO public.auth_sessions (
        account_id, family_id, refresh_token_hash, expires_at
      )
      VALUES ($1, $2, $3, statement_timestamp() + $4::interval)
      `,
      [accountId, familyId, value.digest, lifetime],
    );
  }

  async function state(accountId, digest) {
    const result = await observer.query(
      `
      SELECT consumed_at, revoked_at, expires_at > statement_timestamp() AS usable
      FROM public.auth_sessions
      WHERE account_id = $1 AND refresh_token_hash = $2
      `,
      [accountId, digest],
    );
    return result.rows[0];
  }

  async function lockAccount(client, accountId) {
    await client.query(
      'SELECT id FROM public.auth_accounts WHERE id = $1 FOR UPDATE',
      [accountId],
    );
  }

  try {
    // Logout commits first; refresh must observe the revocation.
    {
      const accountId = await account();
      const familyId = randomUUID();
      const current = credential();
      await session(accountId, familyId, current);
      const logoutClient = await connection();
      const refreshClient = await connection();

      await transaction(logoutClient, (tx) =>
        sessions.revokeFamilyByRefreshHash(tx, current.digest));
      const result = await transaction(refreshClient, (tx) =>
        sessions.rotateSession(tx, current.digest, credential().digest));
      assert.equal(result.status, 'INVALID');
      assert.equal((await state(accountId, current.digest)).revoked_at !== null, true);
      pass('Logout-before-refresh rejects the revoked credential');
    }

    // Refresh commits first; logout must revoke the replacement as well.
    {
      const accountId = await account();
      const familyId = randomUUID();
      const current = credential();
      const replacement = credential();
      await session(accountId, familyId, current);
      const refreshClient = await connection();
      const logoutClient = await connection();

      const rotated = await transaction(refreshClient, (tx) =>
        sessions.rotateSession(tx, current.digest, replacement.digest));
      assert.equal(rotated.status, 'ROTATED');
      await transaction(logoutClient, (tx) =>
        sessions.revokeFamilyByRefreshHash(tx, current.digest));
      assert.equal((await state(accountId, replacement.digest)).revoked_at !== null, true);
      pass('Refresh-before-logout revokes the replacement credential');
    }

    // Refresh waits behind an in-flight logout transaction.
    {
      const accountId = await account();
      const familyId = randomUUID();
      const current = credential();
      await session(accountId, familyId, current);
      const logoutClient = await connection();
      const refreshClient = await connection();

      await logoutClient.query('BEGIN');
      await lockAccount(logoutClient, accountId);
      const pendingRefresh = (async () => {
        await refreshClient.query('BEGIN');
        const result = await sessions.rotateSession(
          refreshClient,
          current.digest,
          credential().digest,
        );
        await refreshClient.query('COMMIT');
        return result;
      })();
      await wait(50);
      await sessions.revokeFamilyByRefreshHash(logoutClient, current.digest);
      await logoutClient.query('COMMIT');
      assert.equal((await pendingRefresh).status, 'INVALID');
      pass('Concurrent logout-first ordering rejects refresh after lock release');
    }

    // Logout waits behind an in-flight refresh transaction.
    {
      const accountId = await account();
      const familyId = randomUUID();
      const current = credential();
      const replacement = credential();
      await session(accountId, familyId, current);
      const refreshClient = await connection();
      const logoutClient = await connection();

      await refreshClient.query('BEGIN');
      await lockAccount(refreshClient, accountId);
      const pendingLogout = (async () => {
        await logoutClient.query('BEGIN');
        await sessions.revokeFamilyByRefreshHash(logoutClient, current.digest);
        await logoutClient.query('COMMIT');
      })();
      await wait(50);
      const rotated = await sessions.rotateSession(
        refreshClient,
        current.digest,
        replacement.digest,
      );
      await refreshClient.query('COMMIT');
      await pendingLogout;
      assert.equal(rotated.status, 'ROTATED');
      assert.equal((await state(accountId, replacement.digest)).revoked_at !== null, true);
      pass('Concurrent refresh-first ordering revokes the replacement after lock release');
    }

    // Two logout transactions are safe and idempotent.
    {
      const accountId = await account();
      const familyId = randomUUID();
      const current = credential();
      await session(accountId, familyId, current);
      const first = await connection();
      const second = await connection();

      await first.query('BEGIN');
      await lockAccount(first, accountId);
      const pending = (async () => {
        await second.query('BEGIN');
        const count = await sessions.revokeFamilyByRefreshHash(second, current.digest);
        await second.query('COMMIT');
        return count;
      })();
      await wait(50);
      const firstCount = await sessions.revokeFamilyByRefreshHash(first, current.digest);
      await first.query('COMMIT');
      const secondCount = await pending;
      assert.equal(firstCount + secondCount >= 1, true);
      assert.equal((await state(accountId, current.digest)).revoked_at !== null, true);
      pass('Two concurrent logouts are idempotent');
    }

    // Family and account isolation.
    {
      const firstAccount = await account();
      const secondAccount = await account();
      const target = credential();
      const otherFamily = credential();
      const otherAccount = credential();
      await session(firstAccount, randomUUID(), target);
      await session(firstAccount, randomUUID(), otherFamily);
      await session(secondAccount, randomUUID(), otherAccount);
      const client = await connection();

      await transaction(client, (tx) =>
        sessions.revokeFamilyByRefreshHash(tx, target.digest));
      assert.equal((await state(firstAccount, otherFamily.digest)).revoked_at, null);
      assert.equal((await state(secondAccount, otherAccount.digest)).revoked_at, null);
      pass('Logout does not affect another family or account');
    }

    // Expired and already-rotated credentials still identify their family.
    {
      const accountId = await account();
      const expired = credential();
      const old = credential();
      const replacement = credential();
      await session(accountId, randomUUID(), expired, '-1 second');
      const rotatedFamily = randomUUID();
      await session(accountId, rotatedFamily, old);
      const client = await connection();
      await transaction(client, (tx) =>
        sessions.revokeFamilyByRefreshHash(tx, expired.digest));
      await transaction(client, (tx) =>
        sessions.rotateSession(tx, old.digest, replacement.digest));
      await transaction(client, (tx) =>
        sessions.revokeFamilyByRefreshHash(tx, old.digest));
      assert.equal((await state(accountId, expired.digest)).revoked_at !== null, true);
      assert.equal((await state(accountId, replacement.digest)).revoked_at !== null, true);
      pass('Expired and rotated credentials revoke their family');
    }

    // A failed transaction must not leave the revocation committed.
    {
      const accountId = await account();
      const current = credential();
      await session(accountId, randomUUID(), current);
      const client = await connection();
      await assert.rejects(
        transaction(client, async (tx) => {
          await sessions.revokeFamilyByRefreshHash(tx, current.digest);
          throw new Error('intentional test rollback');
        }),
        /intentional test rollback/,
      );
      assert.equal((await state(accountId, current.digest)).revoked_at, null);
      pass('Logout transaction failure rolls back revocation');
    }

    assert.equal(passed, 8);
    console.log('AUTH LOGOUT CONCURRENCY: 8/8 PASS');
  } finally {
    for (const client of clients.reverse()) {
      await client.end();
    }
    await observer.query(
      'DELETE FROM public.auth_sessions WHERE account_id IN (SELECT id FROM public.auth_accounts WHERE household_id = $1)',
      [marker],
    );
    await observer.query(
      'DELETE FROM public.auth_accounts WHERE household_id = $1',
      [marker],
    );
    await observer.end();
    console.log('TEST FIXTURE CLEANUP SUCCESS');
  }
}

main().catch((error) => {
  console.error('AUTH LOGOUT CONCURRENCY TEST FAILED');
  console.error(error);
  process.exitCode = 1;
});
