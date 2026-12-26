BEGIN;

DO $$
BEGIN
  IF current_database() <> 'taxbook_sales_test' THEN
    RAISE EXCEPTION 'Migration requires taxbook_sales_test';
  END IF;
END
$$;

-- Legacy orders and historical review rows are untouched.
ALTER TABLE public.sales ADD COLUMN IF NOT EXISTS posting_entry_date DATE;
ALTER TABLE public.sales
  DROP CONSTRAINT IF EXISTS sales_posting_entry_date_check,
  ADD CONSTRAINT sales_posting_entry_date_check CHECK (
    (posting_version IS DISTINCT FROM 2 AND posting_entry_date IS NULL) OR
    (posting_version IS NOT DISTINCT FROM 2 AND posting_entry_date IS NOT NULL)
  ) NOT VALID;

CREATE OR REPLACE FUNCTION public.guard_sale_posting_identity()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (NEW.posting_version, NEW.request_fingerprint, NEW.posting_entry_date)
      IS DISTINCT FROM (OLD.posting_version, OLD.request_fingerprint, OLD.posting_entry_date) THEN
    RAISE EXCEPTION 'Sale posting identity is immutable' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END
$$;

CREATE OR REPLACE TRIGGER sales_posting_identity_immutable
BEFORE UPDATE OF posting_version, request_fingerprint, posting_entry_date ON public.sales
FOR EACH ROW EXECUTE FUNCTION public.guard_sale_posting_identity();

ALTER TABLE public.sales_sync_review
  DROP CONSTRAINT IF EXISTS sales_sync_review_posting_contract_check,
  ADD CONSTRAINT sales_sync_review_posting_contract_check CHECK (
    (posting_version IS NULL AND request_fingerprint IS NULL AND revenue_projection IS NULL
      AND reason NOT IN ('SECTOR_POSTING_UNSUPPORTED', 'SECTOR_SNAPSHOT_UNVERIFIED')) OR
    (posting_version IS NOT DISTINCT FROM 2 AND request_fingerprint IS NOT NULL
      AND request_fingerprint ~ '^[0-9a-f]{64}$' AND (
        (reason = 'SECTOR_POSTING_UNSUPPORTED' AND revenue_projection IS NOT NULL
          AND jsonb_typeof(revenue_projection) = 'object') OR
        (reason <> 'SECTOR_POSTING_UNSUPPORTED' AND revenue_projection IS NULL)
      ))
  );

COMMIT;
