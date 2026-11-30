"""Offline tests for the Groq-backed AI guidance service.

No live Groq request is made: every test injects a fake client factory.
"""

import json
import unittest
from types import SimpleNamespace
from unittest.mock import patch

import ai_service

KEY = "test-key-not-a-real-secret"
REFERENCE_NOTES = "Reference quality notes."
REFERENCE_RECOMMENDATION = "Reference recommendation."
LOW_NOTE = " Please retake a clear, evenly lit cut-test photo."
LOW_CONFIDENCE_HEADING = "Image Review Guidance"
THRESHOLD = 0.60

BASE_ARGS = {
    "stage": "well_fermented",
    "reference_quality_notes": REFERENCE_NOTES,
    "reference_recommendation": REFERENCE_RECOMMENDATION,
    "low_confidence_threshold": THRESHOLD,
    "low_confidence_note": LOW_NOTE,
}

SECTIONS = {
    "quality_analysis": "The prediction indicates a well fermented batch.",
    "interpretation": "This is the CNN result, not a laboratory finding.",
    "recommendations": "Keep the current fermentation routine consistent.",
    "improvement_suggestions": "Track fermentation time for the next batch.",
}


def fake_response(content):
    message = SimpleNamespace(content=content)
    return SimpleNamespace(choices=[SimpleNamespace(message=message)])


class FakeCompletions:
    def __init__(self, content=None, error=None):
        self.content = content
        self.error = error
        self.kwargs = None

    async def create(self, **kwargs):
        self.kwargs = kwargs
        if self.error is not None:
            raise self.error
        return fake_response(self.content)


class FakeClient:
    def __init__(self, content=None, error=None):
        self.completions = FakeCompletions(content=content, error=error)
        self.chat = SimpleNamespace(completions=self.completions)
        self.closed = False

    async def close(self):
        self.closed = True


class FakeFactory:
    def __init__(self, client):
        self.client = client
        self.api_key = None

    def __call__(self, api_key):
        self.api_key = api_key
        return self.client


def fallback_result(*, low_confidence=False):
    recommendation = REFERENCE_RECOMMENDATION
    if low_confidence:
        recommendation = (
            f"{LOW_CONFIDENCE_HEADING}\n{LOW_NOTE.strip()}\n\n{recommendation}"
        )
    return {
        "quality_notes": REFERENCE_NOTES,
        "recommendation": recommendation,
        "ai_engine": "rule_based_fallback",
    }


class GroqAiServiceTests(unittest.IsolatedAsyncioTestCase):
    async def test_missing_key_uses_fallback_without_creating_client(self):
        client = FakeClient(content=json.dumps(SECTIONS))
        factory = FakeFactory(client)

        with patch.dict(ai_service.os.environ, {}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=factory,
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertIsNone(factory.api_key)
        self.assertIsNone(client.completions.kwargs)

    async def test_valid_groq_response_returns_four_sections(self):
        payload = dict(SECTIONS)
        payload["predicted_class"] = "unfermented"  # must be ignored
        client = FakeClient(content=json.dumps(payload))
        factory = FakeFactory(client)

        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                batch_name="Batch A",
                client_factory=factory,
                **BASE_ARGS,
            )

        self.assertEqual(factory.api_key, KEY)
        self.assertEqual(result["ai_engine"], ai_service.MODEL)
        self.assertEqual(
            result["quality_notes"],
            "Quality Analysis\n" + SECTIONS["quality_analysis"]
            + "\n\nInterpretation of Classification\n" + SECTIONS["interpretation"],
        )
        self.assertEqual(
            result["recommendation"],
            "Recommendations\n" + SECTIONS["recommendations"]
            + "\n\nQuality Improvement Suggestions\n"
            + SECTIONS["improvement_suggestions"],
        )
        self.assertEqual(
            [key for key, _label in ai_service.SECTIONS],
            [
                "quality_analysis",
                "interpretation",
                "recommendations",
                "improvement_suggestions",
            ],
        )
        response_payload = json.loads(client.completions.content)
        for key, _label in ai_service.SECTIONS:
            self.assertIsInstance(response_payload.get(key), str)
            self.assertTrue(response_payload[key].strip())
        self.assertNotIn("unfermented", repr(result))
        self.assertEqual(
            set(result),
            {"quality_notes", "recommendation", "ai_engine"},
        )
        self.assertTrue(client.closed)

        kwargs = client.completions.kwargs
        self.assertEqual(kwargs["model"], "openai/gpt-oss-20b")
        self.assertEqual(kwargs["response_format"], {"type": "json_object"})
        self.assertNotIn("images", kwargs)
        self.assertNotIn("base64", str(kwargs).lower())
        self.assertIn("Batch A", kwargs["messages"][1]["content"])

    async def test_low_confidence_warning_is_enforced(self):
        sections = dict(SECTIONS)
        sections["recommendations"] = (
            "The supplied confidence value should not suppress backend guidance."
        )
        sections["improvement_suggestions"] = (
            "Future batches may track confidence consistently."
        )
        payload = dict(sections)
        payload["predicted_class"] = "unfermented"  # must be ignored
        payload["confidence"] = 0.99  # must be ignored
        client = FakeClient(
            content="```json\n" + json.dumps(payload) + "\n```",
        )
        factory = FakeFactory(client)

        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.42,
                client_factory=factory,
                **BASE_ARGS,
            )

        recommendation = result["recommendation"]
        expected_prefix = (
            f"{LOW_CONFIDENCE_HEADING}\n{LOW_NOTE.strip()}\n\n"
        )
        self.assertEqual(result["ai_engine"], ai_service.MODEL)
        self.assertEqual(ai_service.LOW_CONFIDENCE_HEADING, LOW_CONFIDENCE_HEADING)
        self.assertTrue(recommendation.startswith(expected_prefix))
        self.assertEqual(recommendation.count(LOW_NOTE.strip()), 1)

        block_index = recommendation.index(LOW_CONFIDENCE_HEADING)
        recommendations_index = recommendation.index("Recommendations\n")
        improvement_index = recommendation.index(
            "Quality Improvement Suggestions\n"
        )
        self.assertLess(block_index, recommendations_index)
        self.assertLess(block_index, improvement_index)
        self.assertNotIn(
            LOW_NOTE.strip(),
            recommendation[improvement_index:],
        )
        self.assertIn(sections["recommendations"], recommendation)
        self.assertIn(sections["improvement_suggestions"], recommendation)
        self.assertNotIn("unfermented", repr(result))
        self.assertNotIn("0.99", repr(result))

        self.assertEqual(
            result["quality_notes"],
            "Quality Analysis\n" + SECTIONS["quality_analysis"]
            + "\n\nInterpretation of Classification\n" + SECTIONS["interpretation"],
        )
        self.assertEqual(
            set(result),
            {"quality_notes", "recommendation", "ai_engine"},
        )

    async def test_high_confidence_has_no_low_confidence_guidance(self):
        client = FakeClient(content=json.dumps(SECTIONS))
        factory = FakeFactory(client)

        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=factory,
                **BASE_ARGS,
            )

        self.assertNotIn(LOW_CONFIDENCE_HEADING, result["recommendation"])
        self.assertNotIn(LOW_NOTE.strip(), repr(result))
        self.assertEqual(
            result["recommendation"],
            "Recommendations\n" + SECTIONS["recommendations"]
            + "\n\nQuality Improvement Suggestions\n"
            + SECTIONS["improvement_suggestions"],
        )

    async def test_malformed_response_uses_fallback(self):
        client = FakeClient(content="not valid JSON")
        factory = FakeFactory(client)

        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=factory,
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertTrue(client.closed)

    async def test_api_exception_uses_fallback_without_leaking_key(self):
        secret_error = RuntimeError(f"request failed with {KEY}")
        client = FakeClient(error=secret_error)
        factory = FakeFactory(client)

        with (
            patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True),
            patch.object(ai_service.logger, "warning") as warning,
        ):
            result = await ai_service.generate_quality_analysis(
                confidence=0.30,
                client_factory=factory,
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result(low_confidence=True))
        self.assertNotIn(KEY, repr(result))
        self.assertNotIn(KEY, str(warning.call_args))

    async def test_empty_response_content_uses_fallback(self):
        client = FakeClient(content="   ")
        factory = FakeFactory(client)

        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=factory,
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())

    async def test_empty_choices_response_uses_fallback(self):
        class EmptyChoicesClient:
            def __init__(self):
                self.chat = SimpleNamespace(completions=self)
                self.closed = False

            async def create(self, **kwargs):
                return SimpleNamespace(choices=[])

            async def close(self):
                self.closed = True

        client = EmptyChoicesClient()
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=lambda _key: client,
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertTrue(client.closed)

    async def test_invalid_response_format_non_object_json_uses_fallback(self):
        client = FakeClient(content=json.dumps(["not", "an", "object"]))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )
        self.assertEqual(result, fallback_result())

    async def test_missing_required_field_uses_fallback(self):
        payload = dict(SECTIONS)
        del payload["recommendations"]
        client = FakeClient(content=json.dumps(payload))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )
        self.assertEqual(result, fallback_result())

    async def test_invalid_data_type_field_uses_fallback(self):
        payload = dict(SECTIONS)
        payload["quality_analysis"] = ["not", "a", "string"]
        client = FakeClient(content=json.dumps(payload))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )
        self.assertEqual(result, fallback_result())

    async def test_blank_string_field_uses_fallback(self):
        payload = dict(SECTIONS)
        payload["interpretation"] = "   \n\t  "
        client = FakeClient(content=json.dumps(payload))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )
        self.assertEqual(result, fallback_result())

    async def test_connection_failure_uses_fallback(self):
        class APIConnectionError(ConnectionError):
            pass

        client = FakeClient(error=APIConnectionError("network down"))
        with (
            patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True),
            patch.object(ai_service.logger, "warning") as warning,
        ):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertIn("transient", str(warning.call_args))
        self.assertNotIn("network down", str(warning.call_args))

    async def test_timeout_failure_uses_fallback(self):
        client = FakeClient(error=TimeoutError("timed out"))
        with (
            patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True),
            patch.object(ai_service.logger, "warning") as warning,
        ):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertIn("transient", str(warning.call_args))

    async def test_rate_limit_failure_uses_fallback(self):
        class RateLimitError(Exception):
            pass

        secret = f"rate limited {KEY}"
        client = FakeClient(error=RateLimitError(secret))
        with (
            patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True),
            patch.object(ai_service.logger, "warning") as warning,
        ):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertIn("transient", str(warning.call_args))
        self.assertNotIn(KEY, str(warning.call_args))
        self.assertNotIn("rate limited", str(warning.call_args))

    async def test_invalid_api_credentials_uses_fallback(self):
        class AuthenticationError(Exception):
            pass

        client = FakeClient(error=AuthenticationError(f"invalid key {KEY}"))
        with (
            patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True),
            patch.object(ai_service.logger, "warning") as warning,
        ):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertIn("permanent", str(warning.call_args))
        self.assertNotIn(KEY, str(warning.call_args))

    async def test_unexpected_exception_uses_fallback(self):
        client = FakeClient(error=RuntimeError("unexpected boom"))
        with (
            patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True),
            patch.object(ai_service.logger, "warning") as warning,
        ):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertIn("unexpected", str(warning.call_args))
        self.assertNotIn("boom", str(warning.call_args))

    async def test_malformed_response_content_type_uses_fallback(self):
        client = FakeClient(content=None)
        # FakeClient returns content as-is; None becomes message.content=None
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )
        self.assertEqual(result, fallback_result())

    async def test_response_contract_compatibility_on_success(self):
        client = FakeClient(content=json.dumps(SECTIONS))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )

        self.assertEqual(
            set(result.keys()),
            {"quality_notes", "recommendation", "ai_engine"},
        )
        self.assertIsInstance(result["quality_notes"], str)
        self.assertIsInstance(result["recommendation"], str)
        self.assertIsInstance(result["ai_engine"], str)
        self.assertTrue(result["quality_notes"])
        self.assertTrue(result["recommendation"])

    async def test_response_contract_compatibility_on_fallback(self):
        client = FakeClient(error=RuntimeError("fail"))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.42,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )

        self.assertEqual(
            set(result.keys()),
            {"quality_notes", "recommendation", "ai_engine"},
        )
        self.assertEqual(result["ai_engine"], ai_service.FALLBACK_ENGINE)
        self.assertTrue(result["quality_notes"])
        self.assertTrue(result["recommendation"])

    async def test_retry_exhaustion_like_transient_failure_uses_fallback(self):
        # The service relies on Groq SDK bounded retries; when retries are exhausted,
        # the SDK surfaces the transient error and the service must safely fall back.
        class APITimeoutError(TimeoutError):
            pass

        attempts = {"count": 0}

        class RetryClient:
            def __init__(self):
                self.chat = SimpleNamespace(completions=self)
                self.closed = False

            async def create(self, **kwargs):
                attempts["count"] += 1
                raise APITimeoutError("request timed out")

            async def close(self):
                self.closed = True

        client = RetryClient()
        with (
            patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True),
            patch.object(ai_service.logger, "warning") as warning,
        ):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=lambda _key: client,
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertEqual(attempts["count"], 1)
        self.assertIn("transient", str(warning.call_args))
        self.assertTrue(client.closed)

    async def test_invalid_confidence_nan_does_not_crash(self):
        client = FakeClient(content=json.dumps(SECTIONS))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                stage="well_fermented",
                confidence=float("nan"),
                reference_quality_notes=REFERENCE_NOTES,
                reference_recommendation=REFERENCE_RECOMMENDATION,
                low_confidence_threshold=THRESHOLD,
                low_confidence_note=LOW_NOTE,
                client_factory=FakeFactory(client),
            )

        self.assertEqual(result["ai_engine"], ai_service.MODEL)
        self.assertEqual(set(result.keys()), {"quality_notes", "recommendation", "ai_engine"})

    async def test_invalid_confidence_type_uses_safe_fallback_behavior(self):
        with patch.dict(ai_service.os.environ, {}, clear=True):
            result = await ai_service.generate_quality_analysis(
                stage="well_fermented",
                confidence="not-a-number",
                reference_quality_notes=REFERENCE_NOTES,
                reference_recommendation=REFERENCE_RECOMMENDATION,
                low_confidence_threshold=THRESHOLD,
                low_confidence_note=LOW_NOTE,
                client_factory=FakeFactory(FakeClient(content=json.dumps(SECTIONS))),
            )
        self.assertEqual(result, fallback_result(low_confidence=True))


class GroqAiServiceValidationTests(unittest.TestCase):
    def test_safe_confidence_handles_invalid_values(self):
        self.assertEqual(ai_service._safe_confidence("bad"), 0.0)
        self.assertEqual(ai_service._safe_confidence(None), 0.0)
        self.assertEqual(ai_service._safe_confidence(float("nan")), 0.0)
        self.assertEqual(ai_service._safe_confidence(float("inf")), 0.0)
        self.assertEqual(ai_service._safe_confidence(-1.0), 0.0)
        self.assertEqual(ai_service._safe_confidence(2.0), 1.0)
        self.assertEqual(ai_service._safe_confidence(0.42), 0.42)

    def test_error_category_classifies_transient_and_permanent(self):
        class RateLimitError(Exception):
            pass

        class AuthenticationError(Exception):
            pass

        self.assertEqual(ai_service._error_category(RateLimitError()), "transient")
        self.assertEqual(ai_service._error_category(TimeoutError()), "transient")
        self.assertEqual(ai_service._error_category(ConnectionError()), "transient")
        self.assertEqual(ai_service._error_category(AuthenticationError()), "permanent")
        self.assertEqual(ai_service._error_category(ValueError("bad")), "invalid_response")
        self.assertEqual(ai_service._error_category(RuntimeError("boom")), "unexpected")

    def test_response_text_rejects_empty_and_malformed_shapes(self):
        with self.assertRaises(ValueError):
            ai_service._response_text(SimpleNamespace(choices=[]))
        with self.assertRaises(ValueError):
            ai_service._response_text(SimpleNamespace(choices=[SimpleNamespace(message=SimpleNamespace(content=""))]))
        with self.assertRaises(ValueError):
            ai_service._response_text(SimpleNamespace(choices=[SimpleNamespace(message=SimpleNamespace(content="   "))]))

    def test_sections_from_response_rejects_invalid_payloads(self):
        with self.assertRaises(ValueError):
            ai_service._sections_from_response("not json")
        with self.assertRaises(ValueError):
            ai_service._sections_from_response(json.dumps(["bad"]))
        with self.assertRaises(ValueError):
            ai_service._sections_from_response(json.dumps({**SECTIONS, "quality_analysis": " "}))
        with self.assertRaises(ValueError):
            ai_service._sections_from_response(json.dumps({k: v for k, v in SECTIONS.items() if k != "recommendations"}))
        bad_type = dict(SECTIONS)
        bad_type["interpretation"] = 123
        with self.assertRaises(ValueError):
            ai_service._sections_from_response(json.dumps(bad_type))


class GroqAiServiceConfigTests(unittest.TestCase):
    def test_default_client_factory_uses_bounded_retries_and_timeout(self):
        captured = {}

        class FakeAsyncGroq:
            def __init__(self, **kwargs):
                captured.update(kwargs)

        with patch("groq.AsyncGroq", FakeAsyncGroq):
            client = ai_service._default_client_factory("test-key")

        self.assertIsInstance(client, FakeAsyncGroq)
        self.assertEqual(captured["api_key"], "test-key")
        self.assertEqual(captured["timeout"], ai_service.REQUEST_TIMEOUT_SECONDS)
        self.assertEqual(captured["max_retries"], ai_service.MAX_RETRIES)
        self.assertGreaterEqual(ai_service.MAX_RETRIES, 1)
        self.assertLessEqual(ai_service.MAX_RETRIES, 5)
        self.assertGreater(ai_service.REQUEST_TIMEOUT_SECONDS, 0)

    def test_public_constants_preserve_contract(self):
        self.assertEqual(ai_service.MODEL, "openai/gpt-oss-20b")
        self.assertEqual(ai_service.FALLBACK_ENGINE, "rule_based_fallback")
        self.assertEqual(
            [key for key, _ in ai_service.SECTIONS],
            [
                "quality_analysis",
                "interpretation",
                "recommendations",
                "improvement_suggestions",
            ],
        )


class GroqAiServiceAdditionalCoverageTests(unittest.IsolatedAsyncioTestCase):
    async def test_empty_batch_name_is_handled_without_crash(self):
        client = FakeClient(content=json.dumps(SECTIONS))
        factory = FakeFactory(client)

        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                batch_name="",
                client_factory=factory,
                **BASE_ARGS,
            )

        self.assertEqual(result["ai_engine"], ai_service.MODEL)
        self.assertEqual(set(result.keys()), {"quality_notes", "recommendation", "ai_engine"})
        prompt = client.completions.kwargs["messages"][1]["content"]
        self.assertNotIn("Batch name:", prompt)

    async def test_non_string_batch_name_is_handled_defensively(self):
        client = FakeClient(content=json.dumps(SECTIONS))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                stage="well_fermented",
                confidence=0.82,
                reference_quality_notes=REFERENCE_NOTES,
                reference_recommendation=REFERENCE_RECOMMENDATION,
                low_confidence_threshold=THRESHOLD,
                low_confidence_note=LOW_NOTE,
                batch_name=None,
                client_factory=FakeFactory(client),
            )

        self.assertEqual(result["ai_engine"], ai_service.MODEL)
        prompt = client.completions.kwargs["messages"][1]["content"]
        self.assertNotIn("Batch name:", prompt)

    async def test_confidence_outside_bounds_is_clamped_safely(self):
        high_client = FakeClient(content=json.dumps(SECTIONS))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            high = await ai_service.generate_quality_analysis(
                stage="well_fermented",
                confidence=1.5,
                reference_quality_notes=REFERENCE_NOTES,
                reference_recommendation=REFERENCE_RECOMMENDATION,
                low_confidence_threshold=THRESHOLD,
                low_confidence_note=LOW_NOTE,
                client_factory=FakeFactory(high_client),
            )

        self.assertEqual(high["ai_engine"], ai_service.MODEL)
        self.assertNotIn(LOW_CONFIDENCE_HEADING, high["recommendation"])

        low_client = FakeClient(content=json.dumps(SECTIONS))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            low = await ai_service.generate_quality_analysis(
                stage="well_fermented",
                confidence=-0.5,
                reference_quality_notes=REFERENCE_NOTES,
                reference_recommendation=REFERENCE_RECOMMENDATION,
                low_confidence_threshold=THRESHOLD,
                low_confidence_note=LOW_NOTE,
                client_factory=FakeFactory(low_client),
            )

        self.assertEqual(low["ai_engine"], ai_service.MODEL)
        self.assertTrue(low["recommendation"].startswith(f"{LOW_CONFIDENCE_HEADING}\n"))

    async def test_non_finite_confidence_values_are_handled_safely(self):
        for value in (float("inf"), float("-inf")):
            client = FakeClient(content=json.dumps(SECTIONS))
            with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
                result = await ai_service.generate_quality_analysis(
                    stage="well_fermented",
                    confidence=value,
                    reference_quality_notes=REFERENCE_NOTES,
                    reference_recommendation=REFERENCE_RECOMMENDATION,
                    low_confidence_threshold=THRESHOLD,
                    low_confidence_note=LOW_NOTE,
                    client_factory=FakeFactory(client),
                )
            self.assertEqual(set(result.keys()), {"quality_notes", "recommendation", "ai_engine"})
            self.assertTrue(result["recommendation"].startswith(f"{LOW_CONFIDENCE_HEADING}\n"))

    async def test_invalid_threshold_values_are_handled_defensively(self):
        for threshold in (float("nan"), float("inf"), "bad-threshold", -1.0):
            client = FakeClient(content=json.dumps(SECTIONS))
            with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
                result = await ai_service.generate_quality_analysis(
                    stage="well_fermented",
                    confidence=0.82,
                    reference_quality_notes=REFERENCE_NOTES,
                    reference_recommendation=REFERENCE_RECOMMENDATION,
                    low_confidence_threshold=threshold,
                    low_confidence_note=LOW_NOTE,
                    client_factory=FakeFactory(client),
                )
            self.assertEqual(result["ai_engine"], ai_service.MODEL)
            self.assertEqual(set(result.keys()), {"quality_notes", "recommendation", "ai_engine"})
            self.assertNotIn(LOW_CONFIDENCE_HEADING, result["recommendation"])

    async def test_client_factory_initialization_failure_uses_fallback(self):
        def broken_factory(_api_key):
            raise RuntimeError(f"init failed with {KEY}")

        with (
            patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True),
            patch.object(ai_service.logger, "warning") as warning,
        ):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=broken_factory,
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertNotIn(KEY, str(warning.call_args))
        self.assertEqual(set(result.keys()), {"quality_notes", "recommendation", "ai_engine"})

    async def test_fallback_uses_safe_defaults_for_empty_reference_text(self):
        with patch.dict(ai_service.os.environ, {}, clear=True):
            result = await ai_service.generate_quality_analysis(
                stage="well_fermented",
                confidence=0.82,
                reference_quality_notes="   ",
                reference_recommendation="",
                low_confidence_threshold=THRESHOLD,
                low_confidence_note=LOW_NOTE,
                client_factory=FakeFactory(FakeClient(content=json.dumps(SECTIONS))),
            )

        self.assertEqual(result["ai_engine"], ai_service.FALLBACK_ENGINE)
        self.assertEqual(result["quality_notes"], ai_service.DEFAULT_FALLBACK_NOTES)
        self.assertEqual(result["recommendation"], ai_service.DEFAULT_FALLBACK_RECOMMENDATION)
        self.assertEqual(set(result.keys()), {"quality_notes", "recommendation", "ai_engine"})

    async def test_low_confidence_fallback_preserves_default_text_when_note_empty(self):
        with patch.dict(ai_service.os.environ, {}, clear=True):
            result = await ai_service.generate_quality_analysis(
                stage="well_fermented",
                confidence=0.30,
                reference_quality_notes="",
                reference_recommendation=None,
                low_confidence_threshold=THRESHOLD,
                low_confidence_note="   ",
                client_factory=FakeFactory(FakeClient(content=json.dumps(SECTIONS))),
            )

        self.assertEqual(result["ai_engine"], ai_service.FALLBACK_ENGINE)
        self.assertEqual(result["quality_notes"], ai_service.DEFAULT_FALLBACK_NOTES)
        self.assertEqual(result["recommendation"], ai_service.DEFAULT_FALLBACK_RECOMMENDATION)

    async def test_oversized_response_section_uses_fallback(self):
        payload = dict(SECTIONS)
        payload["recommendations"] = "x" * (ai_service.MAX_SECTION_CHARS + 1)
        client = FakeClient(content=json.dumps(payload))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.82,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )

        self.assertEqual(result, fallback_result())
        self.assertEqual(set(result.keys()), {"quality_notes", "recommendation", "ai_engine"})

    async def test_successful_response_does_not_modify_cnn_contract_fields(self):
        client = FakeClient(content=json.dumps(SECTIONS))
        with patch.dict(ai_service.os.environ, {"GROQ_API_KEY": KEY}, clear=True):
            result = await ai_service.generate_quality_analysis(
                confidence=0.91,
                client_factory=FakeFactory(client),
                **BASE_ARGS,
            )

        self.assertEqual(set(result.keys()), {"quality_notes", "recommendation", "ai_engine"})
        self.assertNotIn("predicted_class", result)
        self.assertNotIn("confidence", result)
        self.assertNotIn("stage", result)


if __name__ == "__main__":
    unittest.main()
