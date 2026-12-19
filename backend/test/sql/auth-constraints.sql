BEGIN;

DO $$
DECLARE
    account_uuid UUID;
    session_uuid UUID;
    test_phone TEXT;
    token_hash TEXT;
    test_case RECORD;
    passed INTEGER := 0;
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION 'WRONG DATABASE';
    END IF;

    SELECT '0000000' || lpad(n::text, 3, '0')
    INTO test_phone
    FROM generate_series(0, 999) AS n
    WHERE NOT EXISTS (
        SELECT 1
        FROM public.auth_accounts a
        WHERE a.phone = '0000000' || lpad(n::text, 3, '0')
    )
    LIMIT 1;

    IF test_phone IS NULL THEN
        RAISE EXCEPTION 'No test phone available';
    END IF;

    token_hash :=
        replace(gen_random_uuid()::text, '-', '') ||
        replace(gen_random_uuid()::text, '-', '');

    -- TEST 01: Valid account

    INSERT INTO public.auth_accounts (
        phone,
        pin_hash,
        household_id,
        role
    )
    VALUES (
        test_phone,
        repeat('x', 80),
        'auth-constraint-test',
        'OWNER'
    )
    RETURNING id INTO account_uuid;

    passed := passed + 1;
    RAISE NOTICE 'PASS 01: Valid account';

    -- TEST 02: Valid session

    INSERT INTO public.auth_sessions (
        account_id,
        refresh_token_hash,
        device_id,
        expires_at
    )
    VALUES (
        account_uuid,
        token_hash,
        'test-device',
        NOW() + INTERVAL '7 days'
    )
    RETURNING id INTO session_uuid;

    passed := passed + 1;
    RAISE NOTICE 'PASS 02: Valid session';

    -- Invalid data tests

    FOR test_case IN
        SELECT *
        FROM (
            VALUES
            (
                '03: Invalid phone',
                format(
                    'UPDATE public.auth_accounts
                     SET phone = %L WHERE id = %L',
                    '123456', account_uuid
                ),
                '23514'
            ),
            (
                '04: Invalid role',
                format(
                    'UPDATE public.auth_accounts
                     SET role = %L WHERE id = %L',
                    'SUPER_ADMIN', account_uuid
                ),
                '23514'
            ),
            (
                '05: Plain PIN rejected',
                format(
                    'UPDATE public.auth_accounts
                     SET pin_hash = %L WHERE id = %L',
                    '123456', account_uuid
                ),
                '23514'
            ),
            (
                '06: Empty household',
                format(
                    'UPDATE public.auth_accounts
                     SET household_id = %L WHERE id = %L',
                    '', account_uuid
                ),
                '23514'
            ),
            (
                '07: Negative failed login count',
                format(
                    'UPDATE public.auth_accounts
                     SET failed_login_count = -1
                     WHERE id = %L',
                    account_uuid
                ),
                '23514'
            ),
            (
                '08: Duplicate phone',
                format(
                    'INSERT INTO public.auth_accounts
                     (phone, pin_hash, household_id, role)
                     VALUES (%L, repeat(''x'', 80),
                     ''test-household'', ''OWNER'')',
                    test_phone
                ),
                '23505'
            ),
            (
                '09: Invalid refresh token hash',
                format(
                    'UPDATE public.auth_sessions
                     SET refresh_token_hash = %L
                     WHERE id = %L',
                    'invalid-token', session_uuid
                ),
                '23514'
            ),
            (
                '10: Invalid expiration time',
                format(
                    'UPDATE public.auth_sessions
                     SET expires_at = created_at
                     WHERE id = %L',
                    session_uuid
                ),
                '23514'
            ),
            (
                '11: Empty device ID',
                format(
                    'UPDATE public.auth_sessions
                     SET device_id = %L
                     WHERE id = %L',
                    '', session_uuid
                ),
                '23514'
            ),
            (
                '12: Duplicate refresh token hash',
                format(
                    'INSERT INTO public.auth_sessions
                     (account_id, refresh_token_hash, expires_at)
                     VALUES (%L, %L, NOW() + INTERVAL ''7 days'')',
                    account_uuid, token_hash
                ),
                '23505'
            ),
            (
                '13: Invalid account foreign key',
                format(
                    'UPDATE public.auth_sessions
                     SET account_id = gen_random_uuid()
                     WHERE id = %L',
                    session_uuid
                ),
                '23503'
            ),
            (
                '14: Delete referenced account',
                format(
                    'DELETE FROM public.auth_accounts
                     WHERE id = %L',
                    account_uuid
                ),
                '23503'
            ),
            (
                '15: Invalid consumed timestamp',
                format(
                    'UPDATE public.auth_sessions
                     SET consumed_at =
                         created_at - INTERVAL ''1 second''
                     WHERE id = %L',
                    session_uuid
                ),
                '23514'
            ),
            (
                '16: Invalid revoked timestamp',
                format(
                    'UPDATE public.auth_sessions
                     SET revoked_at =
                         created_at - INTERVAL ''1 second''
                     WHERE id = %L',
                    session_uuid
                ),
                '23514'
            )
        ) AS cases(label, statement, expected_state)
    LOOP
        BEGIN
            EXECUTE test_case.statement;

            RAISE EXCEPTION
                'FAIL: % - invalid data accepted',
                test_case.label;

        EXCEPTION
            WHEN OTHERS THEN
                IF SQLSTATE <> test_case.expected_state THEN
                    RAISE;
                END IF;

                passed := passed + 1;
                RAISE NOTICE 'PASS %', test_case.label;
        END;
    END LOOP;

    IF passed <> 16 THEN
        RAISE EXCEPTION 'Expected 16 tests, got %', passed;
    END IF;

    RAISE NOTICE 'AUTH SQL CONSTRAINTS: %/16 PASS', passed;
END
$$;

ROLLBACK;