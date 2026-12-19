-- Registration and household profiles.
-- Sandbox only. Not approved for production.

BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION
            'Registration migration requires taxbook_sales_test';
    END IF;
END
$$;

-- 1. Account registration profile.

ALTER TABLE public.auth_accounts
    ADD COLUMN full_name TEXT,

    ADD COLUMN terms_accepted_at TIMESTAMPTZ,

    ADD CONSTRAINT auth_accounts_registration_profile_check
        CHECK (
            (
                full_name IS NULL
                AND terms_accepted_at IS NULL
            )
            OR (
                full_name IS NOT NULL
                AND full_name = btrim(full_name)
                AND length(full_name) BETWEEN 2 AND 60
                AND terms_accepted_at IS NOT NULL
            )
        ),

    ADD CONSTRAINT auth_accounts_id_household_key
        UNIQUE (id, household_id);

-- 2. Household profile.

CREATE TABLE public.households (
    household_id TEXT PRIMARY KEY
        CHECK (
            household_id = btrim(household_id)
            AND length(household_id) BETWEEN 1 AND 200
        ),

    owner_account_id UUID NOT NULL UNIQUE,

    owner_name TEXT NOT NULL
        CHECK (
            owner_name = btrim(owner_name)
            AND length(owner_name) BETWEEN 2 AND 60
        ),

    shop_name TEXT
        CHECK (
            shop_name IS NULL
            OR length(btrim(shop_name)) BETWEEN 1 AND 200
        ),

    address TEXT
        CHECK (
            address IS NULL
            OR length(btrim(address)) BETWEEN 1 AND 500
        ),

    business_phone TEXT
        CHECK (
            business_phone IS NULL
            OR business_phone ~ '^0[0-9]{9}$'
        ),

    tax_code TEXT
        CHECK (
            tax_code IS NULL
            OR tax_code ~ '^([0-9]{10}|[0-9]{13})$'
        ),

    sector_code TEXT
        CHECK (
            sector_code IS NULL
            OR sector_code IN (
                'GOODS_DISTRIBUTION',
                'SERVICE',
                'PRODUCTION_TRANSPORT',
                'RENTAL_AGENT',
                'DIGITAL_CONTENT'
            )
        ),

    onboarding_completed_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT households_owner_fkey
        FOREIGN KEY (owner_account_id, household_id)
        REFERENCES public.auth_accounts (id, household_id)
        ON DELETE RESTRICT,

    CHECK (
        onboarding_completed_at IS NULL
        OR (
            shop_name IS NOT NULL
            AND sector_code IS NOT NULL
            AND onboarding_completed_at >= created_at
        )
    ),

    CHECK (updated_at >= created_at)
);

-- 3. Registration OTP challenge.
-- No plaintext PIN, SMS OTP or Firebase ID token stored.

CREATE TABLE public.auth_registration_challenges (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    phone TEXT NOT NULL
        CHECK (phone ~ '^0[0-9]{9}$'),

    device_id TEXT
        CHECK (
            device_id IS NULL
            OR length(btrim(device_id)) BETWEEN 1 AND 200
        ),

    created_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    expires_at TIMESTAMPTZ NOT NULL,

    consumed_at TIMESTAMPTZ,

    revoked_at TIMESTAMPTZ,

    CHECK (
        expires_at > created_at
        AND expires_at <= created_at + INTERVAL '5 minutes'
    ),

    CHECK (
        consumed_at IS NULL
        OR (
            consumed_at >= created_at
            AND consumed_at < expires_at
        )
    ),

    CHECK (
        revoked_at IS NULL
        OR revoked_at >= created_at
    ),

    CHECK (
        consumed_at IS NULL
        OR revoked_at IS NULL
    )
);

CREATE INDEX idx_auth_registration_phone_created
ON public.auth_registration_challenges (
    phone,
    created_at DESC
);

CREATE INDEX idx_auth_registration_expires
ON public.auth_registration_challenges (
    expires_at
);

COMMIT;
