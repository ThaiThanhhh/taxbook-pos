BEGIN;

DO $$
DECLARE
    passed INTEGER := 0;
    phones TEXT[];
    owner_id UUID;
    other_owner_id UUID;
    household_a TEXT := gen_random_uuid()::text;
    household_b TEXT := gen_random_uuid()::text;
    challenge_id UUID;
    consumed_id UUID;
    revoked_id UUID;
    challenge_time TIMESTAMPTZ;
    sector TEXT;
    test_case RECORD;
BEGIN
    IF current_database() <> 'taxbook_sales_test' THEN
        RAISE EXCEPTION 'WRONG DATABASE';
    END IF;

    SELECT array_agg(candidate)
    INTO phones
    FROM (
        SELECT '0000000' || lpad(n::text, 3, '0') AS candidate
        FROM generate_series(0, 999) AS n
        WHERE NOT EXISTS (
            SELECT 1
            FROM public.auth_accounts a
            WHERE a.phone =
                '0000000' || lpad(n::text, 3, '0')
        )
        ORDER BY n
        LIMIT 3
    ) AS available;

    IF COALESCE(cardinality(phones), 0) <> 3 THEN
        RAISE EXCEPTION 'Not enough test phones';
    END IF;

    -- PASS 01: Legacy account compatibility.

    INSERT INTO public.auth_accounts (
        phone, pin_hash, household_id, role
    )
    VALUES (
        phones[1], repeat('x', 80), household_a, 'STAFF'
    );

    passed := passed + 1;
    RAISE NOTICE 'PASS 01: Legacy account remains valid';

    -- PASS 02: Registered owner.

    INSERT INTO public.auth_accounts (
        phone, pin_hash, household_id, role,
        full_name, terms_accepted_at
    )
    VALUES (
        phones[2], repeat('x', 80), household_a,
        'OWNER', 'Demo Owner', NOW()
    )
    RETURNING id INTO owner_id;

    passed := passed + 1;
    RAISE NOTICE 'PASS 02: Registered owner with profile';

    -- PASS 03: Independent account.

    INSERT INTO public.auth_accounts (
        phone, pin_hash, household_id, role,
        full_name, terms_accepted_at
    )
    VALUES (
        phones[3], repeat('x', 80), household_b,
        'OWNER', 'Other Owner', NOW()
    )
    RETURNING id INTO other_owner_id;

    passed := passed + 1;
    RAISE NOTICE 'PASS 03: Independent household owner';

    -- PASS 04: Pending household.

    INSERT INTO public.households (
        household_id, owner_account_id, owner_name
    )
    VALUES (
        household_a, owner_id, 'Demo Owner'
    );

    passed := passed + 1;
    RAISE NOTICE 'PASS 04: Create pending household';

    -- PASS 05: Complete profile with all five sectors.

    FOREACH sector IN ARRAY ARRAY[
        'GOODS_DISTRIBUTION',
        'SERVICE',
        'PRODUCTION_TRANSPORT',
        'RENTAL_AGENT',
        'DIGITAL_CONTENT'
    ]
    LOOP
        UPDATE public.households
        SET shop_name = 'Demo Shop',
            address = 'Demo Address',
            business_phone = phones[2],
            tax_code = '0123456789',
            sector_code = sector,
            onboarding_completed_at = NOW()
        WHERE household_id = household_a;
    END LOOP;

    passed := passed + 1;
    RAISE NOTICE 'PASS 05: Complete profile with all five sectors';

    -- PASS 06: Valid registration challenge.

    challenge_time := clock_timestamp();

    INSERT INTO public.auth_registration_challenges (
        phone, created_at, expires_at
    )
    VALUES (
        phones[2],
        challenge_time,
        challenge_time + INTERVAL '5 minutes'
    )
    RETURNING id INTO challenge_id;

    passed := passed + 1;
    RAISE NOTICE 'PASS 06: Valid five-minute challenge';

    -- PASS 07: Valid consumed challenge.

    INSERT INTO public.auth_registration_challenges (
        phone, created_at, expires_at, consumed_at
    )
    VALUES (
        phones[2],
        challenge_time,
        challenge_time + INTERVAL '5 minutes',
        challenge_time + INTERVAL '1 second'
    )
    RETURNING id INTO consumed_id;

    passed := passed + 1;
    RAISE NOTICE 'PASS 07: Valid consumed challenge';

    -- PASS 08: Valid revoked challenge.

    INSERT INTO public.auth_registration_challenges (
        phone, created_at, expires_at, revoked_at
    )
    VALUES (
        phones[2],
        challenge_time,
        challenge_time + INTERVAL '5 minutes',
        challenge_time + INTERVAL '1 second'
    )
    RETURNING id INTO revoked_id;

    passed := passed + 1;
    RAISE NOTICE 'PASS 08: Valid revoked challenge';

    -- Negative tests.

    FOR test_case IN

        SELECT * FROM (
            VALUES
            (
                '09: Name without terms',
                format(
                    'UPDATE public.auth_accounts
                     SET terms_accepted_at = NULL WHERE id = %L',
                    owner_id
                ),
                '23514'
            ),
            (
                '10: Terms without name',
                format(
                    'UPDATE public.auth_accounts
                     SET full_name = NULL WHERE id = %L',
                    owner_id
                ),
                '23514'
            ),
            (
                '11: Name too short',
                format(
                    'UPDATE public.auth_accounts
                     SET full_name = ''A'' WHERE id = %L',
                    owner_id
                ),
                '23514'
            ),
            (
                '12: Untrimmed name',
                format(
                    'UPDATE public.auth_accounts
                     SET full_name = '' Demo Owner '' WHERE id = %L',
                    owner_id
                ),
                '23514'
            ),
            (
                '13: Wrong household owner',
                format(
                    'UPDATE public.households
                     SET owner_account_id = %L
                     WHERE household_id = %L',
                    other_owner_id, household_a
                ),
                '23503'
            ),
            (
                '14: Unknown owner',
                format(
                    'UPDATE public.households
                     SET owner_account_id = gen_random_uuid()
                     WHERE household_id = %L',
                    household_a
                ),
                '23503'
            ),
            (
                '15: Duplicate household',
                format(
                    'INSERT INTO public.households
                     (household_id, owner_account_id, owner_name)
                     VALUES (%L, %L, ''Demo Owner'')',
                    household_a, owner_id
                ),
                '23505'
            ),
            (
                '16: Empty shop name',
                format(
                    'UPDATE public.households
                     SET shop_name = ''''
                     WHERE household_id = %L',
                    household_a
                ),
                '23514'
            ),
            (
                '17: Address too long',
                format(
                    'UPDATE public.households
                     SET address = repeat(''x'', 501)
                     WHERE household_id = %L',
                    household_a
                ),
                '23514'
            ),
            (
                '18: Invalid business phone',
                format(
                    'UPDATE public.households
                     SET business_phone = ''123''
                     WHERE household_id = %L',
                    household_a
                ),
                '23514'
            ),
            (
                '19: Invalid tax code',
                format(
                    'UPDATE public.households
                     SET tax_code = ''12345''
                     WHERE household_id = %L',
                    household_a
                ),
                '23514'
            ),
            (
                '20: Legacy OTHER sector rejected',
                format(
                    'UPDATE public.households
                     SET sector_code = ''OTHER''
                     WHERE household_id = %L',
                    household_a
                ),
                '23514'
            ),
            (
                '21: Unknown sector rejected',
                format(
                    'UPDATE public.households
                     SET sector_code = ''UNKNOWN''
                     WHERE household_id = %L',
                    household_a
                ),
                '23514'
            ),
            (
                '22: Completed profile without shop name',
                format(
                    'UPDATE public.households
                     SET shop_name = NULL
                     WHERE household_id = %L',
                    household_a
                ),
                '23514'
            ),
            (
                '23: Completed profile without sector',
                format(
                    'UPDATE public.households
                     SET sector_code = NULL
                     WHERE household_id = %L',
                    household_a
                ),
                '23514'
            ),
            (
                '24: Invalid onboarding timestamp',
                format(
                    'UPDATE public.households
                     SET onboarding_completed_at =
                         created_at - INTERVAL ''1 second''
                     WHERE household_id = %L',
                    household_a
                ),
                '23514'
            ),
            (
                '25: Delete referenced owner',
                format(
                    'DELETE FROM public.auth_accounts
                     WHERE id = %L',
                    owner_id
                ),
                '23503'
            ),
            (
                '26: Invalid registration phone',
                format(
                    'UPDATE public.auth_registration_challenges
                     SET phone = ''123''
                     WHERE id = %L',
                    challenge_id
                ),
                '23514'
            ),
            (
                '27: Empty device ID',
                format(
                    'UPDATE public.auth_registration_challenges
                     SET device_id = ''''
                     WHERE id = %L',
                    challenge_id
                ),
                '23514'
            ),
            (
                '28: Invalid challenge expiration',
                format(
                    'UPDATE public.auth_registration_challenges
                     SET expires_at = created_at
                     WHERE id = %L',
                    challenge_id
                ),
                '23514'
            ),
            (
                '29: Challenge lifetime exceeds five minutes',
                format(
                    'UPDATE public.auth_registration_challenges
                     SET expires_at =
                         created_at + INTERVAL ''301 seconds''
                     WHERE id = %L',
                    challenge_id
                ),
                '23514'
            ),
            (
                '30: Consumed before creation',
                format(
                    'UPDATE public.auth_registration_challenges
                     SET consumed_at =
                         created_at - INTERVAL ''1 second''
                     WHERE id = %L',
                    challenge_id
                ),
                '23514'
            ),
            (
                '31: Consume expired challenge',
                format(
                    'UPDATE public.auth_registration_challenges
                     SET consumed_at = expires_at
                     WHERE id = %L',
                    challenge_id
                ),
                '23514'
            ),
            (
                '32: Revoked before creation',
                format(
                    'UPDATE public.auth_registration_challenges
                     SET revoked_at =
                         created_at - INTERVAL ''1 second''
                     WHERE id = %L',
                    challenge_id
                ),
                '23514'
            ),
            (
                '33: Consumed and revoked simultaneously',
                format(
                    'UPDATE public.auth_registration_challenges
                     SET revoked_at = created_at
                     WHERE id = %L',
                    consumed_id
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

    IF passed <> 33 THEN
        RAISE EXCEPTION 'Expected 33 tests, got %', passed;
    END IF;

    RAISE NOTICE
        'REGISTRATION AND HOUSEHOLD CONSTRAINTS: %/33 PASS',
        passed;
END
$$;

ROLLBACK;
