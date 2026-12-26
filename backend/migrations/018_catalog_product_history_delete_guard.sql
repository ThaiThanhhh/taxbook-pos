BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION 'Migration requires taxbook_sales_test';
    END IF;
END
$$;

CREATE INDEX IF NOT EXISTS idx_sale_items_product_sale
ON public.sale_items (product_id, sale_id);

-- Inventory already restricts deletion via its foreign keys. Sales also
-- accepts products without tracked stock, so protect those sales separately.
CREATE OR REPLACE FUNCTION public.protect_product_with_sales_history()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM public.sale_items AS item
        JOIN public.sales AS sale ON sale.id = item.sale_id
        WHERE sale.household_id = OLD.household_id AND item.product_id = OLD.id
    ) THEN
        RAISE EXCEPTION 'Product has sales history; mark it inactive instead'
            USING ERRCODE = '23503', CONSTRAINT = 'products_sales_history_restrict';
    END IF;
    RETURN OLD;
END
$$;

CREATE OR REPLACE TRIGGER products_protect_sales_history
BEFORE DELETE ON public.products
FOR EACH ROW EXECUTE FUNCTION public.protect_product_with_sales_history();

COMMIT;
