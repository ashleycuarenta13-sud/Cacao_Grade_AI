"""Focused CI-04 checks for the supported Farmer/Admin role boundary.

These tests are offline: the role registry, authorization helper, and database
update collaborator are mocked or inspected directly so no PostgreSQL
connection is required.
"""

import sys
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

from fastapi import HTTPException

sys.path.insert(0, str(Path(__file__).resolve().parent))

import database  # noqa: E402
import main  # noqa: E402


STALE_ROLE_ROWS = [
    {"name": "farmer", "description": "Uploads cut-test photos for grading."},
    {
        "name": "staff",
        "description": "Cooperative staff who reviews and standardises batches.",
    },
    {"name": "buyer", "description": "Checks quality history before purchasing."},
    {
        "name": "extension_worker",
        "description": "Agricultural extension worker.",
    },
    {"name": "admin", "description": "Administrator who manages users."},
]


class RoleConsistencyTests(unittest.TestCase):
    def test_seed_registry_contains_only_supported_roles(self):
        self.assertEqual(
            [row[0] for row in database.ROLES],
            ["farmer", "admin"],
        )

    def test_role_query_is_restricted_to_supported_names(self):
        cursor = MagicMock()
        cursor.fetchall.return_value = []
        connection = MagicMock()
        connection.cursor.return_value = cursor

        with patch.object(database, "get_connection", return_value=connection):
            self.assertEqual(database.get_roles(), [])

        sql, params = cursor.execute.call_args.args
        self.assertIn("WHERE name = ANY(%s)", sql)
        self.assertEqual(params, (list(database.SUPPORTED_ROLE_NAMES),))
        self.assertEqual(
            database.SUPPORTED_ROLE_NAMES,
            ("farmer", "admin"),
        )

    def test_roles_endpoint_hides_retired_rows_from_older_databases(self):
        actor = {"id": 3, "role": "admin"}
        with patch.object(main, "_require_user", return_value=actor), patch.object(
            main, "get_roles", return_value=STALE_ROLE_ROWS
        ):
            response = main.list_roles(authorization="Bearer admin-session")

        self.assertEqual(
            [row["name"] for row in response["data"]],
            ["farmer", "admin"],
        )
        self.assertEqual(response["count"], 2)

    def test_retired_roles_are_not_normalised(self):
        for role in ("staff", "buyer", "extension_worker", "Extension Worker"):
            self.assertIsNone(main._normalise_role(role), role)

    def test_retired_roles_cannot_be_assigned(self):
        actor = {"id": 3, "role": "admin"}
        with patch.object(main, "_require_admin", return_value=actor), patch.object(
            main, "update_user_role"
        ) as update:
            for role in ("staff", "buyer", "extension_worker", "Extension Worker"):
                with self.assertRaises(HTTPException) as caught:
                    main.admin_update_user_role(
                        12,
                        main.RoleRequest(role=role),
                        authorization="Bearer admin-session",
                    )
                self.assertEqual(caught.exception.status_code, 400, role)

        update.assert_not_called()

    def test_role_guards_reject_retired_roles(self):
        retired = {"id": 9, "role": "staff"}
        with patch.object(main, "get_user_by_token", return_value=retired):
            with self.assertRaises(HTTPException) as admin_caught:
                main._require_admin("Bearer retired-token")
            with self.assertRaises(HTTPException) as farmer_caught:
                main._require_farmer("Bearer retired-token")

        self.assertEqual(admin_caught.exception.status_code, 403)
        self.assertEqual(farmer_caught.exception.status_code, 403)


if __name__ == "__main__":
    unittest.main()
