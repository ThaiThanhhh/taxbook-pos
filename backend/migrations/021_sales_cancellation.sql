BEGIN;

DO $$
BEGIN
  IF current_database() <> 'taxbook_sales_test' THEN
    RAISE EXCEPTION 'Migration requires taxbook_sales_test';
  END IF;
END
$$;

CREATE TABLE IF NOT EXISTS public.sales_cancellations (
  sale_id TEXT PRIMARY KEY REFERENCES public.sales(id) ON DELETE RESTRICT,
  household_id TEXT NOT NULL,
  request_key UUID NOT NULL,
  reason TEXT NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (household_id, request_key)
);

ALTER TABLE public.invoice_outbox
  DROP CONSTRAINT IF EXISTS invoice_outbox_status_check,
  ADD CONSTRAINT invoice_outbox_status_check
    CHECK (status IN ('PENDING', 'PROCESSING', 'RETRY', 'ISSUED', 'FAILED', 'SUPPRESSED'));

COMMIT;
