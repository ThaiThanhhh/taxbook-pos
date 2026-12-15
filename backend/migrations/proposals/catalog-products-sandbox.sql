-- Migration de xuat cho Catalog.
-- Chi su dung tren database thu nghiem.

BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION
            'Migration chi duoc chay tren taxbook_sales_test';
    END IF;
END
$$;

CREATE TABLE public.products (
    id TEXT PRIMARY KEY
        DEFAULT gen_random_uuid()::text,

    household_id TEXT NOT NULL
        CHECK (length(btrim(household_id)) BETWEEN 1 AND 200),

    sku TEXT,

    barcode TEXT,

    name TEXT NOT NULL
        CHECK (length(btrim(name)) BETWEEN 1 AND 200),

    unit TEXT NOT NULL
        CHECK (length(btrim(unit)) > 0),

    price_vnd BIGINT NOT NULL
        CHECK (price_vnd BETWEEN 0 AND 9007199254740991),

    sector_code TEXT NOT NULL
        CHECK (
            sector_code IN (
                'GOODS_DISTRIBUTION',
                'SERVICE',
                'PRODUCTION_TRANSPORT',
                'OTHER'
            )
        ),

    version INTEGER NOT NULL DEFAULT 1
        CHECK (version >= 1),

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (household_id, id)
);

-- Khong trung ma vach trong cung ho kinh doanh.
CREATE UNIQUE INDEX uq_products_household_barcode
ON public.products (household_id, barcode)
WHERE barcode IS NOT NULL;

-- Ho tro dong bo va phan trang.
CREATE INDEX idx_products_household_updated
ON public.products (household_id, updated_at, id);

-- Chong tao trung san pham khi client gui lai request.
CREATE TABLE public.product_idempotency (
    household_id TEXT NOT NULL,

    idempotency_key UUID NOT NULL,

    fingerprint TEXT NOT NULL,

    response JSONB NOT NULL
        CHECK (jsonb_typeof(response) = 'object'),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (household_id, idempotency_key)
);

COMMIT;