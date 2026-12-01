"""Offline checks for the /api/auth/google endpoint.

Token verification, user lookup, session creation, and activity logging are
mocked so these checks need neither real Google credentials nor PostgreSQL.

Run:  .venv\\Scripts\\python.exe test_google_auth.py
"""

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi import HTTPException

sys.path.insert(0, str(Path(__file__).resolve().parent))

import main  # noqa: E402


GOOGLE_INFO = {
    "sub": "google-sub-1",
    "email": "farmer@example.com",
    "name": "Rico Respecia",
    "email_verified": True,
}

FARMER = {
    "id": 7,
    "full_name": "Rico Respecia",
    "email": "farmer@example.com",
    "role": "farmer",
    "is_active": True,
}


def _payload():
    return main.GoogleLoginRequest(id_token="fake-id-token")


class GoogleLoginTests(unittest.TestCase):
    def test_missing_client_id_returns_configuration_error(self):
        with patch.object(main, "GOOGLE_CLIENT_ID", ""):
            with self.assertRaises(HTTPException) as raised:
                main.google_login(_payload())

        self.assertEqual(raised.exception.status_code, 500)
        self.assertEqual(
            raised.exception.detail,
            "Google sign-in is not configured on the server.",
        )

    def test_invalid_token_returns_401(self):
        with patch.object(main, "GOOGLE_CLIENT_ID", "test-client"), patch.object(
            main.google_id_token,
            "verify_oauth2_token",
            side_effect=ValueError("bad token"),
        ):
            with self.assertRaises(HTTPException) as raised:
                main.google_login(_payload())

        self.assertEqual(raised.exception.status_code, 401)

    def test_unverified_email_returns_401(self):
        info = dict(GOOGLE_INFO, email_verified=False)
        with patch.object(main, "GOOGLE_CLIENT_ID", "test-client"), patch.object(
            main.google_id_token,
            "verify_oauth2_token",
            return_value=info,
        ):
            with self.assertRaises(HTTPException) as raised:
                main.google_login(_payload())

        self.assertEqual(raised.exception.status_code, 401)

    def test_valid_token_returns_session_and_public_user(self):
        with patch.object(main, "GOOGLE_CLIENT_ID", "test-client"), patch.object(
            main.google_id_token,
            "verify_oauth2_token",
            return_value=GOOGLE_INFO,
        ), patch.object(
            main,
            "get_or_create_google_user",
            return_value=FARMER,
        ) as get_user, patch.object(
            main,
            "create_session",
            return_value="session-token",
        ) as create, patch.object(main, "_record_activity") as activity:
            result = main.google_login(_payload())

        get_user.assert_called_once_with(
            google_sub="google-sub-1",
            email="farmer@example.com",
            full_name="Rico Respecia",
        )
        create.assert_called_once_with(7, "farmer")
        activity.assert_called_once_with(FARMER, "User login")
        self.assertEqual(result["status"], "success")
        self.assertEqual(result["token"], "session-token")
        self.assertEqual(
            result["user"],
            {
                "id": 7,
                "full_name": "Rico Respecia",
                "email": "farmer@example.com",
                "role": "farmer",
            },
        )

    def test_inactive_account_returns_403_and_creates_no_session(self):
        inactive = dict(FARMER, is_active=False)
        with patch.object(main, "GOOGLE_CLIENT_ID", "test-client"), patch.object(
            main.google_id_token,
            "verify_oauth2_token",
            return_value=GOOGLE_INFO,
        ), patch.object(
            main,
            "get_or_create_google_user",
            return_value=inactive,
        ), patch.object(main, "create_session") as create:
            with self.assertRaises(HTTPException) as raised:
                main.google_login(_payload())

        self.assertEqual(raised.exception.status_code, 403)
        create.assert_not_called()

    def test_unsupported_role_returns_409_and_creates_no_session(self):
        retired = dict(FARMER, role="staff")
        with patch.object(main, "GOOGLE_CLIENT_ID", "test-client"), patch.object(
            main.google_id_token,
            "verify_oauth2_token",
            return_value=GOOGLE_INFO,
        ), patch.object(
            main,
            "get_or_create_google_user",
            return_value=retired,
        ), patch.object(main, "create_session") as create:
            with self.assertRaises(HTTPException) as raised:
                main.google_login(_payload())

        self.assertEqual(raised.exception.status_code, 409)
        create.assert_not_called()


if __name__ == "__main__":
    unittest.main(verbosity=2)
