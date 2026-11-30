-- 0003_schema_consistency.sql - verified audit remediation schema fixes
--
-- Addresses verified findings:
-- 1. classification_records.user_id missing intended foreign key in live DB
-- 2. users.role_id missing index
-- 3. users_google_sub_unique exists in live DB but not in baseline migration
--
-- Safety:
-- - Inspect existing data before applying. This migration checks for orphaned
--   classification_records.user_id values and raises an exception if any exist.
-- - No rows are deleted or modified.
-- - Statements are idempotent where possible.
-- - Back up the database before applying.
--
-- Apply with:
--     psql "$DATABASE_URL" -f database/migrations/0003_schema_consistency.sql

BEGIN;

-- 1) classification_records.user_id FK
DO $$
DECLARE
    orphan_count INTEGER;
    fk_exists BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'classification_records_user_id_fkey'
    ) INTO fk_exists;

    IF fk_exists THEN
        RAISE NOTICE 'classification_records_user_id_fkey already exists; skipping.';
        RETURN;
    END IF;

    SELECT COUNT(*)
    INTO orphan_count
    FROM classification_records c
    WHERE c.user_id IS NOT NULL
      AND NOT EXISTS (
          SELECT 1 FROM users u WHERE u.id = c.user_id
      );

    IF orphan_count > 0 THEN
        RAISE EXCEPTION
            'Cannot add classification_records_user_id_fkey: % orphaned user_id row(s) found. Resolve manually; do not auto-delete.',
            orphan_count;
    END IF;

    ALTER TABLE classification_records
        ADD CONSTRAINT classification_records_user_id_fkey
        FOREIGN KEY (user_id)
        REFERENCES users(id)
        ON DELETE SET NULL;
END $$;

-- 2) users.role_id index (supports FK lookups / admin queries)
CREATE INDEX IF NOT EXISTS idx_users_role_id ON users (role_id);

-- 3) users_google_sub_unique - present in runtime, ensure baseline consistency
CREATE UNIQUE INDEX IF NOT EXISTS users_google_sub_unique
    ON users (google_sub)
    WHERE google_sub IS NOT NULL;

COMMIT;
