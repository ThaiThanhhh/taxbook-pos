BEGIN;
DO $$
BEGIN
  IF current_database() <> 'taxbook_sales_test' THEN
    RAISE EXCEPTION 'Migration requires taxbook_sales_test';
  END IF;
END
$$;

-- NULL denotes the historical aggregated layout. Never infer it from current flags.
ALTER TABLE public.sales ADD COLUMN IF NOT EXISTS posting_payment_layout TEXT
  CHECK (posting_payment_layout IS NULL OR
    (posting_version IS NOT DISTINCT FROM 2 AND posting_payment_layout = 'SPLIT'));

CREATE OR REPLACE FUNCTION public.guard_sale_posting_identity()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (NEW.posting_version, NEW.request_fingerprint, NEW.posting_entry_date, NEW.posting_payment_layout)
      IS DISTINCT FROM
     (OLD.posting_version, OLD.request_fingerprint, OLD.posting_entry_date, OLD.posting_payment_layout) THEN
    RAISE EXCEPTION 'Sale posting identity is immutable' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END
$$;

CREATE OR REPLACE TRIGGER sales_posting_identity_immutable
BEFORE UPDATE OF posting_version, request_fingerprint, posting_entry_date, posting_payment_layout
ON public.sales FOR EACH ROW EXECUTE FUNCTION public.guard_sale_posting_identity();
COMMIT;
