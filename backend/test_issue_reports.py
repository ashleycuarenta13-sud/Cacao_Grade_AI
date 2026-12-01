"""Focused tests for the Farmer issue-report feature (CI-02).

Endpoint tests are offline: authorization and persistence collaborators are
mocked. The database class uses the configured PostgreSQL database, creates
only uniquely named test rows, and deletes its temporary accounts afterwards
so unrelated data is never touched.
"""

import sys
import unittest
import uuid
from pathlib import Path
from unittest.mock import patch

from fastapi import HTTPException

sys.path.insert(0, str(Path(__file__).resolve().parent))

import auth  # noqa: E402
import database  # noqa: E402
import main  # noqa: E402


def _payload(**overrides):
    values = {
        "title": "Wrong grade for test batch",
        "category": "Wrong Grade Result",
        "location": "North Plot",
        "description": "The saved cut test does not match the returned grade.",
        "client_request_id": "offline-test-request",
    }
    values.update(overrides)
    return main.IssueReportRequest(**values)


def _report(report_id=11, farmer_id=7):
    return {
        "id": report_id,
        "farmer_id": farmer_id,
        "title": "Wrong grade for test batch",
        "category": "Wrong Grade Result",
        "location": "North Plot",
        "description": "The saved cut test does not match the returned grade.",
        "status": "Open",
        "created_at": "2026-12-01T00:00:00",
        "updated_at": "2026-12-01T00:00:00",
    }


class IssueReportEndpointTests(unittest.TestCase):
    def test_submit_uses_the_authenticated_farmer_id(self):
        farmer = {"id": 7, "role": "farmer"}
        with patch.object(
            main, "_require_farmer", return_value=farmer
        ) as require_farmer, patch.object(
            main, "create_issue_report", return_value=(_report(), False)
        ) as create:
            response = main.submit_issue_report(
                _payload(), authorization="Bearer farmer-session"
            )

        self.assertEqual(response["status"], "success")
        self.assertFalse(response["duplicate"])
        require_farmer.assert_called_once_with("Bearer farmer-session")
        self.assertEqual(create.call_args.kwargs["farmer_id"], 7)
        self.assertNotIn("user_id", create.call_args.kwargs)
        self.assertFalse(hasattr(_payload(), "farmer_id"))

    def test_whitespace_only_title_is_rejected_before_persistence(self):
        with patch.object(
            main, "_require_farmer", return_value={"id": 7, "role": "farmer"}
        ), patch.object(main, "create_issue_report") as create:
            with self.assertRaises(HTTPException) as caught:
                main.submit_issue_report(
                    _payload(title="     "), authorization="Bearer token"
                )

        self.assertEqual(caught.exception.status_code, 400)
        create.assert_not_called()

    def test_unknown_category_is_rejected_before_persistence(self):
        with patch.object(
            main, "_require_farmer", return_value={"id": 7, "role": "farmer"}
        ), patch.object(main, "create_issue_report") as create:
            with self.assertRaises(HTTPException) as caught:
                main.submit_issue_report(
                    _payload(category="Whatever"), authorization="Bearer token"
                )

        self.assertEqual(caught.exception.status_code, 400)
        create.assert_not_called()

    def test_non_farmer_cannot_submit_a_report(self):
        with patch.object(
            main, "get_user_by_token", return_value={"id": 9, "role": "admin"}
        ), patch.object(main, "create_issue_report") as create:
            with self.assertRaises(HTTPException) as caught:
                main.submit_issue_report(
                    _payload(), authorization="Bearer admin-token"
                )

        self.assertEqual(caught.exception.status_code, 403)
        create.assert_not_called()

    def test_farmer_list_uses_only_the_token_owner(self):
        with patch.object(
            main, "_require_farmer", return_value={"id": 7, "role": "farmer"}
        ), patch.object(
            main, "list_issue_reports_for_user", return_value=[_report()]
        ) as list_reports:
            response = main.list_my_issue_reports(authorization="Bearer token")

        self.assertEqual(response["count"], 1)
        list_reports.assert_called_once_with(7)

    def test_admin_list_requires_admin_role(self):
        with patch.object(
            main,
            "_require_admin",
            side_effect=HTTPException(status_code=403, detail="Admins only."),
        ), patch.object(main, "list_all_issue_reports") as list_reports:
            with self.assertRaises(HTTPException) as caught:
                main.admin_list_issue_reports(authorization="Bearer farmer-token")

        self.assertEqual(caught.exception.status_code, 403)
        list_reports.assert_not_called()

    def test_admin_status_change_validates_the_status(self):
        with patch.object(
            main, "_require_admin", return_value={"id": 3, "role": "admin"}
        ), patch.object(main, "update_issue_report_status") as update:
            with self.assertRaises(HTTPException) as caught:
                main.admin_update_issue_report_status(
                    11,
                    main.IssueReportStatusRequest(status="Bogus"),
                    authorization="Bearer admin-token",
                )

        self.assertEqual(caught.exception.status_code, 400)
        update.assert_not_called()

    def test_admin_status_change_persists_an_allowed_status(self):
        updated = _report()
        updated["status"] = "In Progress"
        with patch.object(
            main, "_require_admin", return_value={"id": 3, "role": "admin"}
        ), patch.object(
            main, "update_issue_report_status", return_value=updated
        ) as update:
            response = main.admin_update_issue_report_status(
                11,
                main.IssueReportStatusRequest(status="In Progress"),
                authorization="Bearer admin-token",
            )

        self.assertEqual(response["data"]["status"], "In Progress")
        update.assert_called_once_with(11, "In Progress")


class IssueReportDatabaseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        try:
            database.init_db()
            connection = database.get_connection()
            connection.close()
        except Exception as exc:
            raise unittest.SkipTest(
                f"PostgreSQL is unavailable for the report persistence test: "
                f"{type(exc).__name__}"
            )

        suffix = uuid.uuid4().hex[:10]
        cls.farmer = auth.create_user(
            full_name="Issue Report Test Farmer",
            email=f"issue-report-{suffix}@example.test",
            password="TestPass!123",
        )
        cls.other_farmer = auth.create_user(
            full_name="Issue Report Other Farmer",
            email=f"issue-report-other-{suffix}@example.test",
            password="TestPass!123",
        )

    @classmethod
    def tearDownClass(cls):
        for user in (cls.other_farmer, cls.farmer):
            try:
                auth.delete_user_account(user["id"])
            except Exception:
                pass

    def _request_id(self):
        return f"test-report-{uuid.uuid4().hex}"

    def test_report_is_persisted_and_retry_reuses_the_same_row(self):
        request_id = self._request_id()
        report, duplicate = database.create_issue_report(
            farmer_id=self.farmer["id"],
            title="Wrong grade for saved batch",
            category="Wrong Grade Result",
            location="Test Plot A",
            description="The returned grade does not match the stored cut test.",
            client_request_id=request_id,
        )

        self.assertFalse(duplicate)
        self.assertEqual(report["farmer_id"], self.farmer["id"])
        self.assertEqual(report["status"], "Open")

        # A brand-new connection sees the committed row (restart-safe storage).
        connection = database.get_connection()
        cursor = connection.cursor()
        cursor.execute(
            "SELECT title, description FROM issue_reports WHERE id = %s",
            (report["id"],),
        )
        stored = cursor.fetchone()
        cursor.close()
        connection.close()
        self.assertEqual(stored[0], "Wrong grade for saved batch")
        self.assertIn("stored cut test", stored[1])

        replay, duplicate = database.create_issue_report(
            farmer_id=self.farmer["id"],
            title="Wrong grade for saved batch",
            category="Wrong Grade Result",
            location="Test Plot A",
            description="The returned grade does not match the stored cut test.",
            client_request_id=request_id,
        )
        self.assertTrue(duplicate)
        self.assertEqual(replay["id"], report["id"])

        owned = database.list_issue_reports_for_user(self.farmer["id"])
        self.assertEqual(
            sum(1 for row in owned if row["id"] == report["id"]), 1
        )

    def test_reports_are_scoped_to_their_owner(self):
        request_id = self._request_id()
        report, _ = database.create_issue_report(
            farmer_id=self.farmer["id"],
            title="Batch image failed to upload",
            category="Image Upload Problem",
            location="Test Plot B",
            description="The batch photo upload failed twice this morning.",
            client_request_id=request_id,
        )

        own_ids = [
            row["id"]
            for row in database.list_issue_reports_for_user(self.farmer["id"])
        ]
        other_ids = [
            row["id"]
            for row in database.list_issue_reports_for_user(
                self.other_farmer["id"]
            )
        ]

        self.assertIn(report["id"], own_ids)
        self.assertNotIn(report["id"], other_ids)

    def test_admin_list_and_status_update(self):
        request_id = self._request_id()
        report, _ = database.create_issue_report(
            farmer_id=self.farmer["id"],
            title="Batch record is missing",
            category="Batch Record Issue",
            location="Test Plot C",
            description="The saved batch record is absent from the history list.",
            client_request_id=request_id,
        )

        admin_rows = database.list_all_issue_reports(limit=500)
        admin_row = next(row for row in admin_rows if row["id"] == report["id"])
        self.assertEqual(admin_row["farmer_name"], "Issue Report Test Farmer")
        self.assertIn("example.test", admin_row["farmer_email"])

        updated = database.update_issue_report_status(report["id"], "In Progress")
        self.assertEqual(updated["status"], "In Progress")

        reloaded = database.list_issue_reports_for_user(self.farmer["id"])
        self.assertEqual(
            next(row["status"] for row in reloaded if row["id"] == report["id"]),
            "In Progress",
        )

        with self.assertRaises(ValueError):
            database.update_issue_report_status(report["id"], "Bogus")


if __name__ == "__main__":
    unittest.main()
