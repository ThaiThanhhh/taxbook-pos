-- Authentication migration - DT13.
-- Sandbox only. Not approved for production.

BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION
            'Authentication migration requires taxbook_sales_test';
    END IF;
END
$$;

-- ==================================================
-- 1. AUTH ACCOUNTS
-- ==================================================

CREATE TABLE public.auth_accounts (
    id UUID PRIMARY KEY
        DEFAULT gen_random_uuid(),

    phone TEXT NOT NULL UNIQUE
        CHECK (phone ~ '^0[0-9]{9}$'),

    pin_hash TEXT NOT NULL
        CHECK (length(pin_hash) BETWEEN 60 AND 512),

    household_id TEXT NOT NULL
        CHECK (
            length(btrim(household_id)) BETWEEN 1 AND 200
        ),

    role TEXT NOT NULL
        CHECK (
            role IN (
                'OWNER',
                'STAFF',
                'ACCOUNTANT',
                'ADMIN'
            )
        ),

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    failed_login_count INTEGER NOT NULL DEFAULT 0
        CHECK (failed_login_count >= 0),

    locked_until TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_auth_accounts_household
ON public.auth_accounts (household_id);

-- ==================================================
-- 2. AUTH SESSIONS
-- ==================================================

CREATE TABLE public.auth_sessions (
    id UUID PRIMARY KEY
        DEFAULT gen_random_uuid(),

    account_id UUID NOT NULL
        REFERENCES public.auth_accounts(id)
        ON DELETE RESTRICT,

    family_id UUID NOT NULL
        DEFAULT gen_random_uuid(),

    refresh_token_hash TEXT NOT NULL UNIQUE
        CHECK (
            refresh_token_hash ~ '^[0-9a-f]{64}$'
        ),

    device_id TEXT
        CHECK (
            device_id IS NULL
            OR length(btrim(device_id)) BETWEEN 1 AND 200
        ),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    expires_at TIMESTAMPTZ NOT NULL,

    consumed_at TIMESTAMPTZ,

    revoked_at TIMESTAMPTZ,

    CHECK (expires_at > created_at),

    CHECK (
        consumed_at IS NULL
        OR consumed_at >= created_at
    ),

    CHECK (
        revoked_at IS NULL
        OR revoked_at >= created_at
    )
);

CREATE INDEX idx_auth_sessions_account
ON public.auth_sessions (account_id);

CREATE INDEX idx_auth_sessions_family
ON public.auth_sessions (account_id, family_id);

CREATE INDEX idx_auth_sessions_expires
ON public.auth_sessions (expires_at);

COMMIT;