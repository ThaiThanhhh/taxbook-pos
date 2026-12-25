-- Keep household onboarding aligned with the six BA tax groups and Mobile model.
-- This is a forward migration: migration 014 may already have run in a sandbox.
BEGIN;

ALTER TABLE public.households
    DROP CONSTRAINT IF EXISTS households_sector_code_check;

ALTER TABLE public.households
    ADD CONSTRAINT households_sector_code_check CHECK (
        sector_code IS NULL OR sector_code IN (
            'GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT',
            'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'
        )
    );

COMMIT;
