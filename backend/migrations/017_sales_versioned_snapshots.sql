BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION 'Migration requires taxbook_sales_test';
    END IF;
END
$$;

ALTER TABLE public.sales
    ADD COLUMN IF NOT EXISTS posting_version SMALLINT,
    ADD COLUMN IF NOT EXISTS request_fingerprint TEXT;

ALTER TABLE public.sales_sync_review
    ADD COLUMN IF NOT EXISTS posting_version SMALLINT,
    ADD COLUMN IF NOT EXISTS request_fingerprint TEXT,
    ADD COLUMN IF NOT EXISTS revenue_projection JSONB;

ALTER TABLE public.sale_items
    ADD COLUMN IF NOT EXISTS sector_code_snapshot TEXT,
    ADD COLUMN IF NOT EXISTS product_version_snapshot INTEGER,
    ADD COLUMN IF NOT EXISTS allocated_discount_vnd BIGINT,
    ADD COLUMN IF NOT EXISTS net_revenue_vnd BIGINT;

ALTER TABLE public.sales
    DROP CONSTRAINT IF EXISTS sales_posting_contract_check,
    ADD CONSTRAINT sales_posting_contract_check CHECK (
        (posting_version IS NULL AND request_fingerprint IS NULL) OR
        (posting_version IS NOT DISTINCT FROM 2 AND request_fingerprint IS NOT NULL
            AND request_fingerprint ~ '^[0-9a-f]{64}$')
    );

ALTER TABLE public.sales_sync_review
    DROP CONSTRAINT IF EXISTS sales_sync_review_reason_check,
    ADD CONSTRAINT sales_sync_review_reason_check CHECK (reason IN (
        'CROSS_DAY', 'FUTURE_TIME', 'INVALID_TIME', 'CLOSED_PERIOD',
        'SECTOR_POSTING_UNSUPPORTED', 'SECTOR_SNAPSHOT_UNVERIFIED'
    )),
    DROP CONSTRAINT IF EXISTS sales_sync_review_posting_contract_check,
    ADD CONSTRAINT sales_sync_review_posting_contract_check CHECK (
        (posting_version IS NULL AND request_fingerprint IS NULL AND revenue_projection IS NULL
            AND reason NOT IN ('SECTOR_POSTING_UNSUPPORTED', 'SECTOR_SNAPSHOT_UNVERIFIED')) OR
        (posting_version IS NOT DISTINCT FROM 2 AND request_fingerprint IS NOT NULL
            AND request_fingerprint ~ '^[0-9a-f]{64}$' AND (
                (reason = 'SECTOR_POSTING_UNSUPPORTED' AND revenue_projection IS NOT NULL
                    AND jsonb_typeof(revenue_projection) = 'object') OR
                (reason = 'SECTOR_SNAPSHOT_UNVERIFIED' AND revenue_projection IS NULL)
            ))
    );

ALTER TABLE public.sale_items
    DROP CONSTRAINT IF EXISTS sale_items_sector_snapshot_check,
    ADD CONSTRAINT sale_items_sector_snapshot_check CHECK (
        num_nonnulls(sector_code_snapshot, product_version_snapshot,
                     allocated_discount_vnd, net_revenue_vnd) = 0 OR (
            num_nonnulls(sector_code_snapshot, product_version_snapshot,
                         allocated_discount_vnd, net_revenue_vnd) = 4 AND
            sector_code_snapshot IN ('GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'OTHER') AND
            product_version_snapshot >= 1 AND
            allocated_discount_vnd BETWEEN 0 AND LEAST(line_total_vnd, 9007199254740991) AND
            net_revenue_vnd BETWEEN 0 AND 9007199254740991 AND
            net_revenue_vnd = line_total_vnd - allocated_discount_vnd
        )
    );

CREATE OR REPLACE FUNCTION public.guard_sale_item_snapshot()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.sector_code_snapshot IS NOT NULL THEN
            RAISE EXCEPTION 'Sale item snapshot is immutable' USING ERRCODE = '23514';
        END IF;
        RETURN OLD;
    END IF;

    IF TG_OP = 'UPDATE' AND (
        (OLD.sector_code_snapshot IS NOT NULL AND NEW IS DISTINCT FROM OLD) OR
        (OLD.sector_code_snapshot IS NULL AND NEW.sector_code_snapshot IS NOT NULL)
    ) THEN
        RAISE EXCEPTION 'Sale item snapshot is immutable' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END
$$;

CREATE OR REPLACE TRIGGER sale_items_snapshot_immutable
BEFORE UPDATE OR DELETE ON public.sale_items
FOR EACH ROW EXECUTE FUNCTION public.guard_sale_item_snapshot();

CREATE OR REPLACE FUNCTION public.guard_sale_posting_identity()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF (NEW.posting_version, NEW.request_fingerprint)
        IS DISTINCT FROM (OLD.posting_version, OLD.request_fingerprint) THEN
        RAISE EXCEPTION 'Sale posting identity is immutable' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END
$$;

CREATE OR REPLACE TRIGGER sales_posting_identity_immutable
BEFORE UPDATE OF posting_version, request_fingerprint ON public.sales
FOR EACH ROW EXECUTE FUNCTION public.guard_sale_posting_identity();

COMMIT;
