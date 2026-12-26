BEGIN;

-- Chi cho phep thay doi database thu nghiem
DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION
            'Backfill chi duoc chay tren taxbook_sales_test';
    END IF;
END
$$;

-- DRY-RUN (read-only): execute this SELECT and review the rows before
-- applying the INSERT below on a reviewed database.
-- SELECT h.household_id, h.sector_code
-- FROM public.households h
-- LEFT JOIN public.sales_accounting_config c
--   ON c.household_id = h.household_id
-- WHERE h.onboarding_completed_at IS NOT NULL
--   AND h.sector_code IN (
--       'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT'
--   )
--   AND c.household_id IS NULL
-- ORDER BY h.household_id;

-- Only completed households in Sales-supported sectors are inserted.
-- Existing accounting configuration is never updated or overwritten.
INSERT INTO public.sales_accounting_config (
    household_id,
    sector_code,
    time_zone
)
SELECT
    h.household_id,
    h.sector_code,
    'Asia/Ho_Chi_Minh'
FROM public.households h
WHERE h.onboarding_completed_at IS NOT NULL
  AND h.sector_code IN (
      'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT'
  )
ON CONFLICT (household_id) DO NOTHING;

COMMIT;
