-- Firebase Authentication integration - DT13.
-- Sandbox only. Not approved for production.

BEGIN;

DO $$
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION
            'Firebase migration requires taxbook_sales_test';
    END IF;

    IF to_regclass('public.auth_accounts') IS NULL THEN
        RAISE EXCEPTION
            'Auth accounts table does not exist';
    END IF;
END
$$;

CREATE TABLE public.auth_otp_challenges (
    id UUID PRIMARY KEY
        DEFAULT gen_random_uuid(),

    account_id UUID NOT NULL
        REFERENCES public.auth_accounts(id)
        ON DELETE RESTRICT,

    device_id TEXT
        CHECK (
            device_id IS NULL
            OR length(btrim(device_id))
                BETWEEN 1 AND 200
        ),

    created_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    expires_at TIMESTAMPTZ NOT NULL,

    consumed_at TIMESTAMPTZ,

    revoked_at TIMESTAMPTZ,

    CHECK (
        expires_at > created_at
    ),

    CHECK (
        expires_at <= created_at
            + INTERVAL '5 minutes'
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

CREATE INDEX idx_auth_otp_account
ON public.auth_otp_challenges (
    account_id,
    created_at DESC
);

CREATE INDEX idx_auth_otp_expires
ON public.auth_otp_challenges (
    expires_at
);

CREATE UNIQUE INDEX uq_auth_otp_active_account
ON public.auth_otp_challenges (
    account_id
)
WHERE consumed_at IS NULL
  AND revoked_at IS NULL;

COMMIT;