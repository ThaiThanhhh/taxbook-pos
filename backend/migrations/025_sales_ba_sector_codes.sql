BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION 'Migration requires taxbook_sales_test';
    END IF;
END
$$;

ALTER TABLE public.households
    DROP CONSTRAINT IF EXISTS households_sector_code_check,
    ADD CONSTRAINT households_sector_code_check CHECK (
        sector_code IS NULL OR sector_code IN (
            'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT',
            'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'
        )
    );

ALTER TABLE public.products
    DROP CONSTRAINT products_sector_code_check,
    ADD CONSTRAINT products_sector_code_check CHECK (sector_code IN (
        'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT',
        'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'
    ));

ALTER TABLE public.product_revisions
    DROP CONSTRAINT product_revisions_sector_code_check,
    ADD CONSTRAINT product_revisions_sector_code_check CHECK (sector_code IN (
        'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT',
        'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'
    ));

ALTER TABLE public.sale_items
    DROP CONSTRAINT sale_items_sector_snapshot_check,
    ADD CONSTRAINT sale_items_sector_snapshot_check CHECK (
        num_nonnulls(sector_code_snapshot, product_version_snapshot,
                     allocated_discount_vnd, net_revenue_vnd) = 0 OR (
            num_nonnulls(sector_code_snapshot, product_version_snapshot,
                         allocated_discount_vnd, net_revenue_vnd) = 4 AND
            sector_code_snapshot IN (
                'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT',
                'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'
            ) AND
            product_version_snapshot >= 1 AND
            allocated_discount_vnd BETWEEN 0 AND LEAST(line_total_vnd, 9007199254740991) AND
            net_revenue_vnd BETWEEN 0 AND 9007199254740991 AND
            net_revenue_vnd = line_total_vnd - allocated_discount_vnd
        )
    );

COMMIT;
