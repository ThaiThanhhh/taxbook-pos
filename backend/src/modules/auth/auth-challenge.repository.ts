import { Injectable } from '@nestjs/common';

import type {
  SqlClient,
} from '../../common/database';

export const OTP_CHALLENGE_TTL_SECONDS = 300;

export interface AuthOtpChallenge {
  id: string;
  account_id: string;
  device_id: string | null;
  created_at: Date;
  expires_at: Date;
  consumed_at: Date | null;
  revoked_at: Date | null;
}

@Injectable()
export class AuthChallengeRepository {
  // Caller must lock the account first.
  // All write operations must run inside
  // AuthRepository.withTransaction().

  // Thu hoi tat ca challenge cu cua tai khoan.
  async revokePendingChallenges(
    client: SqlClient,
    accountId: string,
  ): Promise<number> {
    const result = await client.query<{
      id: string;
    }>(
      `
      UPDATE public.auth_otp_challenges
      SET revoked_at = statement_timestamp()

      WHERE account_id = $1
        AND consumed_at IS NULL
        AND revoked_at IS NULL

      RETURNING id
      `,
      [accountId],
    );

    return result.rows.length;
  }

  // Tao challenge sau khi PIN da duoc xac minh.
  async createChallenge(
    client: SqlClient,
    accountId: string,
    deviceId?: string,
  ): Promise<AuthOtpChallenge | null> {
    const eligible = await client.query<{
      id: string;
    }>(
      `
      SELECT id
      FROM public.auth_accounts

      WHERE id = $1
        AND is_active = TRUE
        AND (
          locked_until IS NULL
          OR locked_until <= statement_timestamp()
        )
      `,
      [accountId],
    );

    if (eligible.rows.length !== 1) {
      return null;
    }

    await this.revokePendingChallenges(
      client,
      accountId,
    );

    const result =
      await client.query<AuthOtpChallenge>(
        `
        INSERT INTO public.auth_otp_challenges (
          account_id,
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
          accountId,
          deviceId ?? null,
          OTP_CHALLENGE_TTL_SECONDS,
        ],
      );

    return result.rows[0] ?? null;
  }

  // Tim account ID truoc khi khoa account.
  // Khong khoa challenge tai buoc nay.
  async findAccountIdByChallengeId(
    client: SqlClient,
    challengeId: string,
  ): Promise<string | null> {
    const result = await client.query<{
      account_id: string;
    }>(
      `
      SELECT account_id

      FROM public.auth_otp_challenges

      WHERE id = $1
      `,
      [challengeId],
    );

    return result.rows[0]?.account_id ?? null;
  }

  // Khoa challenge sau khi da khoa account.
  async lockChallengeById(
    client: SqlClient,
    accountId: string,
    challengeId: string,
  ): Promise<AuthOtpChallenge | null> {
    const result =
      await client.query<AuthOtpChallenge>(
        `
        SELECT
          id,
          account_id,
          device_id,
          created_at,
          expires_at,
          consumed_at,
          revoked_at

        FROM public.auth_otp_challenges

        WHERE id = $1
          AND account_id = $2

        FOR UPDATE
        `,
        [
          challengeId,
          accountId,
        ],
      );

    return result.rows[0] ?? null;
  }

  // Kiem tra challenge con kha dung.
  isChallengeUsable(
    challenge: AuthOtpChallenge,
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

  // Chi goi sau khi Firebase ID Token
  // da duoc xac minh thanh cong.
  async consumeChallenge(
    client: SqlClient,
    accountId: string,
    challengeId: string,
    authenticatedAt: Date,
  ): Promise<boolean> {
    const result = await client.query<{
      id: string;
    }>(
      `
      UPDATE public.auth_otp_challenges AS c

      SET consumed_at = statement_timestamp()

      WHERE c.id = $1
        AND c.account_id = $2

        AND c.consumed_at IS NULL
        AND c.revoked_at IS NULL

        AND c.created_at <= statement_timestamp()
        AND c.expires_at > statement_timestamp()

        AND $3::timestamptz > c.created_at
        AND $3::timestamptz < c.expires_at
        AND $3::timestamptz <= statement_timestamp()

        AND EXISTS (
          SELECT 1
          FROM public.auth_accounts AS a

          WHERE a.id = c.account_id
            AND a.is_active = TRUE
            AND (
              a.locked_until IS NULL
              OR a.locked_until
                <= statement_timestamp()
            )
        )

      RETURNING c.id
      `,
      [
        challengeId,
        accountId,
        authenticatedAt,
      ],
    );

    return result.rows.length === 1;
  }
}