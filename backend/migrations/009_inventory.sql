-- Migration de xuat cho Inventory.
-- Chi su dung tren database thu nghiem.

BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION
            'Migration chi duoc chay tren taxbook_sales_test';
    END IF;

    IF to_regclass('public.products') IS NULL THEN
        RAISE EXCEPTION
            'Chua co bang products';
    END IF;
END
$$;

-- =========================================
-- 1. SO LUONG TON KHO HIEN TAI
-- =========================================

CREATE TABLE public.inventory_balances (
    household_id TEXT NOT NULL,

    product_id TEXT NOT NULL,

    quantity BIGINT NOT NULL DEFAULT 0
        CHECK (
            quantity BETWEEN 0 AND 9007199254740991
        ),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (household_id, product_id),

    FOREIGN KEY (household_id, product_id)
        REFERENCES public.products (household_id, id)
        ON DELETE RESTRICT
);

-- =========================================
-- 2. LICH SU BIEN DONG TON KHO
-- =========================================

CREATE TABLE public.inventory_movements (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    household_id TEXT NOT NULL,

    product_id TEXT NOT NULL,

    movement_type TEXT NOT NULL
        CHECK (
            movement_type IN (
                'STOCK_IN',
                'SALE_OUT',
                'SALE_RETURN',
                'ADJUSTMENT'
            )
        ),

    quantity_delta BIGINT NOT NULL
        CHECK (
            quantity_delta BETWEEN
                -9007199254740991 AND 9007199254740991
            AND quantity_delta <> 0
        ),

    balance_after BIGINT NOT NULL
        CHECK (
            balance_after BETWEEN
                0 AND 9007199254740991
        ),

    reference_id TEXT NOT NULL
        CHECK (length(btrim(reference_id)) > 0),

    note TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    FOREIGN KEY (household_id, product_id)
        REFERENCES public.inventory_balances (
            household_id,
            product_id
        )
        ON DELETE RESTRICT,

    CHECK (
        (
            movement_type IN ('STOCK_IN', 'SALE_RETURN')
            AND quantity_delta > 0
        )
        OR (
            movement_type = 'SALE_OUT'
            AND quantity_delta < 0
        )
        OR movement_type = 'ADJUSTMENT'
    ),

    UNIQUE (
        household_id,
        product_id,
        movement_type,
        reference_id
    )
);

-- Ho tro truy van lich su ton kho.
CREATE INDEX idx_inventory_movements_history
ON public.inventory_movements (
    household_id,
    product_id,
    created_at DESC,
    id DESC
);

COMMIT;