"""Offline tests for analysis-draft AI completion state.

No live Groq request and no database write is made here; every external
collaborator is mocked.
"""

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch

from fastapi import HTTPException

sys.path.insert(0, str(Path(__file__).resolve().parent))

import ai_service  # noqa: E402
import database  # noqa: E402
import main  # noqa: E402


DRAFT_ID = "12345678-1234-5678-1234-567812345678"
USER_ID = 7
PREDICTED_CLASS = "partially_fermented"
CONFIDENCE = 0.7105
FALLBACK_NOTES = "Visual quality observations are unavailable."
FALLBACK_RECOMMENDATION = "Please review the cacao fermentation result."


def _draft(
    engine,
    quality_notes=FALLBACK_NOTES,
    recommendation=FALLBACK_RECOMMENDATION,
):
    return {
        "draft_id": DRAFT_ID,
        "filename": "cut-test.jpg",
        "predicted_class": PREDICTED_CLASS,
        "confidence": CONFIDENCE,
        "quality_notes": quality_notes,
        "recommendation": recommendation,
        "image_url": "/uploads/cut-test.jpg",
        "engine": engine,
        "batch_name": "North Plot",
    }


class DraftAiStatusTests(unittest.TestCase):
    def test_pending_cnn_engine_is_not_ready(self):
        draft = _draft("cnn")

        self.assertEqual(main.draft_ai_status(draft), main.DRAFT_AI_PENDING)

    def test_missing_ai_content_is_not_ready_even_with_ai_engine(self):
        draft = _draft(ai_service.FALLBACK_ENGINE, quality_notes="   ")

        self.assertEqual(main.draft_ai_status(draft), main.DRAFT_AI_PENDING)

    def test_successful_groq_engine_is_ready(self):
        draft = _draft(
            ai_service.MODEL,
            quality_notes="Quality Analysis\nEven brown cut surface.",
            recommendation="Recommendations\nKeep drying carefully.",
        )

        self.assertEqual(main.draft_ai_status(draft), main.DRAFT_AI_SUCCESS)

    def test_rule_based_fallback_engine_is_ready(self):
        draft = _draft(ai_service.FALLBACK_ENGINE)

        self.assertEqual(main.draft_ai_status(draft), main.DRAFT_AI_FALLBACK)


class CheckAnalysisDraftTests(unittest.TestCase):
    def _call(self, draft, user=None):
        if user is None:
            user = {"id": USER_ID, "role": "farmer"}
        credentials = SimpleNamespace(credentials="test-token")

        with patch.object(
            main, "get_user_by_token", return_value=user
        ) as token_lookup, patch.object(
            main, "get_analysis_draft", return_value=draft
        ) as draft_lookup:
            result = main.check_analysis_draft(DRAFT_ID, credentials)

        return result, token_lookup, draft_lookup

    def test_pending_draft_is_not_prematurely_ready(self):
        result, token_lookup, draft_lookup = self._call(_draft("cnn"))

        self.assertFalse(result["ai_ready"])
        self.assertEqual(result["ai_status"], main.DRAFT_AI_PENDING)
        self.assertEqual(result["quality_notes"], FALLBACK_NOTES)
        self.assertEqual(result["recommendation"], FALLBACK_RECOMMENDATION)
        self.assertEqual(result["predicted_class"], PREDICTED_CLASS)
        self.assertEqual(result["confidence"], CONFIDENCE)
        token_lookup.assert_called_once_with("test-token")
        draft_lookup.assert_called_once_with(draft_id=DRAFT_ID, user_id=USER_ID)

    def test_successful_groq_draft_is_ready(self):
        notes = "Quality Analysis\nEven brown cut surface."
        recommendation = "Recommendations\nKeep drying carefully."
        result, _, _ = self._call(
            _draft(ai_service.MODEL, quality_notes=notes, recommendation=recommendation)
        )

        self.assertTrue(result["ai_ready"])
        self.assertEqual(result["ai_status"], main.DRAFT_AI_SUCCESS)
        self.assertEqual(result["quality_notes"], notes)
        self.assertEqual(result["recommendation"], recommendation)
        self.assertEqual(result["engine"], ai_service.MODEL)
        self.assertEqual(result["predicted_class"], PREDICTED_CLASS)
        self.assertEqual(result["confidence"], CONFIDENCE)

    def test_groq_failure_fallback_draft_is_ready_to_save(self):
        result, _, draft_lookup = self._call(_draft(ai_service.FALLBACK_ENGINE))

        self.assertTrue(result["ai_ready"])
        self.assertEqual(result["ai_status"], main.DRAFT_AI_FALLBACK)
        self.assertEqual(result["quality_notes"], FALLBACK_NOTES)
        self.assertEqual(result["recommendation"], FALLBACK_RECOMMENDATION)
        self.assertEqual(result["engine"], ai_service.FALLBACK_ENGINE)
        self.assertEqual(result["predicted_class"], PREDICTED_CLASS)
        self.assertEqual(result["confidence"], CONFIDENCE)
        draft_lookup.assert_called_once_with(draft_id=DRAFT_ID, user_id=USER_ID)

    def test_unauthenticated_request_is_rejected(self):
        credentials = SimpleNamespace(credentials="")
        with patch.object(main, "get_user_by_token", return_value=None), patch.object(
            main, "get_analysis_draft"
        ) as draft_lookup:
            with self.assertRaises(HTTPException) as caught:
                main.check_analysis_draft(DRAFT_ID, credentials)

        self.assertEqual(caught.exception.status_code, 401)
        draft_lookup.assert_not_called()

    def test_disallowed_role_is_rejected_before_draft_lookup(self):
        credentials = SimpleNamespace(credentials="test-token")
        with patch.object(
            main, "get_user_by_token", return_value={"id": USER_ID, "role": "buyer"}
        ), patch.object(main, "get_analysis_draft") as draft_lookup:
            with self.assertRaises(HTTPException) as caught:
                main.check_analysis_draft(DRAFT_ID, credentials)

        self.assertEqual(caught.exception.status_code, 403)
        draft_lookup.assert_not_called()

    def test_invalid_draft_id_is_rejected(self):
        credentials = SimpleNamespace(credentials="test-token")
        with patch.object(
            main, "get_user_by_token", return_value={"id": USER_ID, "role": "farmer"}
        ):
            with self.assertRaises(HTTPException) as caught:
                main.check_analysis_draft("not-a-uuid", credentials)

        self.assertEqual(caught.exception.status_code, 400)


class DraftDatabaseTests(unittest.TestCase):
    class _Cursor:
        def __init__(self, row=None, rowcount=1):
            self.calls = []
            self.row = row
            self.rowcount = rowcount

        def execute(self, query, parameters):
            self.calls.append((query, parameters))

        def fetchone(self):
            return self.row

        def close(self):
            pass

    class _Connection:
        def __init__(self, cursor):
            self.cursor_instance = cursor

        def cursor(self):
            return self.cursor_instance

        def commit(self):
            pass

        def rollback(self):
            pass

        def close(self):
            pass

    def test_draft_lookup_is_scoped_to_the_authenticated_user(self):
        cursor = self._Cursor(row=None)
        connection = self._Connection(cursor)

        with patch.object(database, "get_connection", return_value=connection):
            result = database.get_analysis_draft(DRAFT_ID, USER_ID)

        self.assertIsNone(result)
        query, parameters = cursor.calls[0]
        self.assertIn("user_id = %s", query)
        self.assertEqual(parameters, (DRAFT_ID, USER_ID))

    def test_ai_update_writes_all_final_content_in_one_statement(self):
        cursor = self._Cursor(row=(DRAFT_ID,))
        connection = self._Connection(cursor)

        with patch.object(database, "get_connection", return_value=connection):
            updated = database.update_analysis_draft_ai_result(
                draft_id=DRAFT_ID,
                user_id=USER_ID,
                quality_notes=FALLBACK_NOTES,
                recommendation=FALLBACK_RECOMMENDATION,
                engine=ai_service.FALLBACK_ENGINE,
            )

        self.assertTrue(updated)
        select_query, select_parameters = cursor.calls[0]
        update_query, update_parameters = cursor.calls[1]
        self.assertIn("user_id = %s", select_query)
        self.assertEqual(select_parameters, (DRAFT_ID, USER_ID))
        self.assertIn("quality_notes = %s", update_query)
        self.assertIn("recommendation = %s", update_query)
        self.assertIn("engine = %s", update_query)
        self.assertEqual(
            update_parameters,
            (
                FALLBACK_NOTES,
                FALLBACK_RECOMMENDATION,
                ai_service.FALLBACK_ENGINE,
                DRAFT_ID,
                USER_ID,
            ),
        )


class DraftBackgroundAiTests(unittest.IsolatedAsyncioTestCase):
    async def _run_background_task(self, result):
        with patch.object(
            main, "ai_cacao_analysis", new=AsyncMock(return_value=result)
        ), patch.object(
            main, "update_analysis_draft_ai_result", return_value=True
        ) as update:
            await main.generate_draft_ai_notes(
                DRAFT_ID,
                USER_ID,
                b"image-bytes",
                "image/jpeg",
                PREDICTED_CLASS,
                CONFIDENCE,
                batch_name="North Plot",
            )
        return update

    async def test_successful_groq_result_marks_draft_completed(self):
        result = {
            "quality_notes": "Quality Analysis\nEven brown cut surface.",
            "recommendation": "Recommendations\nKeep drying carefully.",
            "ai_engine": ai_service.MODEL,
        }

        update = await self._run_background_task(result)

        update.assert_called_once_with(
            draft_id=DRAFT_ID,
            user_id=USER_ID,
            quality_notes=result["quality_notes"],
            recommendation=result["recommendation"],
            engine=ai_service.MODEL,
        )
        draft = _draft(
            update.call_args.kwargs["engine"],
            update.call_args.kwargs["quality_notes"],
            update.call_args.kwargs["recommendation"],
        )
        self.assertEqual(main.draft_ai_status(draft), main.DRAFT_AI_SUCCESS)

    async def test_groq_failure_result_marks_fallback_completed(self):
        result = {
            "quality_notes": FALLBACK_NOTES,
            "recommendation": FALLBACK_RECOMMENDATION,
            "ai_engine": ai_service.FALLBACK_ENGINE,
        }

        update = await self._run_background_task(result)

        update.assert_called_once_with(
            draft_id=DRAFT_ID,
            user_id=USER_ID,
            quality_notes=FALLBACK_NOTES,
            recommendation=FALLBACK_RECOMMENDATION,
            engine=ai_service.FALLBACK_ENGINE,
        )
        draft = _draft(
            update.call_args.kwargs["engine"],
            update.call_args.kwargs["quality_notes"],
            update.call_args.kwargs["recommendation"],
        )
        self.assertEqual(main.draft_ai_status(draft), main.DRAFT_AI_FALLBACK)


if __name__ == "__main__":
    unittest.main()
