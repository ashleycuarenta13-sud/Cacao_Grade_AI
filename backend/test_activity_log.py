"""Focused tests for server-recorded activity audit events."""

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))

import database  # noqa: E402
import main  # noqa: E402


class ActivityLogTests(unittest.TestCase):
    def test_clients_cannot_create_arbitrary_activity_events(self):
        self.assertFalse(
            any(
                route.path == "/api/activity" and "POST" in route.methods
                for route in main.app.routes
            )
        )

    def test_login_records_the_authenticated_actor_not_credentials(self):
        user = {
            "id": 7,
            "full_name": "Test Farmer",
            "email": "farmer@example.test",
            "role": "farmer",
        }
        with patch.object(main, "authenticate", return_value=user), patch.object(
            main, "create_session", return_value="session-token"
        ), patch.object(main, "save_activity_log") as save:
            response = main.login(
                main.LoginRequest(email="farmer@example.test", password="secret")
            )

        self.assertEqual(response["status"], "success")
        save.assert_called_once_with(
            user_id=7,
            user_name="Test Farmer",
            user_role="farmer",
            action="User login",
            details="",
        )
        self.assertNotIn("secret", str(save.call_args))
        self.assertNotIn("session-token", str(save.call_args))

    def test_activity_write_failure_is_reported_without_reversing_the_action(self):
        user = {"id": 7, "full_name": "Test Farmer", "role": "farmer"}
        with patch.object(
            main, "save_activity_log", side_effect=RuntimeError("database unavailable")
        ), self.assertLogs(main.logger, level="ERROR"):
            main._record_activity(user, "Profile updated")

    def test_admin_status_change_records_actor_and_affected_account(self):
        actor = {"id": 3, "full_name": "Test Admin", "role": "admin"}
        updated = {"id": 12, "role": "farmer", "is_active": False}
        with patch.object(main, "_require_admin", return_value=actor), patch.object(
            main, "set_user_active", return_value=updated
        ), patch.object(main, "save_activity_log") as save:
            response = main.admin_set_farmer_status(
                12,
                {"is_active": False},
                authorization="Bearer admin-session",
            )

        self.assertEqual(response["user"], updated)
        save.assert_called_once_with(
            user_id=3,
            user_name="Test Admin",
            user_role="admin",
            action="Account status changed",
            details="Account ID: 12; status: inactive",
        )

    def test_admin_role_change_records_the_new_role(self):
        actor = {"id": 3, "full_name": "Test Admin", "role": "admin"}
        updated = {"id": 12, "role": "farmer"}
        with patch.object(main, "_require_admin", return_value=actor), patch.object(
            main, "update_user_role", return_value=updated
        ), patch.object(main, "save_activity_log") as save:
            response = main.admin_update_user_role(
                12,
                main.RoleRequest(role="farmer"),
                authorization="Bearer admin-session",
            )

        self.assertEqual(response["user"], updated)
        save.assert_called_once_with(
            user_id=3,
            user_name="Test Admin",
            user_role="admin",
            action="Account role changed",
            details="Account ID: 12; role: farmer",
        )

    def test_admin_account_deletion_is_audited_after_success(self):
        actor = {"id": 3, "full_name": "Test Admin", "role": "admin"}
        with patch.object(main, "_require_admin", return_value=actor), patch.object(
            main, "delete_user_account", return_value=True
        ), patch.object(main, "save_activity_log") as save:
            response = main.admin_delete_user(
                12,
                authorization="Bearer admin-session",
            )

        self.assertEqual(response["status"], "success")
        save.assert_called_once_with(
            user_id=3,
            user_name="Test Admin",
            user_role="admin",
            action="Account deleted",
            details="Account ID: 12",
        )

    def test_admin_activity_query_excludes_the_named_test_entry(self):
        class Cursor:
            query = None
            parameters = None

            def execute(self, query, parameters):
                self.query = query
                self.parameters = parameters

            def fetchall(self):
                return []

            def close(self):
                pass

        class Connection:
            def __init__(self):
                self.cursor_instance = Cursor()

            def cursor(self):
                return self.cursor_instance

            def close(self):
                pass

        connection = Connection()
        with patch.object(database, "get_connection", return_value=connection):
            self.assertEqual(database.get_all_activity_logs(limit=50), [])

        self.assertIn("WHERE action <> %s", connection.cursor_instance.query)
        self.assertEqual(
            connection.cursor_instance.parameters,
            ("Admin Activity Test", 50),
        )


if __name__ == "__main__":
    unittest.main()
