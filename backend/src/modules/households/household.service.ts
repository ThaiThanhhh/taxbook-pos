import {
  ForbiddenException,
  Injectable,
  NotFoundException,
  UnauthorizedException,
} from '@nestjs/common';
import { isUUID } from 'class-validator';
import { Database } from '../../common/database';
import type { Principal } from '../../common/http';
import type { OnboardingDto } from './household.controller';

const fields = `h.household_id, h.owner_name, h.shop_name, h.address, h.business_phone,
  h.tax_code, h.sector_code, h.onboarding_completed_at, h.updated_at,
  h.onboarding_completed_at IS NOT NULL AS household_setup_done`;

const SALES_ACCOUNTING_SECTORS = [
  'GOODS_DISTRIBUTION',
  'SERVICE',
  'PRODUCTION_TRANSPORT',
] as const;

@Injectable()
export class HouseholdService {
  constructor(private readonly db: Database) {}

  profile(user: Principal, input?: OnboardingDto) {
    if (!isUUID(user.sub))
      throw new UnauthorizedException('Account identity required');
    if (user.role !== 'OWNER') throw new ForbiddenException();

    return this.db.transaction(async (tx) => {
      const identity = [user.household_id, user.sub];
      const {
        rows: [current],
      } = await tx.query(
        `SELECT ${fields}
         FROM public.households h
         JOIN public.auth_accounts a ON a.id = h.owner_account_id AND a.household_id = h.household_id
         WHERE h.household_id = $1 AND a.id = $2 AND a.role = 'OWNER' AND a.is_active
         ${input ? 'FOR UPDATE OF h, a' : ''}`,
        identity,
      );
      // Do not disclose whether another owner's household exists.
      if (!current) throw new NotFoundException('Household not found');
      // Onboarding is create-once, not an edit operation. Return even later profile edits on retry.
      if (!input || current.household_setup_done) return current;

      const {
        rows: [saved],
      } = await tx.query(
        `UPDATE public.households AS h
         SET shop_name = $3, address = $4, business_phone = $5, sector_code = $6,
             onboarding_completed_at = statement_timestamp(), updated_at = statement_timestamp()
         WHERE h.household_id = $1 AND h.owner_account_id = $2 AND h.onboarding_completed_at IS NULL
         RETURNING ${fields}`,
        [
          ...identity,
          input.shop_name,
          input.address ?? null,
          input.business_phone ?? null,
          input.sector_code,
        ],
      );
      if (!saved) throw new NotFoundException('Household not found');

      // Sales Accounting is initialized only for supported sectors. The
      // household row is the server-side source of truth.
      await tx.query(
        `INSERT INTO public.sales_accounting_config (
           household_id, sector_code, time_zone
         )
         SELECT h.household_id, h.sector_code, 'Asia/Ho_Chi_Minh'
         FROM public.households h
         WHERE h.household_id = $1
           AND h.onboarding_completed_at IS NOT NULL
           AND h.sector_code = ANY($2::text[])
         ON CONFLICT (household_id) DO NOTHING`,
        [identity[0], SALES_ACCOUNTING_SECTORS],
      );

      return saved;
    });
  }
}
