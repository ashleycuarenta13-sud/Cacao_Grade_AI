"""Database-level checks for migration 0005_remove_retired_roles.sql.

Each test builds a throwaway PostgreSQL schema with only the tables the
migration touches, runs the real migration file against it, and drops the
schema afterwards. The application database is never modified by these tests.
"""

import sys
import unittest
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import database  # noqa: E402


MIGRATION = (
    Path(__file__).resolve().parents[1]
    / "database"
    / "migrations"
    / "0005_remove_retired_roles.sql"
)


class RetiredRoleMigrationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        try:
            cls.conn = database.get_connection()
        except Exception as exc:  # pragma: no cover - depends on the environment
            raise unittest.SkipTest(f"PostgreSQL is not available: {exc}")
        cls.conn.autocommit = True
        cls.schemas = []

    @classmethod
    def tearDownClass(cls):
        cursor = cls.conn.cursor()
        try:
            for schema in cls.schemas:
                cursor.execute(f'DROP SCHEMA IF EXISTS "{schema}" CASCADE')
        finally:
            cursor.close()
            cls.conn.close()

    def setUp(self):
        self.schema = f"ci04_roles_{uuid.uuid4().hex[:12]}"
        self.schemas.append(self.schema)
        self.cursor = self.conn.cursor()
        self.cursor.execute(f'CREATE SCHEMA "{self.schema}"')
        self.cursor.execute(f'SET search_path TO "{self.schema}"')
        self.cursor.execute(
            """
            CREATE TABLE roles (
                id                  INTEGER PRIMARY KEY,
                name                TEXT NOT NULL UNIQUE,
                description         TEXT NOT NULL,
                can_submit_photos   BOOLEAN NOT NULL DEFAULT FALSE,
                can_review_batches  BOOLEAN NOT NULL DEFAULT FALSE
            );
            CREATE TABLE users (
                id      INTEGER PRIMARY KEY,
                role    TEXT NOT NULL DEFAULT 'farmer',
                role_id INTEGER REFERENCES roles(id)
            );
            CREATE TABLE batches (
                id   INTEGER PRIMARY KEY,
                name TEXT NOT NULL
            );
            CREATE TABLE activity_logs (
                id         INTEGER PRIMARY KEY,
                user_role  TEXT NOT NULL,
                detail     TEXT NOT NULL
            );
            """
        )
        self.cursor.execute(
            """
            INSERT INTO roles
                (id, name, description, can_submit_photos, can_review_batches)
            VALUES
                (1, 'farmer', 'Farmer role.', TRUE, FALSE),
                (2, 'staff', 'Retired staff role.', TRUE, TRUE),
                (3, 'buyer', 'Retired buyer role.', FALSE, FALSE),
                (4, 'extension_worker', 'Retired extension role.', FALSE, TRUE),
                (5, 'admin', 'Admin role.', TRUE, TRUE);
            """
        )

    def tearDown(self):
        self.cursor.close()

    def _seed_standard_accounts(self):
        self.cursor.execute(
            """
            INSERT INTO users (id, role, role_id) VALUES
                (101, 'farmer', 1),
                (102, 'admin', 5);
            INSERT INTO batches (id, name) VALUES
                (201, 'Keep batch one'),
                (202, 'Keep batch two');
            INSERT INTO activity_logs (id, user_role, detail) VALUES
                (301, 'staff', 'Historical staff action'),
                (302, 'buyer', 'Historical buyer action'),
                (303, 'extension_worker', 'Historical extension action');
            """
        )

    def _run_migration(self):
        self.cursor.execute(MIGRATION.read_text(encoding="utf-8"))

    def _rows(self, sql):
        self.cursor.execute(sql)
        return self.cursor.fetchall()

    def _count(self, table):
        return self._rows(f"SELECT COUNT(*) FROM {table}")[0][0]

    def test_unreferenced_retired_roles_are_removed_without_touching_data(self):
        self._seed_standard_accounts()

        self._run_migration()

        self.assertEqual(
            self._rows("SELECT id, name FROM roles ORDER BY id"),
            [(1, "farmer"), (5, "admin")],
        )
        self.assertEqual(
            self._rows("SELECT id, role, role_id FROM users ORDER BY id"),
            [(101, "farmer", 1), (102, "admin", 5)],
        )
        self.assertEqual(self._count("batches"), 2)
        self.assertEqual(
            self._rows("SELECT id, user_role, detail FROM activity_logs ORDER BY id"),
            [
                (301, "staff", "Historical staff action"),
                (302, "buyer", "Historical buyer action"),
                (303, "extension_worker", "Historical extension action"),
            ],
        )

    def test_migration_is_safe_to_rerun(self):
        self._seed_standard_accounts()

        self._run_migration()
        self._run_migration()

        self.assertEqual(
            self._rows("SELECT id, name FROM roles ORDER BY id"),
            [(1, "farmer"), (5, "admin")],
        )
        self.assertEqual(self._count("users"), 2)
        self.assertEqual(self._count("batches"), 2)
        self.assertEqual(self._count("activity_logs"), 3)

    def test_referenced_retired_rows_are_retained_and_accounts_are_unchanged(self):
        self.cursor.execute(
            """
            INSERT INTO users (id, role, role_id) VALUES
                (101, 'farmer', 1),
                (102, 'staff', 2),
                (103, 'Agricultural Extension Worker', NULL),
                (104, 'Cooperative Staff', NULL),
                (105, 'admin', 5);
            INSERT INTO batches (id, name) VALUES
                (201, 'Keep batch one'),
                (202, 'Keep batch two');
            INSERT INTO activity_logs (id, user_role, detail) VALUES
                (301, 'staff', 'Historical staff action'),
                (302, 'buyer', 'Historical buyer action'),
                (303, 'extension_worker', 'Historical extension action');
            """
        )
        before = self._rows("SELECT id, role, role_id FROM users ORDER BY id")
        before_logs = self._rows(
            "SELECT id, user_role, detail FROM activity_logs ORDER BY id"
        )

        self._run_migration()

        self.assertEqual(
            self._rows("SELECT id, name FROM roles ORDER BY id"),
            [
                (1, "farmer"),
                (2, "staff"),
                (4, "extension_worker"),
                (5, "admin"),
            ],
        )
        self.assertEqual(
            self._rows("SELECT id, role, role_id FROM users ORDER BY id"),
            before,
        )
        self.assertEqual(self._count("batches"), 2)
        self.assertEqual(
            self._rows("SELECT id, user_role, detail FROM activity_logs ORDER BY id"),
            before_logs,
        )

        self._run_migration()

        self.assertEqual(
            self._rows("SELECT id, name FROM roles ORDER BY id"),
            [
                (1, "farmer"),
                (2, "staff"),
                (4, "extension_worker"),
                (5, "admin"),
            ],
        )
        self.assertEqual(
            self._rows("SELECT id, role, role_id FROM users ORDER BY id"),
            before,
        )


if __name__ == "__main__":
    unittest.main()
