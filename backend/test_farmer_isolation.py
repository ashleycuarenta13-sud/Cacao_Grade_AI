"""Regression tests for per-Farmer data isolation on the API surface.

These are offline endpoint tests. Authentication and persistence collaborators
are mocked, so the assertions are about a single rule: every Farmer request is
scoped with the id from the verified bearer token, never from client input.
Admin-wide access is asserted separately so the fix does not narrow it.
"""

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi import HTTPException

sys.path.insert(0, str(Path(__file__).resolve().parent))

import main  # noqa: E402


FARMER = {"id": 7, "full_name": "Isolation Farmer", "role": "farmer"}
OTHER_FARMER_ID = 8
ADMIN = {"id": 3, "full_name": "Isolation Admin", "role": "admin"}


class FarmerIsolationEndpointTests(unittest.TestCase):
    def test_history_uses_the_authenticated_farmer_id(self):
        with patch.object(
            main, "_require_user", return_value=FARMER
        ), patch.object(
            main, "get_all_classifications", return_value=[]
        ) as query:
            response = main.classification_history("Bearer farmer-token")

        query.assert_called_once_with(FARMER["id"])
        self.assertEqual(response["scope"], "own")

    def test_history_keeps_the_admin_wide_scope(self):
        with patch.object(
            main, "_require_user", return_value=ADMIN
        ), patch.object(
            main, "get_all_classifications", return_value=[]
        ) as query:
            response = main.classification_history("Bearer admin-token")

        query.assert_called_once_with(None)
        self.assertEqual(response["scope"], "all")

    def test_batch_listing_pins_a_farmer_to_their_own_id(self):
        with patch.object(
            main, "_require_user", return_value=FARMER
        ), patch.object(main, "list_batches", return_value=[]) as query:
            main.batches(
                authorization="Bearer farmer-token",
                farmer_id=None,
                start_date=None,
                end_date=None,
            )

        self.assertEqual(query.call_args.kwargs["farmer_id"], FARMER["id"])

    def test_batch_listing_rejects_another_farmers_filter(self):
        with patch.object(
            main, "_require_user", return_value=FARMER
        ), patch.object(main, "list_batches", return_value=[]) as query:
            with self.assertRaises(HTTPException) as caught:
                main.batches(
                    authorization="Bearer farmer-token",
                    farmer_id=OTHER_FARMER_ID,
                )

        self.assertEqual(caught.exception.status_code, 403)
        query.assert_not_called()

    def test_batch_listing_keeps_admin_filters(self):
        with patch.object(
            main, "_require_user", return_value=ADMIN
        ), patch.object(main, "list_batches", return_value=[]) as query:
            main.batches(
                authorization="Bearer admin-token",
                farmer_id=OTHER_FARMER_ID,
                start_date=None,
                end_date=None,
            )

        self.assertEqual(
            query.call_args.kwargs["farmer_id"], OTHER_FARMER_ID
        )

    def test_batch_detail_rejects_another_farmers_batch(self):
        with patch.object(
            main, "_require_user", return_value=FARMER
        ), patch.object(
            main,
            "get_batch_detail",
            return_value={"id": 21, "farmer_id": OTHER_FARMER_ID},
        ):
            with self.assertRaises(HTTPException) as caught:
                main.batch_detail(21, authorization="Bearer farmer-token")

        self.assertEqual(caught.exception.status_code, 403)

    def test_batch_detail_allows_the_owner_and_admins(self):
        batch = {"id": 21, "farmer_id": FARMER["id"]}
        with patch.object(
            main, "_require_user", return_value=FARMER
        ), patch.object(main, "get_batch_detail", return_value=batch):
            self.assertEqual(
                main.batch_detail(21, authorization="Bearer farmer-token")[
                    "batch"
                ],
                batch,
            )

        with patch.object(
            main, "_require_user", return_value=ADMIN
        ), patch.object(main, "get_batch_detail", return_value=batch):
            self.assertEqual(
                main.batch_detail(21, authorization="Bearer admin-token")[
                    "batch"
                ],
                batch,
            )

    def test_created_batches_belong_to_the_authenticated_farmer(self):
        created = {"id": 31, "farmer_id": FARMER["id"], "name": "New Batch"}
        payload = main.BatchRequest(name="New Batch")

        with patch.object(
            main, "_require_user", return_value=FARMER
        ), patch.object(
            main, "create_batch", return_value=created
        ) as create, patch.object(
            main, "_record_activity"
        ):
            response = main.create_batch_endpoint(
                payload, authorization="Bearer farmer-token"
            )

        self.assertEqual(create.call_args.kwargs["farmer_id"], FARMER["id"])
        self.assertEqual(response["batch"], created)

    def test_delete_rejects_another_farmers_batch_before_deleting(self):
        with patch.object(
            main, "_require_user", return_value=FARMER
        ), patch.object(
            main, "get_batch_owner", return_value=OTHER_FARMER_ID
        ), patch.object(main, "delete_batch") as delete:
            with self.assertRaises(HTTPException) as caught:
                main.remove_batch(21, authorization="Bearer farmer-token")

        self.assertEqual(caught.exception.status_code, 403)
        delete.assert_not_called()

    def test_delete_allows_the_owner(self):
        with patch.object(
            main, "_require_user", return_value=FARMER
        ), patch.object(
            main, "get_batch_owner", return_value=FARMER["id"]
        ), patch.object(
            main, "delete_batch", return_value=True
        ) as delete, patch.object(
            main, "_record_activity"
        ):
            main.remove_batch(21, authorization="Bearer farmer-token")

        delete.assert_called_once_with(21)

    def test_trends_use_the_authenticated_farmer_id(self):
        with patch.object(
            main, "_require_user", return_value=FARMER
        ), patch.object(
            main, "fermentation_trends", return_value={}
        ) as query:
            response = main.trends("Bearer farmer-token")

        query.assert_called_once_with(FARMER["id"])
        self.assertEqual(response["scope"], "own")

    def test_trends_keep_the_admin_wide_scope(self):
        with patch.object(
            main, "_require_user", return_value=ADMIN
        ), patch.object(
            main, "fermentation_trends", return_value={}
        ) as query:
            response = main.trends("Bearer admin-token")

        query.assert_called_once_with(None)
        self.assertEqual(response["scope"], "all")


if __name__ == "__main__":
    unittest.main()
