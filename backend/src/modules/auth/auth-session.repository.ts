import { Injectable } from '@nestjs/common';

import type {
  SqlClient,
} from '../../common/database';

export interface AuthSession {
  id: string;
  account_id: string;
  family_id: string;
  device_id: string | null;
  created_at: Date;
  expires_at: Date;
  consumed_at: Date | null;
  revoked_at: Date | null;
}

export type SessionRotationResult =
  | {
      status: 'ROTATED';
      session: AuthSession;
    }
  | {
      status: 'INVALID';
    }
  | {
      status: 'REUSE_DETECTED';
    };

const SESSION_COLUMNS = `
  id,
  account_id,
  family_id,
  device_id,
  created_at,
  expires_at,
  consumed_at,
  revoked_at
`;

@Injectable()
export class AuthSessionRepository {
  // All operations must run inside
  // AuthRepository.withTransaction().
  // Lock order: account first, session second.

  private validateHash(value: string): void {
    if (!/^[0-9a-f]{64}$/.test(value)) {
      throw new TypeError(
        'Invalid refresh credential hash',
      );
    }
  }

  private async lockAccount(
    client: SqlClient,
    accountId: string,
  ): Promise<boolean | null> {
    const result = await client.query<{
      eligible: boolean;
    }>(
      `
      SELECT (
        is_active = TRUE
        AND (
          locked_until IS NULL
          OR locked_until <= statement_timestamp()
        )
      ) AS eligible

      FROM public.auth_accounts

      WHERE id = $1

      FOR UPDATE
      `,
      [accountId],
    );

    return result.rows[0]?.eligible ?? null;
  }

  async findAccountIdByRefreshHash(
    client: SqlClient,
    refreshHash: string,
  ): Promise<string | null> {
    this.validateHash(refreshHash);

    const result = await client.query<{
      account_id: string;
    }>(
      `
      SELECT account_id

      FROM public.auth_sessions

      WHERE refresh_token_hash = $1
      `,
      [refreshHash],
    );

    return result.rows[0]?.account_id ?? null;
  }

  async createSession(
    client: SqlClient,
    accountId: string,
    refreshHash: string,
    ttlSeconds: number,
    deviceId?: string,
  ): Promise<AuthSession | null> {
    this.validateHash(refreshHash);

    if (
      !Number.isSafeInteger(ttlSeconds) ||
      ttlSeconds <= 0 ||
      ttlSeconds > 2_147_483_647
    ) {
      throw new TypeError(
        'Invalid session lifetime',
      );
    }

    const eligible = await this.lockAccount(
      client,
      accountId,
    );

    if (eligible !== true) {
      return null;
    }

    const result = await client.query<AuthSession>(
      `
      INSERT INTO public.auth_sessions (
        account_id,
        refresh_token_hash,
        device_id,
        created_at,
        expires_at
      )

      VALUES (
        $1,
        $2,
        $3,
        statement_timestamp(),
        statement_timestamp()
          + make_interval(secs => $4::integer)
      )

      RETURNING ${SESSION_COLUMNS}
      `,
      [
        accountId,
        refreshHash,
        deviceId ?? null,
        ttlSeconds,
      ],
    );

    return result.rows[0] ?? null;
  }

  private async revokeRows(
    client: SqlClient,
    accountId: string,
    familyId: string | null,
  ): Promise<number> {
    const result = await client.query<{
      id: string;
    }>(
      `
      UPDATE public.auth_sessions

      SET revoked_at = statement_timestamp()

      WHERE account_id = $1
        AND revoked_at IS NULL
        AND (
          $2::uuid IS NULL
          OR family_id = $2::uuid
        )

      RETURNING id
      `,
      [accountId, familyId],
    );

    return result.rows.length;
  }

  async revokeFamily(
    client: SqlClient,
    accountId: string,
    familyId: string,
  ): Promise<number> {
    const account = await this.lockAccount(
      client,
      accountId,
    );

    if (account === null) {
      return 0;
    }

    return this.revokeRows(
      client,
      accountId,
      familyId,
    );
  }

  async revokeAllSessions(
    client: SqlClient,
    accountId: string,
  ): Promise<number> {
    const account = await this.lockAccount(
      client,
      accountId,
    );

    if (account === null) {
      return 0;
    }

    return this.revokeRows(
      client,
      accountId,
      null,
    );
  }

  async revokeFamilyByRefreshHash(
    client: SqlClient,
    refreshHash: string,
  ): Promise<number> {
    this.validateHash(refreshHash);

    const accountLookup = await client.query<{
      account_id: string;
    }>(
      `
      SELECT account_id
      FROM public.auth_sessions
      WHERE refresh_token_hash = $1
      `,
      [refreshHash],
    );

    const accountId = accountLookup.rows[0]?.account_id;
    if (!accountId) {
      return 0;
    }

    // Keep the authentication lock order identical to refresh/create:
    // account first, then the session row.
    const account = await this.lockAccount(
      client,
      accountId,
    );

    if (account === null) {
      return 0;
    }

    const sessionLookup = await client.query<{
      family_id: string;
    }>(
      `
      SELECT family_id
      FROM public.auth_sessions
      WHERE account_id = $1
        AND refresh_token_hash = $2
      FOR UPDATE
      `,
      [accountId, refreshHash],
    );

    const familyId = sessionLookup.rows[0]?.family_id;
    if (!familyId) {
      return 0;
    }

    return this.revokeRows(
      client,
      accountId,
      familyId,
    );
  }

  async rotateSession(
    client: SqlClient,
    currentHash: string,
    nextHash: string,
  ): Promise<SessionRotationResult> {
    this.validateHash(currentHash);
    this.validateHash(nextHash);

    if (currentHash === nextHash) {
      throw new TypeError(
        'Rotation requires a different credential',
      );
    }

    const accountId =
      await this.findAccountIdByRefreshHash(
        client,
        currentHash,
      );

    if (!accountId) {
      return { status: 'INVALID' };
    }

    const eligible = await this.lockAccount(
      client,
      accountId,
    );

    if (eligible === null) {
      return { status: 'INVALID' };
    }

    const lookup =
      await client.query<AuthSession>(
        `
        SELECT ${SESSION_COLUMNS}

        FROM public.auth_sessions

        WHERE account_id = $1
          AND refresh_token_hash = $2

        FOR UPDATE
        `,
        [accountId, currentHash],
      );

    const current = lookup.rows[0];

    if (!current) {
      return { status: 'INVALID' };
    }

    // A consumed credential has already been rotated.
    // Revoke its family to prevent further replay.
    if (current.consumed_at !== null) {
      await this.revokeRows(
        client,
        accountId,
        current.family_id,
      );

      return { status: 'REUSE_DETECTED' };
    }

    if (
      eligible !== true ||
      current.revoked_at !== null
    ) {
      return { status: 'INVALID' };
    }

    // Consume the old session and create its replacement
    // atomically, preserving the original expiration.
    const rotated =
      await client.query<AuthSession>(
        `
        WITH consumed AS (
          UPDATE public.auth_sessions

          SET consumed_at = statement_timestamp()

          WHERE id = $1
            AND account_id = $2
            AND consumed_at IS NULL
            AND revoked_at IS NULL
            AND expires_at > statement_timestamp()

          RETURNING
            account_id,
            family_id,
            device_id,
            expires_at
        )

        INSERT INTO public.auth_sessions (
          account_id,
          family_id,
          refresh_token_hash,
          device_id,
          created_at,
          expires_at
        )

        SELECT
          account_id,
          family_id,
          $3,
          device_id,
          statement_timestamp(),
          expires_at

        FROM consumed

        RETURNING ${SESSION_COLUMNS}
        `,
        [
          current.id,
          accountId,
          nextHash,
        ],
      );

    const session = rotated.rows[0];

    if (!session) {
      return { status: 'INVALID' };
    }

    return {
      status: 'ROTATED',
      session,
    };
  }
}
