import { Injectable } from '@nestjs/common';
import { randomUUID } from 'node:crypto';

import type { SqlClient } from '../../common/database';
import type { AuthAccount } from './auth.repository';

export const REGISTRATION_CHALLENGE_TTL_SECONDS = 300;
export const REGISTRATION_RESEND_SECONDS = 30;
export const REGISTRATION_MAX_CHALLENGES = 3;

export interface RegistrationChallenge {
  id: string;
  phone: string;
  device_id: string | null;
  created_at: Date;
  expires_at: Date;
  consumed_at: Date | null;
  revoked_at: Date | null;
}

export interface RegisteredAccount extends AuthAccount {
  full_name: string;
  terms_accepted_at: Date;
}

export interface CreateOwnerInput {
  phone: string;
  fullName: string;
  pinHash: string;
  taxCode?: string;
}

export type RegistrationChallengeResult =
  | {
      status: 'CREATED';
      challenge: RegistrationChallenge;
    }
  | {
      status: 'RATE_LIMITED';
      retryAfterSeconds: number;
    };

@Injectable()
export class AuthRegistrationRepository {
  // All operations run inside AuthRepository.withTransaction().
  // Lock order: phone first, challenge second.

  async lockPhone(
    client: SqlClient,
    phone: string,
  ): Promise<void> {
    if (
      phone.length !== 10 ||
      !/^0[0-9]{9}$/.test(phone)
    ) {
      throw new TypeError('Invalid registration phone');
    }

    await client.query(
      `
      SELECT pg_advisory_xact_lock(
        hashtextextended(
          'auth-registration:' || $1::text,
          0
        )
      )
      `,
      [phone],
    );
  }

  async createChallenge(
    client: SqlClient,
    phone: string,
    deviceId?: string,
  ): Promise<RegistrationChallengeResult> {
    await this.lockPhone(client, phone);

    const rate = await client.query<{
      total: number;
      first_created: Date | null;
      last_created: Date | null;
      checked_at: Date;
    }>(
      `
      SELECT
        COUNT(*)::integer AS total,
        MIN(created_at) AS first_created,
        MAX(created_at) AS last_created,
        statement_timestamp() AS checked_at

      FROM public.auth_registration_challenges

      WHERE phone = $1
        AND created_at >
          statement_timestamp()
          - make_interval(secs => $2::integer)
      `,
      [
        phone,
        REGISTRATION_CHALLENGE_TTL_SECONDS,
      ],
    );

    const state = rate.rows[0];
    const now = state.checked_at.getTime();

    let retryAfterSeconds = 0;

    if (state.last_created) {
      retryAfterSeconds = Math.max(
        retryAfterSeconds,
        Math.ceil(
          (
            state.last_created.getTime()
            + REGISTRATION_RESEND_SECONDS * 1000
            - now
          ) / 1000,
        ),
      );
    }

    if (
      state.total >= REGISTRATION_MAX_CHALLENGES &&
      state.first_created
    ) {
      retryAfterSeconds = Math.max(
        retryAfterSeconds,
        Math.ceil(
          (
            state.first_created.getTime()
            + REGISTRATION_CHALLENGE_TTL_SECONDS * 1000
            - now
          ) / 1000,
        ),
      );
    }

    if (retryAfterSeconds > 0) {
      return {
        status: 'RATE_LIMITED',
        retryAfterSeconds,
      };
    }

    // Do not reveal whether the phone already has an account.
    // Do not revoke older challenges on an anonymous request.

    const result =
      await client.query<RegistrationChallenge>(
        `
        INSERT INTO public.auth_registration_challenges (
          phone,
          device_id,
          created_at,
          expires_at
        )

        VALUES (
          $1,
          $2,
          statement_timestamp(),
          statement_timestamp()
            + make_interval(secs => $3::integer)
        )

        RETURNING *
        `,
        [
          phone,
          deviceId ?? null,
          REGISTRATION_CHALLENGE_TTL_SECONDS,
        ],
      );

    return {
      status: 'CREATED',
      challenge: result.rows[0],
    };
  }

  async findChallenge(
    client: SqlClient,
    challengeId: string,
    phone: string,
  ): Promise<RegistrationChallenge | null> {
    const result =
      await client.query<RegistrationChallenge>(
        `
        SELECT *
        FROM public.auth_registration_challenges
        WHERE id = $1
          AND phone = $2
        `,
        [challengeId, phone],
      );

    return result.rows[0] ?? null;
  }

  async lockChallenge(
    client: SqlClient,
    challengeId: string,
    phone: string,
  ): Promise<RegistrationChallenge | null> {
    await this.lockPhone(client, phone);

    const result =
      await client.query<RegistrationChallenge>(
        `
        SELECT *
        FROM public.auth_registration_challenges
        WHERE id = $1
          AND phone = $2
        FOR UPDATE
        `,
        [challengeId, phone],
      );

    return result.rows[0] ?? null;
  }

  isChallengeUsable(
    challenge: RegistrationChallenge,
    databaseTime: Date,
  ): boolean {
    const now = databaseTime.getTime();

    return (
      challenge.consumed_at === null &&
      challenge.revoked_at === null &&
      challenge.created_at.getTime() <= now &&
      challenge.expires_at.getTime() > now
    );
  }

  async consumeChallenge(
    client: SqlClient,
    challengeId: string,
    phone: string,
    authenticatedAt: Date,
  ): Promise<boolean> {
    await this.lockPhone(client, phone);

    const result = await client.query<{ id: string }>(
      `
      UPDATE public.auth_registration_challenges

      SET consumed_at = statement_timestamp()

      WHERE id = $1
        AND phone = $2
        AND consumed_at IS NULL
        AND revoked_at IS NULL
        AND created_at <= statement_timestamp()
        AND expires_at > statement_timestamp()
        AND $3::timestamptz > created_at
        AND $3::timestamptz < expires_at
        AND $3::timestamptz <= statement_timestamp()

      RETURNING id
      `,
      [
        challengeId,
        phone,
        authenticatedAt,
      ],
    );

    return result.rows.length === 1;
  }

  async createOwnerAndHousehold(
    client: SqlClient,
    input: CreateOwnerInput,
  ): Promise<RegisteredAccount | null> {
    await this.lockPhone(client, input.phone);

    if (
      !/^scrypt-v1\$[0-9a-f]{32}\$[0-9a-f]{64}(?![\s\S])/
        .test(input.pinHash)
    ) {
      throw new TypeError('Invalid PIN hash');
    }

    const householdId = randomUUID();

    const result =
      await client.query<RegisteredAccount>(
        `
        INSERT INTO public.auth_accounts (
          phone,
          pin_hash,
          household_id,
          role,
          full_name,
          terms_accepted_at
        )

        VALUES (
          $1,
          $2,
          $3,
          'OWNER',
          $4,
          statement_timestamp()
        )

        ON CONFLICT (phone) DO NOTHING

        RETURNING
          id,
          phone,
          pin_hash,
          household_id,
          role,
          full_name,
          terms_accepted_at,
          is_active,
          failed_login_count,
          locked_until,
          created_at,
          updated_at
        `,
        [
          input.phone,
          input.pinHash,
          householdId,
          input.fullName,
        ],
      );

    const account = result.rows[0];

    if (!account) {
      return null;
    }

    await client.query(
      `
      INSERT INTO public.households (
        household_id,
        owner_account_id,
        owner_name,
        tax_code
      )

      VALUES ($1, $2, $3, $4)
      `,
      [
        householdId,
        account.id,
        input.fullName,
        input.taxCode ?? null,
      ],
    );

    return account;
  }

  async revokePendingChallenges(
    client: SqlClient,
    phone: string,
  ): Promise<number> {
    await this.lockPhone(client, phone);

    const result = await client.query<{ id: string }>(
      `
      UPDATE public.auth_registration_challenges

      SET revoked_at = statement_timestamp()

      WHERE phone = $1
        AND consumed_at IS NULL
        AND revoked_at IS NULL

      RETURNING id
      `,
      [phone],
    );

    return result.rows.length;
  }
}
