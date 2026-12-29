BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION 'Migration requires taxbook_sales_test';
    END IF;
END
$$;

-- Keep the seed and trigger installation atomic with respect to product writes.
LOCK TABLE public.products IN SHARE ROW EXCLUSIVE MODE;

-- History survives removal of a live product. There is no cascading FK.
CREATE TABLE IF NOT EXISTS public.product_revisions (
    household_id TEXT NOT NULL CHECK (length(btrim(household_id)) BETWEEN 1 AND 200),
    product_id TEXT NOT NULL CHECK (length(btrim(product_id)) > 0),
    version INTEGER NOT NULL CHECK (version >= 1),
    sector_code TEXT NOT NULL CHECK (sector_code IN (
        'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'OTHER'
    )),
    PRIMARY KEY (household_id, product_id, version)
);

CREATE OR REPLACE FUNCTION public.reject_product_revision_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Product revisions are immutable' USING ERRCODE = '23514';
END
$$;

CREATE OR REPLACE TRIGGER product_revisions_immutable
BEFORE UPDATE OR DELETE OR TRUNCATE ON public.product_revisions
FOR EACH STATEMENT EXECUTE FUNCTION public.reject_product_revision_mutation();

INSERT INTO public.product_revisions (household_id, product_id, version, sector_code)
SELECT household_id, id, version, sector_code FROM public.products
ON CONFLICT (household_id, product_id, version) DO NOTHING;

CREATE OR REPLACE FUNCTION public.capture_product_revision()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.household_id IS DISTINCT FROM OLD.household_id
           OR NEW.id IS DISTINCT FROM OLD.id THEN
            RAISE EXCEPTION 'Product identity is immutable' USING ERRCODE = '23514';
        END IF;
        IF NEW.version = OLD.version AND NEW.sector_code = OLD.sector_code THEN
            RETURN NEW;
        END IF;
        IF NEW.version::bigint <> OLD.version::bigint + 1 THEN
            RAISE EXCEPTION 'Sector changes and revisions require the next product version'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    INSERT INTO public.product_revisions (household_id, product_id, version, sector_code)
    VALUES (NEW.household_id, NEW.id, NEW.version, NEW.sector_code);
    RETURN NEW;
END
$$;

CREATE OR REPLACE TRIGGER products_capture_revision
AFTER INSERT OR UPDATE ON public.products
FOR EACH ROW EXECUTE FUNCTION public.capture_product_revision();

COMMIT;
