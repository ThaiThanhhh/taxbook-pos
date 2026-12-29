import { Injectable } from '@nestjs/common';

import {
  Database,
  type SqlClient,
} from '../../common/database';

export type AuthRole =
  | 'OWNER'
  | 'STAFF'
  | 'ACCOUNTANT'
  | 'ADMIN';

export interface AuthAccount {
  id: string;
  phone: string;
  full_name?: string | null;
  pin_hash: string;
  household_id: string;
  household_setup_done?: boolean | null;
  role: AuthRole;
  is_active: boolean;
  failed_login_count: number;
  locked_until: Date | null;
  created_at: Date;
  updated_at: Date;
}

export const MAX_FAILED_LOGIN_ATTEMPTS = 5;

export const LOGIN_LOCK_MINUTES = 5;

@Injectable()
export class AuthRepository {
  constructor(
    private readonly database: Database,
  ) {}

  // Bao ve giao dich Authentication trong sandbox.
  async withTransaction<T>(
    work: (client: SqlClient) => Promise<T>,
  ): Promise<T> {
    return this.database.transaction(
      async (client) => {
        const result = await client.query<{
          database_name: string;
        }>(
          'SELECT current_database() AS database_name',
        );

        if (
          result.rows[0]?.database_name !==
          'taxbook_sales_test'
        ) {
          throw new Error(
            'Authentication requires taxbook_sales_test',
          );
        }

        return work(client);
      },
    );
  }

  // Lay thoi gian hien tai cua PostgreSQL.
  async getDatabaseTime(
    client: SqlClient,
  ): Promise<Date> {
    const result = await client.query<{
      database_time: Date;
    }>(
      'SELECT clock_timestamp() AS database_time',
    );

    return result.rows[0].database_time;
  }

  // Tim va khoa tai khoan theo so dien thoai.
  async lockAccountByPhone(
    client: SqlClient,
    phone: string,
  ): Promise<AuthAccount | null> {
    const result = await client.query<AuthAccount>(
      `
      SELECT
        a.id,
        a.phone,
        a.full_name,
        a.pin_hash,
        a.household_id,
        CASE
          WHEN h.household_id IS NULL THEN NULL
          ELSE h.onboarding_completed_at IS NOT NULL
        END AS household_setup_done,
        a.role,
        a.is_active,
        a.failed_login_count,
        a.locked_until,
        a.created_at,
        a.updated_at
      FROM public.auth_accounts a
      LEFT JOIN public.households h
        ON h.household_id = a.household_id
      WHERE a.phone = $1
      FOR UPDATE OF a
      `,
      [phone],
    );

    return result.rows[0] ?? null;
  }

  // Tim va khoa tai khoan theo ID.
  async lockAccountById(
    client: SqlClient,
    accountId: string,
  ): Promise<AuthAccount | null> {
    const result = await client.query<AuthAccount>(
      `
      SELECT
        a.id,
        a.phone,
        a.full_name,
        a.pin_hash,
        a.household_id,
        CASE
          WHEN h.household_id IS NULL THEN NULL
          ELSE h.onboarding_completed_at IS NOT NULL
        END AS household_setup_done,
        a.role,
        a.is_active,
        a.failed_login_count,
        a.locked_until,
        a.created_at,
        a.updated_at
      FROM public.auth_accounts a
      LEFT JOIN public.households h
        ON h.household_id = a.household_id
      WHERE a.id = $1
      FOR UPDATE OF a
      `,
      [accountId],
    );

    return result.rows[0] ?? null;
  }

  // Kiem tra tai khoan co dang bi khoa hay khong.
  isAccountLocked(
    account: AuthAccount,
    databaseTime: Date,
  ): boolean {
    return (
      account.locked_until !== null &&
      account.locked_until.getTime() >
        databaseTime.getTime()
    );
  }

  // Tang so lan nhap PIN sai.
  // Khoa 5 phut neu sai 5 lan lien tiep.
  async recordFailedLogin(
    client: SqlClient,
    accountId: string,
  ): Promise<AuthAccount | null> {
    const result = await client.query<AuthAccount>(
      `
      UPDATE public.auth_accounts
      SET
        failed_login_count = CASE
          WHEN locked_until IS NOT NULL THEN 1
          ELSE LEAST(
            failed_login_count,
            $2::integer - 1
          ) + 1
        END,

        locked_until = CASE
          WHEN locked_until IS NULL
            AND failed_login_count >=
              $2::integer - 1
          THEN statement_timestamp()
            + make_interval(mins => $3::integer)
          ELSE NULL
        END,

        updated_at = statement_timestamp()

      WHERE id = $1
        AND is_active = TRUE
        AND (
          locked_until IS NULL
          OR locked_until <= statement_timestamp()
        )

      RETURNING *
      `,
      [
        accountId,
        MAX_FAILED_LOGIN_ATTEMPTS,
        LOGIN_LOCK_MINUTES,
      ],
    );

    const account = result.rows[0] ?? null;

    // Thu hoi cac challenge OTP dang cho
    // neu tai khoan vua bi khoa.
    if (account?.locked_until) {
      await client.query(
        `
        UPDATE public.auth_otp_challenges
        SET revoked_at = statement_timestamp()
        WHERE account_id = $1
          AND consumed_at IS NULL
          AND revoked_at IS NULL
        `,
        [accountId],
      );
    }

    return account;
  }

  // Reset so lan nhap PIN sai sau khi PIN hop le.
  async resetFailedLogin(
    client: SqlClient,
    accountId: string,
  ): Promise<boolean> {
    const result = await client.query<{
      id: string;
    }>(
      `
      UPDATE public.auth_accounts
      SET
        failed_login_count = 0,
        locked_until = NULL,
        updated_at = statement_timestamp()

      WHERE id = $1
        AND is_active = TRUE
        AND (
          locked_until IS NULL
          OR locked_until <= statement_timestamp()
        )

      RETURNING id
      `,
      [accountId],
    );

    return result.rows.length === 1;
  }
}
