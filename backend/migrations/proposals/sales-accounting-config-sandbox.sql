BEGIN;

-- Chi cho phep thay doi database thu nghiem
DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION
            'Migration chi duoc chay tren taxbook_sales_test';
    END IF;
END
$$;

-- Cau hinh ke toan rieng cho tung ho kinh doanh
CREATE TABLE IF NOT EXISTS public.sales_accounting_config (
    household_id TEXT PRIMARY KEY
        CHECK (length(trim(household_id)) BETWEEN 1 AND 200),

    sector_code TEXT NOT NULL
        CHECK (
            sector_code IN (
                'GOODS_DISTRIBUTION',
                'SERVICE',
                'PRODUCTION_TRANSPORT',
                'RENTAL_AGENT',
                'DIGITAL_CONTENT',
                'OTHER'
            )
        ),

    time_zone TEXT NOT NULL DEFAULT 'Asia/Ho_Chi_Minh'
        CHECK (time_zone IN ('Asia/Ho_Chi_Minh', 'UTC')),

    configured_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMIT;
