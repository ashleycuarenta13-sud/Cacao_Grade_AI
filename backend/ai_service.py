"""Groq-backed AI Quality Notes service for CacaoGradeAI.

The Groq SDK is used exclusively on the FastAPI backend. The model receives
only classification metadata and validated reference guidance; it never
receives the uploaded photograph, never performs local inference, and cannot
change the authoritative CNN prediction.

The public function :func:`generate_quality_analysis` keeps the existing
``quality_notes`` / ``recommendation`` / ``ai_engine`` contract so neither the
database schema nor the Flutter client needs to change.
"""

from __future__ import annotations

import json
import logging
import math
import os
import re
from typing import Any, Callable

MODEL = "openai/gpt-oss-20b"
REQUEST_TIMEOUT_SECONDS = 20.0
# Bounded SDK retries for transient transport/rate-limit/server failures.
# Groq SDK retries are applied only to retryable errors; this remains bounded.
MAX_RETRIES = 2
MAX_COMPLETION_TOKENS = 900
MAX_SECTION_CHARS = 1200
FALLBACK_ENGINE = "rule_based_fallback"

# Safe response-contract defaults used only when callers provide unusable
# fallback text. These do not affect CNN classification.
DEFAULT_FALLBACK_NOTES = "Quality observations are unavailable."
DEFAULT_FALLBACK_RECOMMENDATION = "Please review the cacao fermentation result."

# Backend-owned guidance. It is deliberately not part of SECTIONS: the model
# still returns exactly four sections, while this block is inserted outside
# them when the existing confidence threshold requires an image review.
LOW_CONFIDENCE_HEADING = "Image Review Guidance"

SECTIONS = (
    ("quality_analysis", "Quality Analysis"),
    ("interpretation", "Interpretation of Classification"),
    ("recommendations", "Recommendations"),
    ("improvement_suggestions", "Quality Improvement Suggestions"),
)

# Prompt-only guidance. It helps the model keep each section tied to the
# predicted class; it is never used for classification or storage.
CLASS_PROMPT_GUIDANCE = {
    "well_fermented": {
        "quality_analysis": (
            "Describe the prediction as consistent with a fermentation stage "
            "commonly associated with desirable development; do not claim "
            "observed color, aroma, or flavor."
        ),
        "interpretation": (
            "Explain that this may suggest satisfactory fermentation progress, "
            "but it does not establish final flavor, aroma, quality, or "
            "premium product suitability."
        ),
        "recommendations": (
            "Preserve this batch's condition through appropriate drying, "
            "sorting, handling, and storage; avoid unnecessary additional "
            "fermentation and conditions that may compromise quality."
        ),
        "improvement_suggestions": (
            "Suggest maintaining consistent fermentation management, "
            "monitoring, and documentation for future fermentation batches only."
        ),
    },
    "partially_fermented": {
        "quality_analysis": (
            "Describe the prediction as indicating characteristics associated "
            "with partial or incomplete fermentation."
        ),
        "interpretation": (
            "Explain that fermentation may not have progressed sufficiently "
            "to develop the expected characteristics, while keeping the "
            "image-based limitation explicit."
        ),
        "recommendations": (
            "Suggest evaluating this batch's condition, reviewing its handling "
            "and post-harvest status, and considering appropriate drying, "
            "sorting, or storage; do not restart, extend, or continue "
            "fermentation without additional assessment."
        ),
        "improvement_suggestions": (
            "For future fermentation batches only, focus on improved "
            "fermentation management, monitoring, consistency, and process "
            "documentation."
        ),
    },
    "over_fermented": {
        "quality_analysis": (
            "Explain that the visual classification suggests fermentation may "
            "have progressed beyond the desired condition."
        ),
        "interpretation": (
            "Explain that excessive fermentation may affect cacao quality "
            "characteristics, but the prediction alone cannot establish "
            "final flavor, quality, or usability of the batch."
        ),
        "recommendations": (
            "Suggest evaluating the batch's condition and reviewing appropriate "
            "post-harvest handling before any further processing, without "
            "assuming final quality from the prediction. Appropriate drying, "
            "sorting, handling, or storage may be mentioned where relevant, but "
            "do not instruct immediate stopping, restarting, re-fermentation, "
            "or drastic drying interventions."
        ),
        "improvement_suggestions": (
            "For future fermentation batches only, focus on monitoring, "
            "process consistency, appropriate fermentation management, and "
            "preventing excessive fermentation."
        ),
    },
    "unfermented": {
        "quality_analysis": (
            "Describe the prediction as indicating characteristics associated "
            "with insufficient or absent fermentation."
        ),
        "interpretation": (
            "Explain that the beans may not have developed the expected "
            "fermentation characteristics, while acknowledging the limits of "
            "image-based classification."
        ),
        "recommendations": (
            "Suggest evaluating this batch's actual condition and considering "
            "the intended post-harvest processing stage before choosing "
            "handling steps; do not assume it is automatically ready for another "
            "fermentation step or promise a guaranteed corrective outcome."
        ),
        "improvement_suggestions": (
            "For future fermentation batches only, focus on proper fermentation "
            "management, monitoring, process consistency, and documentation."
        ),
    },
}

logger = logging.getLogger(__name__)


_TRANSIENT_GROQ_ERROR_NAMES = {
    "APIConnectionError",
    "APITimeoutError",
    "RateLimitError",
    "InternalServerError",
    "ConflictError",
}

_PERMANENT_GROQ_ERROR_NAMES = {
    "AuthenticationError",
    "BadRequestError",
    "NotFoundError",
    "PermissionDeniedError",
    "UnprocessableEntityError",
}


def get_api_key() -> str:
    """Return the configured Groq key without ever logging its value."""

    value = os.getenv("GROQ_API_KEY")
    return value.strip() if isinstance(value, str) else ""


def _safe_confidence(value: Any) -> float:
    """Return a finite confidence in [0, 1], or 0.0 for invalid input."""

    try:
        confidence = float(value)
    except (TypeError, ValueError):
        return 0.0
    if not math.isfinite(confidence):
        return 0.0
    if confidence < 0.0:
        return 0.0
    if confidence > 1.0:
        return 1.0
    return confidence


def _safe_text(value: Any, default: str) -> str:
    """Return non-empty trimmed text, otherwise a safe default."""

    if isinstance(value, str):
        cleaned = value.strip()
        if cleaned:
            return cleaned
    return default


def _error_category(exc: Exception) -> str:
    """Classify errors for safe logging without exposing sensitive details."""

    name = type(exc).__name__
    if name in _TRANSIENT_GROQ_ERROR_NAMES:
        return "transient"
    if name in _PERMANENT_GROQ_ERROR_NAMES:
        return "permanent"
    if isinstance(exc, (TimeoutError, ConnectionError)):
        return "transient"
    if isinstance(exc, (json.JSONDecodeError, ValueError, TypeError, KeyError)):
        return "invalid_response"
    return "unexpected"


def _is_transient_error(exc: Exception) -> bool:
    return _error_category(exc) == "transient"


def _default_client_factory(api_key: str) -> Any:
    # Imported lazily so a missing SDK degrades to the existing fallback
    # instead of preventing the FastAPI app from importing.
    from groq import AsyncGroq

    return AsyncGroq(
        api_key=api_key,
        timeout=REQUEST_TIMEOUT_SECONDS,
        max_retries=MAX_RETRIES,
    )


def _fallback(
    quality_notes: str,
    recommendation: str,
) -> dict[str, str]:
    return {
        "quality_notes": _safe_text(quality_notes, DEFAULT_FALLBACK_NOTES),
        "recommendation": _safe_text(recommendation, DEFAULT_FALLBACK_RECOMMENDATION),
        "ai_engine": FALLBACK_ENGINE,
    }


def _prompt_guidance_for_stage(stage: str) -> str:
    """Return prompt-only guidance for the supplied category spelling."""

    key = str(stage or "").strip().lower().replace("-", "_").replace(" ", "_")
    guidance = CLASS_PROMPT_GUIDANCE.get(key)
    if not guidance:
        return "- Keep all guidance tied only to the predicted category shown above."

    labels = dict(SECTIONS)
    return "\n".join(
        f"- {labels[section]}: {text}"
        for section, text in guidance.items()
    )


def build_prompt(
    *,
    stage: str,
    confidence: float,
    reference_notes: str,
    reference_recommendation: str,
    batch_name: str = "",
    low_confidence: bool = False,
) -> str:
    """Build a compact, metadata-only prompt for the Groq model."""

    stage_display = stage.replace("_", " ").title()
    safe_batch_name = " ".join(batch_name.strip().split())[:80]
    batch_line = (
        f"- Batch name: {safe_batch_name}\n" if safe_batch_name else ""
    )
    class_guidance = _prompt_guidance_for_stage(stage)
    heading_lines = "\n".join(label for _, label in SECTIONS)
    confidence_line = (
        f"- CNN confidence: {confidence * 100:.1f}%\n"
        if confidence is not None
        else ""
    )
    confidence_note = (
        "\n11. The system supplies low-confidence image-review advice "
        "separately. Do not generate your own retake or photo-capture "
        "instructions, confidence categories, or percentages."
        if low_confidence
        else ""
    )

    return f"""Write professional, farmer-friendly cacao quality guidance from
classification metadata only.

You are a text-only assistant. You are NOT given the photograph and must never
say that you saw, examined, smelled, tasted, or measured the beans.

AUTHORITATIVE CNN RESULT (final category label, not a laboratory verdict):
- Predicted fermentation category: {stage_display}
{confidence_line}{batch_line}
REFERENCE GUIDANCE (general category context, not observations of this
particular sample):
- {reference_notes}
- {reference_recommendation}

CATEGORY-SPECIFIC INSTRUCTIONS (follow these for {stage_display}):
{class_guidance}

DISPLAY FORMAT:
The backend will display the four values under these exact headings, in this
order:
{heading_lines}
Do not include these headings, greetings, summaries, conclusions, bullets,
numbered lists, markdown tables, or emojis inside the values.

WRITING RULES:
1. The CNN is the only source of the predicted class and confidence. Keep both
   unchanged; do not calculate, invent, rename, or categorize confidence, do
   not assign likelihood labels, do not independently classify, and do not
   contradict the predicted class.
2. Treat the CNN output strictly as an image-based fermentation classification,
   not a verified physical, chemical, laboratory, or sensory assessment. Do not
   state or imply that it directly confirms flavor, aroma, chemical properties,
   food safety, marketability, or actual sensory quality. Clearly distinguish
   the predicted classification from verified cacao quality. If you mention
   confidence, state only the supplied value when it helps caution; otherwise
   omit confidence statements.
3. Use the reference text and category-specific instructions only as general
   context or possible implications, never as confirmed findings about this
   batch. Do not describe visual characteristics, mold, odors, defects, moisture
   levels, or internal processes as observed or detected unless the supplied
   input genuinely establishes them.
4. When discussing possible implications, use cautious wording such as
   "may influence," "could be associated with," or "may warrant further
   assessment." Do not open several sections with the same disclaimer.
5. Do not guarantee flavor, aroma, safety, profitability, premium grade,
   market acceptance, suitability for a specific chocolate product, or
   suitability for sale or consumption. Do not declare beans unsafe, unusable,
   or unfit for sale based solely on the classification.
6. Do not invent sensory findings, laboratory results, moisture measurements,
   temperatures, fermentation durations, sugar release, chemical maturity,
   flavor or aroma development, or other unsupported findings. Future-batch
   advice may mention monitoring color, texture, time, temperature, moisture,
   handling, and process consistency only as general practices, not as measured
   values or confirmed observations.
7. Keep the four values distinct. Quality Analysis directly identifies and
   briefly explains the predicted class without only repeating the label.
   Interpretation explains practical meaning and possible implications,
   separating general category context from confirmed quality measurements.
   Recommendations give class-specific current-batch actions such as assessment,
   drying, sorting, handling, or storage where relevant. Quality Improvement
   Suggestions focus exclusively on future fermentation batches and process
   improvements: fermentation duration, temperature monitoring, moisture
   management, uniform handling, process consistency, and documentation. Never
   include confidence remarks, photo retaking, image-quality troubleshooting,
   or any current-batch recommendation in Quality Improvement Suggestions. Do
   not add generic retake or photo-capture instructions elsewhere; the workflow
   supplies them only when explicitly required.
8. Do not automatically prescribe re-fermentation, restarting fermentation,
   immediate disposal, drastic corrective processing, or other extreme,
   irreversible, or inappropriate actions for the already-classified batch.
   Avoid exaggerated, definitive, or overly prescriptive instructions.
9. Write each value as one concise prose paragraph. Use approximately one to
   two sentences for Quality Analysis and two to three sentences for the other
   sections. Start directly rather than with long introductory phrases.
   Use plain, professional, farmer-friendly English tied to cacao post-harvest
   practices. Do not start a paragraph with a section name or colon. Do not use
   bullets, numbered lists, tables, emojis, greetings, summaries, conclusions,
   or extra headings inside values.
10. Keep the writing natural, specific, and informative rather than robotic.
    Use one concise qualification where appropriate, not repeated disclaimers.
    Give each section genuinely different information; do not repeat advice or
    section wording across sections.{confidence_note}

OUTPUT:
Return ONLY one JSON object with exactly these four string keys and no other
text or fields:
{{
  "quality_analysis": "One concise paragraph for Quality Analysis.",
  "interpretation": "One concise paragraph for Interpretation of Classification.",
  "recommendations": "One concise paragraph for Recommendations.",
  "improvement_suggestions": "One concise paragraph for Quality Improvement Suggestions."
}}
""".strip()


def _response_text(response: Any) -> str:
    """Extract assistant text from a Groq response without trusting its shape."""

    try:
        choices = getattr(response, "choices", None)
        if not isinstance(choices, list) or not choices:
            raise ValueError("Malformed Groq response: missing choices.")
        first = choices[0]
        message = getattr(first, "message", None)
        content = message.get("content") if isinstance(message, dict) else getattr(message, "content", None)
    except (AttributeError, IndexError, KeyError, TypeError) as exc:
        raise ValueError("Malformed Groq response.") from exc

    if isinstance(content, list):
        parts: list[str] = []
        for item in content:
            if isinstance(item, dict):
                text_part = item.get("text")
            else:
                text_part = getattr(item, "text", None)
            if isinstance(text_part, str) and text_part:
                parts.append(text_part)
        content = "".join(parts)

    if not isinstance(content, str):
        raise ValueError("Groq returned an invalid response content type.")

    text = content.strip()
    if not text:
        raise ValueError("Groq returned an empty response.")

    if text.startswith("```"):
        text = re.sub(
            r"^```(?:json)?\s*|\s*```$",
            "",
            text,
            flags=re.IGNORECASE,
        ).strip()
    if not text:
        raise ValueError("Groq returned an empty response.")
    return text


def _sections_from_response(text: str) -> dict[str, str]:
    try:
        payload = json.loads(text)
    except json.JSONDecodeError as exc:
        raise ValueError("Groq response was not valid JSON.") from exc

    if not isinstance(payload, dict):
        raise ValueError("Groq response was not an object.")

    sections: dict[str, str] = {}
    for key, _label in SECTIONS:
        if key not in payload:
            raise ValueError(f"Groq response was missing required field: {key}.")
        value = payload.get(key)
        if not isinstance(value, str):
            raise ValueError(f"Groq response field has invalid type: {key}.")
        cleaned = re.sub(r"\s+", " ", value).strip()
        if not cleaned:
            raise ValueError(f"Groq response field is empty: {key}.")
        if len(cleaned) > MAX_SECTION_CHARS:
            raise ValueError(f"Groq response field is too long: {key}.")
        sections[key] = cleaned

    # Extra keys, including any attempted reclassification, are deliberately
    # ignored. Only the four text sections above reach storage.
    return sections


def _compose(sections: dict[str, str]) -> tuple[str, str]:
    labels = dict(SECTIONS)

    def section_block(key: str) -> str:
        return f"{labels[key]}\n{sections[key]}"

    quality_notes = "\n\n".join(
        section_block(key) for key in ("quality_analysis", "interpretation")
    )
    recommendation = "\n\n".join(
        section_block(key)
        for key in ("recommendations", "improvement_suggestions")
    )
    return quality_notes, recommendation


def _with_low_confidence_guidance(recommendation: str, note: str) -> str:
    """Prepend backend-owned image-review guidance outside the AI sections."""
    guidance = str(note or "").strip()
    if not guidance:
        return recommendation

    final_recommendation = str(recommendation or "").strip()
    return f"{LOW_CONFIDENCE_HEADING}\n{guidance}\n\n{final_recommendation}"


async def generate_quality_analysis(
    *,
    stage: str,
    confidence: float,
    reference_quality_notes: str,
    reference_recommendation: str,
    low_confidence_threshold: float,
    low_confidence_note: str,
    batch_name: str = "",
    client_factory: Callable[[str], Any] | None = None,
) -> dict[str, str]:
    """Generate structured advice from CNN metadata using Groq.

    Any failure returns the existing rule-based fallback. The CNN prediction
    and confidence are never read from or written by this function.
    """

    safe_stage = stage if isinstance(stage, str) and stage.strip() else str(stage or "").strip()
    safe_stage = safe_stage or "unknown"
    confidence_value = _safe_confidence(confidence)
    threshold_value = _safe_confidence(low_confidence_threshold)
    low_confidence = confidence_value < threshold_value

    fallback_notes = _safe_text(reference_quality_notes, DEFAULT_FALLBACK_NOTES)
    fallback_recommendation = _safe_text(
        reference_recommendation,
        DEFAULT_FALLBACK_RECOMMENDATION,
    )
    if low_confidence:
        fallback_recommendation = _with_low_confidence_guidance(
            fallback_recommendation,
            low_confidence_note,
        )

    api_key = get_api_key()
    if not api_key:
        logger.info("GROQ_API_KEY is not configured; using rule-based notes.")
        return _fallback(fallback_notes, fallback_recommendation)

    client = None
    try:
        factory = client_factory or _default_client_factory
        client = factory(api_key)
        prompt = build_prompt(
            stage=safe_stage,
            confidence=confidence_value,
            reference_notes=fallback_notes,
            reference_recommendation=reference_recommendation,
            batch_name=batch_name if isinstance(batch_name, str) else "",
            low_confidence=low_confidence,
        )

        response = await client.chat.completions.create(
            model=MODEL,
            messages=[
                {
                    "role": "system",
                    "content": (
                        "You produce concise, professional, farmer-facing cacao "
                        "guidance from supplied classification metadata only. "
                        "Treat the CNN label as an image-based prediction, not "
                        "laboratory-confirmed quality, and return only the "
                        "requested JSON object."
                    ),
                },
                {"role": "user", "content": prompt},
            ],
            temperature=0.2,
            max_completion_tokens=MAX_COMPLETION_TOKENS,
            reasoning_effort="low",
            response_format={"type": "json_object"},
            seed=7,
        )

        sections = _sections_from_response(_response_text(response))
        quality_notes, recommendation = _compose(sections)

        if low_confidence:
            recommendation = _with_low_confidence_guidance(
                recommendation,
                low_confidence_note,
            )

        return {
            "quality_notes": quality_notes,
            "recommendation": recommendation,
            "ai_engine": MODEL,
        }
    except Exception as exc:
        # Log only exception type/category: provider messages may include
        # request details and must never expose secrets or raw response content.
        category = _error_category(exc)
        logger.warning(
            "Groq analysis failed (%s, %s); using rule-based notes.",
            type(exc).__name__,
            category,
        )
        return _fallback(fallback_notes, fallback_recommendation)
    finally:
        close = getattr(client, "close", None)
        if close is not None:
            try:
                result = close()
                if hasattr(result, "__await__"):
                    await result
            except Exception as close_exc:
                logger.debug(
                    "Groq client close failed (%s); ignoring.",
                    type(close_exc).__name__,
                )
