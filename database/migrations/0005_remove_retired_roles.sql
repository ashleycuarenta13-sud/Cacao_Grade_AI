-- 0005_remove_retired_roles.sql - remove the retired staff/buyer/extension_worker roles
--
-- The application supports only `farmer` and `admin`. This migration removes
-- the retired role rows from existing databases when it is referentially safe
-- to do so.
--
-- Safety:
-- - It never deletes, reassigns, or cascades a user account.
-- - A retired role is checked against both `users.role_id` and `users.role`.
-- - If any account still references a retired role, that role row is retained
--   and a NOTICE is raised so the operator can handle the account manually.
--   The account keeps its existing role and remains unable to log in because
--   the API accepts only Farmer and Admin.
-- - Users, sessions, batches, classification_records, activity_logs,
--   issue_reports, and password_reset_tokens are never modified here.
-- - Retired rows that are already absent are skipped, so this migration is
--   idempotent and can be rerun safely.
--
-- Apply with:
--     psql "$DATABASE_URL" -f database/migrations/0005_remove_retired_roles.sql

BEGIN;

DO $$
DECLARE
    retired_name TEXT;
    retired_aliases TEXT[];
    retired_id INTEGER;
    reference_count INTEGER;
BEGIN
    FOREACH retired_name IN ARRAY ARRAY['staff', 'buyer', 'extension_worker'] LOOP
        SELECT id
        INTO retired_id
        FROM roles
        WHERE name = retired_name;

        IF retired_id IS NULL THEN
            RAISE NOTICE 'Retired role % is already absent; skipping.', retired_name;
            CONTINUE;
        END IF;

        -- Users may store a legacy label instead of the canonical slug. Check
        -- both so a referenced role is never removed from under an account.
        retired_aliases := CASE retired_name
            WHEN 'staff' THEN ARRAY[
                'staff', 'cooperative_staff', 'coop_staff', 'co_op_staff'
            ]
            WHEN 'buyer' THEN ARRAY['buyer']
            WHEN 'extension_worker' THEN ARRAY[
                'extension_worker', 'agricultural_extension_worker'
            ]
        END;

        SELECT COUNT(*)
        INTO reference_count
        FROM users
        WHERE role_id = retired_id
           OR regexp_replace(btrim(lower(role)), '[^a-z0-9]+', '_', 'g') = ANY(retired_aliases);

        IF reference_count > 0 THEN
            RAISE NOTICE
                'Retired role % retained: % user account(s) still reference it. No users were modified.',
                retired_name, reference_count;
        ELSE
            DELETE FROM roles WHERE id = retired_id;
            RAISE NOTICE 'Retired role % removed.', retired_name;
        END IF;
    END LOOP;
END $$;

COMMIT;
