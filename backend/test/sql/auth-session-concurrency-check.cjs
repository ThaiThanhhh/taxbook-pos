const assert = require('node:assert/strict');

const {
  randomBytes,
  randomUUID,
  createHash,
} = require('node:crypto');

const { Client } = require('pg');

const {
  Database,
} = require('../../dist/common/database.js');

const {
  AuthRepository,
} = require('../../dist/modules/auth/auth.repository.js');

const {
  AuthSessionRepository,
} = require('../../dist/modules/auth/auth-session.repository.js');

function newHash() {
  return createHash('sha256')
    .update(randomBytes(32))
    .digest('hex');
}

function deferred() {
  let resolve;

  const promise = new Promise((done) => {
    resolve = done;
  });

  return { promise, resolve };
}

async function deadline(promise, timeoutMs = 10000) {
  let timer;

  try {
    return await Promise.race([
      promise,
      new Promise((_, reject) => {
        timer = setTimeout(
          () => reject(new Error('Concurrency test timeout')),
          timeoutMs,
        );
      }),
    ]);
  } finally {
    clearTimeout(timer);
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

  const observer = new Client({
    connectionString: process.env.DATABASE_URL,
  });

  await observer.connect();

  const database = new Database();
  const accounts = new AuthRepository(database);
  const sessions = new AuthSessionRepository();

  const marker = 'session-concurrency-' + randomUUID();

  const initialHash = newHash();
  const replacementHash = newHash();
  const competingHash = newHash();

  const firstReady = deferred();
  const secondReady = deferred();
  const releaseFirst = deferred();

  let accountId;
  let firstJob;
  let secondJob;
  let passed = 0;

  function pass(message) {
    passed++;
    console.log(`PASS ${passed}: ${message}`);
  }

  try {
    const fixture = await accounts.withTransaction(
      async (tx) => {
        const result = await tx.query(
          `
          INSERT INTO public.auth_accounts (
            phone,
            pin_hash,
            household_id,
            role
          )

          SELECT
            '0000000' || lpad(n::text, 3, '0'),
            repeat('x', 80),
            $1,
            'OWNER'

          FROM generate_series(0, 999) AS n

          WHERE NOT EXISTS (
            SELECT 1
            FROM public.auth_accounts a
            WHERE a.phone =
              '0000000' || lpad(n::text, 3, '0')
          )

          ORDER BY n
          LIMIT 1

          ON CONFLICT (phone) DO NOTHING

          RETURNING id
          `,
          [marker],
        );

        assert.equal(result.rows.length, 1);

        accountId = result.rows[0].id;

        const initial = await sessions.createSession(
          tx,
          accountId,
          initialHash,
          3600,
          'test-concurrency-device',
        );

        const independent = await sessions.createSession(
          tx,
          accountId,
          newHash(),
          3600,
          'test-independent-device',
        );

        assert.ok(initial);
        assert.ok(independent);

        return { initial, independent };
      },
    );

    // Transaction A rotates the credential but
    // deliberately holds its account lock.

    firstJob = accounts.withTransaction(async (tx) => {
      const result = await tx.query(
        'SELECT pg_backend_pid() AS pid',
      );

      const rotated = await sessions.rotateSession(
        tx,
        accountId ? initialHash : '',
        replacementHash,
      );

      assert.equal(rotated.status, 'ROTATED');

      firstReady.resolve(result.rows[0].pid);

      await releaseFirst.promise;

      return rotated;
    });

    firstJob.catch(() => {});

    const firstPid = await deadline(
      Promise.race([
        firstReady.promise,
        firstJob.then(() => {
          throw new Error('First transaction ended early');
        }),
      ]),
    );

    // Transaction B uses the same original credential.

    secondJob = accounts.withTransaction(async (tx) => {
      await tx.query("SET LOCAL lock_timeout = '15s'");

      const result = await tx.query(
        'SELECT pg_backend_pid() AS pid',
      );

      secondReady.resolve(result.rows[0].pid);

      return sessions.rotateSession(
        tx,
        initialHash,
        competingHash,
      );
    });

    secondJob.catch(() => {});

    const secondPid = await deadline(
      Promise.race([
        secondReady.promise,
        secondJob.then(() => {
          throw new Error('Second transaction ended early');
        }),
      ]),
    );

    assert.notEqual(firstPid, secondPid);

    // Verify real PostgreSQL lock contention.

    let blocked = false;

    for (let i = 0; i < 100; i++) {
      const result = await observer.query(
        `
        SELECT
          $1::integer = ANY(
            pg_blocking_pids($2::integer)
          ) AS blocked
        `,
        [firstPid, secondPid],
      );

      if (result.rows[0].blocked) {
        blocked = true;
        break;
      }

      await new Promise((resolve) => {
        setTimeout(resolve, 50);
      });
    }

    assert.equal(blocked, true);

    pass('Two independent connections compete for account lock');

    // Commit transaction A and allow B to continue.

    releaseFirst.resolve();

    const [firstResult, secondResult] =
      await Promise.all([firstJob, secondJob]);

    assert.equal(firstResult.status, 'ROTATED');

    assert.equal(
      secondResult.status,
      'REUSE_DETECTED',
    );

    pass('Only one concurrent rotation succeeds');

    // Verify committed database state from third connection.

    const family = await observer.query(
      `
      SELECT
        id,
        consumed_at,
        revoked_at

      FROM public.auth_sessions

      WHERE account_id = $1
        AND family_id = $2
      `,
      [
        accountId,
        fixture.initial.family_id,
      ],
    );

    assert.equal(family.rows.length, 2);

    const original = family.rows.find(
      (row) => row.id === fixture.initial.id,
    );

    assert.ok(original.consumed_at);

    assert.ok(
      family.rows.every(
        (row) => row.revoked_at !== null,
      ),
    );

    pass('Replay revocation persists after transaction commit');

    const independent = await observer.query(
      `
      SELECT revoked_at

      FROM public.auth_sessions

      WHERE id = $1
      `,
      [fixture.independent.id],
    );

    assert.equal(
      independent.rows[0].revoked_at,
      null,
    );

    pass('Independent session family remains active');

    const rejected = await accounts.withTransaction(
      (tx) => sessions.rotateSession(
        tx,
        replacementHash,
        newHash(),
      ),
    );

    assert.equal(rejected.status, 'INVALID');

    pass('Replacement credential is rejected after replay');

    assert.equal(passed, 5);

    console.log(
      'AUTH SESSION CONCURRENCY: 5/5 PASS',
    );
  } finally {
    releaseFirst.resolve();

    await Promise.allSettled(
      [firstJob, secondJob].filter(Boolean),
    );

    try {
      if (accountId) {
        await observer.query('BEGIN');

        try {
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
  console.error('AUTH SESSION CONCURRENCY TEST FAILED');
  console.error(error);
  process.exitCode = 1;
});