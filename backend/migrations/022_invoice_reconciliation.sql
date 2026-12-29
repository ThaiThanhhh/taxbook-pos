BEGIN;
DO $$
BEGIN
  IF current_database() <> 'taxbook_sales_test' THEN
    RAISE EXCEPTION 'Migration requires taxbook_sales_test';
  END IF;
END
$$;

ALTER TABLE public.invoice_outbox
  ALTER COLUMN status TYPE VARCHAR(32),
  ADD COLUMN IF NOT EXISTS manual_retry_key UUID,
  ADD COLUMN IF NOT EXISTS retry_safe BOOLEAN NOT NULL DEFAULT FALSE,
  DROP CONSTRAINT IF EXISTS invoice_outbox_status_check,
  ADD CONSTRAINT invoice_outbox_status_check CHECK (
    status IN ('PENDING', 'PROCESSING', 'RETRY', 'ISSUED', 'FAILED', 'SUPPRESSED', 'RECONCILIATION_REQUIRED')
  );
COMMIT;
