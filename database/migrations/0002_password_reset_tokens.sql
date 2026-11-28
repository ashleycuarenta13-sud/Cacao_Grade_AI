-- 0002_password_reset_tokens.sql - single-use password-reset links
--
-- Companion to the table created by backend/auth.py:init_auth_db(). Every
-- statement is guarded with IF NOT EXISTS, so this migration is independently
-- replayable against an existing database:
--
--     psql "$DATABASE_URL" -f database/migrations/0002_password_reset_tokens.sql
--
-- Only the SHA-256 hex digest of a raw reset token is stored. used_at makes a
-- link single-use, and the foreign key removes tokens when a user is deleted.

BEGIN;

CREATE TABLE IF NOT EXISTS password_reset_tokens (
    id         SERIAL PRIMARY KEY,
    user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    token_hash TEXT    NOT NULL UNIQUE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    expires_at TIMESTAMP NOT NULL,
    used_at    TIMESTAMP
);

-- token_hash is already indexed by its UNIQUE constraint. These two cover the
-- per-user invalidation cleanup and the startup expiry purge.
CREATE INDEX IF NOT EXISTS idx_password_reset_tokens_user_created
    ON password_reset_tokens (user_id, created_at);

CREATE INDEX IF NOT EXISTS idx_password_reset_tokens_expires
    ON password_reset_tokens (expires_at);

COMMIT;
