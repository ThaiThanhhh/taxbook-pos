BEGIN;
DO $$
BEGIN
  IF current_database() <> 'taxbook_sales_test' THEN
    RAISE EXCEPTION 'Migration requires taxbook_sales_test';
  END IF;
END
$$;

ALTER TABLE public.sales DROP CONSTRAINT IF EXISTS sales_status_check,
  ADD CONSTRAINT sales_status_check CHECK (status IN ('PENDING_SYNC','SYNCED','INVOICED','CANCELED','REFUNDED'));

CREATE TABLE IF NOT EXISTS public.sales_full_refunds (
  refund_id UUID PRIMARY KEY,
  household_id TEXT NOT NULL,
  sale_id TEXT NOT NULL UNIQUE REFERENCES public.sales(id) ON DELETE RESTRICT,
  request_key UUID NOT NULL,
  request_fingerprint TEXT NOT NULL CHECK (request_fingerprint ~ '^[0-9a-f]{64}$'),
  amount_vnd BIGINT NOT NULL CHECK (amount_vnd BETWEEN 1 AND 9007199254740991),
  entry_date DATE NOT NULL,
  reason TEXT NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
  sector_amounts JSONB NOT NULL CHECK (jsonb_typeof(sector_amounts)='array'),
  returned_items JSONB NOT NULL CHECK (jsonb_typeof(returned_items)='array'),
  confirmation_kind TEXT NOT NULL CHECK (confirmation_kind='SANDBOX'),
  confirmation_reference TEXT NOT NULL UNIQUE,
  confirmed_at TIMESTAMPTZ NOT NULL,
  UNIQUE (household_id, request_key)
);

CREATE TABLE IF NOT EXISTS public.sales_refund_payments (
  refund_id UUID NOT NULL REFERENCES public.sales_full_refunds(refund_id) ON DELETE RESTRICT,
  method TEXT NOT NULL CHECK (method IN ('CASH','QR_TRANSFER','CARD')),
  amount_vnd BIGINT NOT NULL CHECK (amount_vnd BETWEEN 1 AND 9007199254740991),
  PRIMARY KEY (refund_id, method)
);
COMMIT;
