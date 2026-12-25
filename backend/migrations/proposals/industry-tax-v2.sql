-- Proposal only: do not register or execute until Quang Dung assigns the next
-- migration number and the Sales/Catalog contract carries activity_code.
-- Supports the BA v2 draft taxonomy without changing historical rows.
BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION 'Industry taxonomy proposal is restricted to taxbook_sales_test';
    END IF;
END
$$;

ALTER TABLE public.products
    DROP CONSTRAINT IF EXISTS products_sector_code_check;
ALTER TABLE public.products
    ADD CONSTRAINT products_sector_code_check CHECK (sector_code IN (
        'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT',
        'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'
    ));
ALTER TABLE public.products ADD COLUMN IF NOT EXISTS activity_code TEXT;

ALTER TABLE public.sales_accounting_config
    DROP CONSTRAINT IF EXISTS sales_accounting_config_sector_code_check;
ALTER TABLE public.sales_accounting_config
    ADD CONSTRAINT sales_accounting_config_sector_code_check CHECK (sector_code IN (
        'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT',
        'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'
    ));

ALTER TABLE public.households
    DROP CONSTRAINT IF EXISTS households_sector_code_check;
ALTER TABLE public.households
    ADD CONSTRAINT households_sector_code_check CHECK (
        sector_code IS NULL OR sector_code IN (
            'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT',
            'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'
        )
    );

-- Ledger activity is an immutable posting attribute used by Tax snapshots.
ALTER TABLE public.ledger_entry ADD COLUMN IF NOT EXISTS activity_code TEXT;

COMMIT;
