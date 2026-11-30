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


if __name__ == "__main__":
    unittest.main()
