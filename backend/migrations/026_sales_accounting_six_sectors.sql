BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION 'Migration requires taxbook_sales_test';
    END IF;
END
$$;

ALTER TABLE public.sales_accounting_config
    DROP CONSTRAINT sales_accounting_config_sector_code_check,
    ADD CONSTRAINT sales_accounting_config_sector_code_check CHECK (sector_code IN (
        'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT',
        'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'
    ));

INSERT INTO public.sales_accounting_config (household_id, sector_code, time_zone)
SELECT household_id, sector_code, 'Asia/Ho_Chi_Minh'
FROM public.households
WHERE onboarding_completed_at IS NOT NULL
  AND sector_code IN (
      'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT',
      'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'
  )
ON CONFLICT (household_id) DO NOTHING;

COMMIT;
