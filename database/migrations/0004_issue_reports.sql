-- 0004_issue_reports.sql - persistence for Farmer issue reports
--
-- Adds the single table needed by the Report an Issue feature. The API also
-- creates it on startup through database.init_db(), so this migration exists
-- for teams that apply schema changes explicitly.
--
-- Safety:
-- - CREATE TABLE IF NOT EXISTS, so replaying is safe.
-- - No existing table or row is modified or deleted.
-- - The partial unique index lets a client retry the same submission without
--   creating a second report, while allowing ordinary reports with no key.
--
-- Apply with:
--     psql "$DATABASE_URL" -f database/migrations/0004_issue_reports.sql

BEGIN;

CREATE TABLE IF NOT EXISTS issue_reports (
    id SERIAL PRIMARY KEY,
    farmer_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    category TEXT NOT NULL,
    location TEXT NOT NULL,
    description TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'Open',
    client_request_id TEXT,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT issue_reports_status_check
        CHECK (status IN ('Open', 'In Progress', 'Resolved'))
);

CREATE UNIQUE INDEX IF NOT EXISTS issue_reports_request_unique
    ON issue_reports (farmer_id, client_request_id)
    WHERE client_request_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS issue_reports_farmer_created
    ON issue_reports (farmer_id, created_at DESC);

CREATE INDEX IF NOT EXISTS issue_reports_status_created
    ON issue_reports (status, created_at DESC);

COMMIT;
