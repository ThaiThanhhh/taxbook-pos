BEGIN;

DO $$
BEGIN
  IF current_database() <> 'taxbook_sales_test' THEN
    RAISE EXCEPTION 'Migration requires taxbook_sales_test';
  END IF;
END
$$;

-- Upgrade an existing sandbox to the schema used by Bao's Ledger and Tax.
-- This migration adds storage only. It does not enable a Sales refund API
-- or insert, approve or select tax parameters.
CREATE TABLE IF NOT EXISTS public.ledger_sale_refund (
  household_id text NOT NULL,
  refund_id text NOT NULL,
  sale_id text NOT NULL,
  entry_date date NOT NULL,
  amount_vnd bigint NOT NULL CHECK (amount_vnd > 0 AND amount_vnd <= 9007199254740991),
  sector_amounts jsonb NOT NULL CHECK (jsonb_typeof(sector_amounts)='array'),
  payments jsonb NOT NULL CHECK (jsonb_typeof(payments)='array'),
  reason text NOT NULL CHECK (length(reason) BETWEEN 1 AND 500),
  fingerprint text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (household_id, refund_id)
);
CREATE INDEX IF NOT EXISTS ledger_sale_refund_sale_idx
  ON public.ledger_sale_refund (household_id, sale_id, entry_date, refund_id);

CREATE OR REPLACE FUNCTION public.guard_tax_param_set_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.status = 'APPROVED' THEN
      RAISE EXCEPTION 'Approved tax parameters are immutable' USING ERRCODE = '23514';
    END IF;
    RETURN OLD;
  END IF;

  IF OLD.version IS DISTINCT FROM NEW.version THEN
    RAISE EXCEPTION 'Tax parameter versions are immutable' USING ERRCODE = '23514';
  END IF;
  IF OLD.status = 'APPROVED' THEN
    RAISE EXCEPTION 'Approved tax parameters are immutable' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
CREATE OR REPLACE TRIGGER tax_param_set_immutable_guard
BEFORE UPDATE OR DELETE ON public.tax_param_set
FOR EACH ROW EXECUTE FUNCTION public.guard_tax_param_set_mutation();

CREATE TABLE IF NOT EXISTS public.tax_param_audit (
  id uuid PRIMARY KEY,
  param_set_id uuid NOT NULL REFERENCES public.tax_param_set(id) ON DELETE RESTRICT,
  actor_role text NOT NULL CHECK (actor_role='ADMIN'), action text NOT NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS tax_param_audit_page_idx
  ON public.tax_param_audit(param_set_id,created_at,id);

-- Fresh bootstrap already has a UNIQUE constraint with this column pair.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM pg_constraint
    WHERE conrelid = 'public.tax_period'::regclass
      AND contype = 'u'
      AND pg_get_constraintdef(oid) = 'UNIQUE (household_id, id)'
  ) THEN
    CREATE UNIQUE INDEX IF NOT EXISTS tax_period_household_id_unique
      ON public.tax_period(household_id,id);
  END IF;
END
$$;
CREATE TABLE IF NOT EXISTS public.tax_period_audit (
  id uuid PRIMARY KEY, household_id text NOT NULL, period_id uuid NOT NULL,
  actor_role text NOT NULL CHECK (actor_role IN ('OWNER','ACCOUNTANT','ADMIN')),
  action text NOT NULL, details jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (household_id,period_id) REFERENCES public.tax_period(household_id,id) ON DELETE RESTRICT
);
CREATE INDEX IF NOT EXISTS tax_period_audit_page_idx
  ON public.tax_period_audit(household_id,period_id,created_at,id);

COMMIT;
