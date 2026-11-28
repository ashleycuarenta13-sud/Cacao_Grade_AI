"""Offline unit tests for password-reset helpers and API behaviour.

No PostgreSQL, SMTP server or running FastAPI app is needed:

    cd backend
    .venv\\Scripts\\python.exe -m unittest test_password_reset -v

The tests patch the database/email boundaries, so they never send mail or
require live services.
"""

import hashlib
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))

import auth  # noqa: E402
import main  # noqa: E402


class _FakeRequest:
    class _Client:
        host = "203.0.113.7"

    client = _Client()


class GenericResponseTests(unittest.TestCase):
    def test_generic_messages_never_mention_accounts_or_tokens(self):
        forgot = main.GENERIC_FORGOT_PASSWORD_RESPONSE
        success = main.GENERIC_RESET_SUCCESS_RESPONSE
        self.assertEqual(forgot["status"], "success")
        self.assertEqual(success["status"], "success")
        for text in (forgot["message"], success["message"],
                     main.INVALID_RESET_LINK_DETAIL, main.RESET_RATE_LIMIT_DETAIL):
            lowered = text.lower()
            self.assertNotIn("token", lowered)
            self.assertNotIn("link has been sent to", lowered)
            self.assertNotIn("@", text)


class RateLimiterTests(unittest.TestCase):
    def test_limits_per_key_and_prunes_expired_events(self):
        limiter = main._RateLimiter(max_requests=2, window_seconds=900)
        clock = {"now": 100.0}

        with patch.object(main.time, "monotonic", side_effect=lambda: clock["now"]):
            self.assertTrue(limiter.allow("email:a@x.test", "ip:1"))
            self.assertTrue(limiter.allow("email:a@x.test", "ip:1"))
            self.assertFalse(limiter.allow("email:a@x.test", "ip:1"))
            # A different email with the same IP is still blocked by the IP key.
            self.assertFalse(limiter.allow("email:b@x.test", "ip:1"))
            # A different IP is allowed.
            self.assertTrue(limiter.allow("email:c@x.test", "ip:2"))

            clock["now"] += 901.0
            self.assertTrue(limiter.allow("email:a@x.test", "ip:1"))


class TokenHashingTests(unittest.TestCase):
    def test_only_sha256_digest_is_derived_from_raw_token(self):
        raw = "example.raw-token_value"
        expected = hashlib.sha256(raw.encode("utf-8")).hexdigest()
        self.assertEqual(auth._hash_reset_token(raw), expected)
        self.assertNotEqual(auth._hash_reset_token(raw), raw)
        self.assertEqual(auth._hash_reset_token(raw), auth._hash_reset_token(raw))

    def test_ttl_reads_environment_with_safe_default(self):
        with patch.dict(auth.os.environ, {}, clear=False):
            auth.os.environ.pop("CACAO_RESET_TOKEN_TTL_SECONDS", None)
            self.assertEqual(auth._reset_token_ttl_seconds(), 900)
        with patch.dict(auth.os.environ, {"CACAO_RESET_TOKEN_TTL_SECONDS": "60"}):
            self.assertEqual(auth._reset_token_ttl_seconds(), 60)
        with patch.dict(auth.os.environ, {"CACAO_RESET_TOKEN_TTL_SECONDS": "bad"}):
            self.assertEqual(auth._reset_token_ttl_seconds(), 900)

    def test_short_password_is_rejected_before_database_access(self):
        with patch.object(auth, "get_connection", side_effect=AssertionError("DB used")):
            with self.assertRaises(auth.PasswordResetError):
                auth.consume_password_reset_token("raw-token", "short")


class EndpointTests(unittest.TestCase):
    def setUp(self):
        main.reset_request_limiter = main._RateLimiter(
            main.RESET_RATE_LIMIT_MAX, main.RESET_RATE_LIMIT_WINDOW_SECONDS
        )

    def test_forgot_password_is_generic_for_unknown_email(self):
        with patch.object(main, "get_user_by_email", return_value=None) as lookup, \
             patch.object(main, "create_password_reset_token") as create, \
             patch.object(main, "send_password_reset_email") as send:
            response = main.forgot_password(
                main.ForgotPasswordRequest(email="missing@example.test"),
                _FakeRequest(),
            )
        self.assertEqual(response, main.GENERIC_FORGOT_PASSWORD_RESPONSE)
        lookup.assert_called_once()
        create.assert_not_called()
        send.assert_not_called()

    def test_forgot_password_sends_link_but_never_returns_it(self):
        user = {"id": 7, "email": "user@example.test", "is_active": True}
        with patch.object(main, "get_user_by_email", return_value=user), \
             patch.object(main, "create_password_reset_token", return_value="raw-token") as create, \
             patch.object(main, "_reset_link_ttl_minutes", return_value=15), \
             patch.object(main, "send_password_reset_email") as send:
            response = main.forgot_password(
                main.ForgotPasswordRequest(email="USER@example.test"),
                _FakeRequest(),
            )
        self.assertEqual(response, main.GENERIC_FORGOT_PASSWORD_RESPONSE)
        self.assertNotIn("raw-token", str(response))
        create.assert_called_once_with(7)
        recipient, url, minutes = send.call_args.args
        self.assertEqual(recipient, "user@example.test")
        self.assertIn("token=raw-token", url)
        self.assertEqual(minutes, 15)

    def test_forgot_password_email_failure_still_returns_generic_body(self):
        user = {"id": 7, "email": "user@example.test", "is_active": True}
        with patch.object(main, "get_user_by_email", return_value=user), \
             patch.object(main, "create_password_reset_token", return_value="raw-token"), \
             patch.object(main, "send_password_reset_email", side_effect=RuntimeError("smtp")):
            response = main.forgot_password(
                main.ForgotPasswordRequest(email="user@example.test"),
                _FakeRequest(),
            )
        self.assertEqual(response, main.GENERIC_FORGOT_PASSWORD_RESPONSE)

    def test_reset_password_rejects_mismatch_and_bad_token_generically(self):
        payload = main.ResetPasswordRequest(
            token="raw-token",
            new_password="long-enough-1",
            confirm_password="different-1",
        )
        with self.assertRaises(main.HTTPException) as mismatch:
            main.reset_password(payload, _FakeRequest())
        self.assertEqual(mismatch.exception.status_code, 400)
        self.assertEqual(mismatch.exception.detail, main.INVALID_RESET_LINK_DETAIL)

        payload.confirm_password = "long-enough-1"
        with patch.object(
            main, "consume_password_reset_token",
            side_effect=auth.PasswordResetError("expired"),
        ):
            with self.assertRaises(main.HTTPException) as invalid:
                main.reset_password(payload, _FakeRequest())
        self.assertEqual(invalid.exception.detail, main.INVALID_RESET_LINK_DETAIL)

    def test_reset_password_success_does_not_echo_secrets(self):
        payload = main.ResetPasswordRequest(
            token="raw-token",
            new_password="long-enough-1",
            confirm_password="long-enough-1",
        )
        with patch.object(main, "consume_password_reset_token", return_value=7) as consume:
            response = main.reset_password(payload, _FakeRequest())
        self.assertEqual(response, main.GENERIC_RESET_SUCCESS_RESPONSE)
        self.assertNotIn("raw-token", str(response))
        self.assertNotIn("long-enough-1", str(response))
        consume.assert_called_once_with("raw-token", "long-enough-1")

    def test_forgot_password_is_throttled_per_email_and_ip(self):
        payload = main.ForgotPasswordRequest(email="spam@example.test")
        with patch.object(main, "get_user_by_email", return_value=None):
            for _ in range(main.RESET_RATE_LIMIT_MAX):
                self.assertEqual(
                    main.forgot_password(payload, _FakeRequest()),
                    main.GENERIC_FORGOT_PASSWORD_RESPONSE,
                )
            with self.assertRaises(main.HTTPException) as throttled:
                main.forgot_password(payload, _FakeRequest())
        self.assertEqual(throttled.exception.status_code, 429)


if __name__ == "__main__":
    unittest.main()
