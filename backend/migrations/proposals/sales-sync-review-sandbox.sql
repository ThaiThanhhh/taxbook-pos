
BEGIN;

-- Chi cho phep migration tren database thu nghiem.
DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION
            'Migration chi duoc chay tren taxbook_sales_test';
    END IF;

    IF to_regclass('public.sales') IS NULL THEN
        RAISE EXCEPTION 'Chua co bang Sales';
    END IF;
END
$$;

-- Luu don offline can doi soat, chua ghi Ledger.
CREATE TABLE IF NOT EXISTS public.sales_sync_review (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    household_id TEXT NOT NULL
        CHECK (length(btrim(household_id)) BETWEEN 1 AND 200),

    client_op_id UUID NOT NULL,

    device_id TEXT NOT NULL
        CHECK (length(btrim(device_id)) > 0),

    local_seq INTEGER NOT NULL
        CHECK (local_seq > 0),

    -- Du lieu don hang goc de xu ly lai sau khi doi soat.
    sale_payload JSONB NOT NULL
        CHECK (jsonb_typeof(sale_payload) = 'object'),

    reason TEXT NOT NULL
        CHECK (
            reason IN (
                'CROSS_DAY',
                'FUTURE_TIME',
                'INVALID_TIME',
                'CLOSED_PERIOD'
            )
        ),

    status TEXT NOT NULL DEFAULT 'PENDING_REVIEW'
        CHECK (
            status IN (
                'PENDING_REVIEW',
                'RESOLVED',
                'REJECTED'
            )
        ),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (household_id, client_op_id),
    UNIQUE (household_id, device_id, local_seq)
);

CREATE INDEX IF NOT EXISTS idx_sales_sync_review_pending
ON public.sales_sync_review(household_id, created_at DESC)
WHERE status = 'PENDING_REVIEW';

COMMIT;
