"""CacaoGrade AI - CNN Inference Service.

Image processing flow:
1. Validate whether the uploaded image is a valid cut-test photo.
2. Reject invalid images.
3. Classify the fermentation stage using the intended CNN model.
"""

import os

from fastapi import FastAPI, File, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from classifier import CLASS_LABELS, predict, status
from validator import MODEL_PATH, load_model, validate_image

app = FastAPI(title="CacaoGrade AI - CNN Inference Service")


def _cors_origins() -> list[str]:
    """Return trusted CORS origins from env.

    Configure with CACAO_CNN_CORS_ORIGINS as a comma-separated list of origins,
    e.g. "https://app.example.com,https://admin.example.com". When unset or empty,
    no browser cross-origin access is allowed by default. Use "*" only for explicit
    local development and never with credentials.
    """
    raw = os.getenv("CACAO_CNN_CORS_ORIGINS", "").strip()
    if not raw:
        return []
    origins = [origin.strip() for origin in raw.split(",") if origin.strip()]
    # Deduplicate while preserving order.
    seen = set()
    deduped = []
    for origin in origins:
        if origin not in seen:
            seen.add(origin)
            deduped.append(origin)
    return deduped


_CORS_ORIGINS = _cors_origins()
_CORS_ALLOW_CREDENTIALS = "*" not in _CORS_ORIGINS and bool(_CORS_ORIGINS)

app.add_middleware(
    CORSMiddleware,
    allow_origins=_CORS_ORIGINS,
    allow_credentials=_CORS_ALLOW_CREDENTIALS,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "Accept", "Origin"],
)

ALLOWED_TYPES = {"image/jpeg", "image/jpg", "image/png"}
MAX_BYTES = 10 * 1024 * 1024


@app.get("/health")
def health():
    """Check readiness of the classifier and image validator.

    Production CNN readiness requires the intended CNN engine. Heuristic fallback,
    when explicitly enabled for non-production scenarios, is reported as degraded and
    never reported as production CNN ready.
    """

    info = status()

    validator_ready = False
    validator_error = None

    try:
        load_model()
        validator_ready = True
    except Exception as exc:
        validator_error = str(exc)

    engine = info.get("engine")
    cnn_ready = engine == "cnn"
    fallback_active = engine == "heuristic" and bool(
        info.get("heuristic_fallback_allowed")
    )

    if cnn_ready and validator_ready:
        overall_status = "success"
        http_status = 200
    elif fallback_active and validator_ready:
        overall_status = "degraded_fallback"
        http_status = 200
    else:
        overall_status = "error"
        http_status = 503

    payload = {
        "status": overall_status,
        "service": "cacao-grade-inference",
        **info,
        "cnn_ready": cnn_ready,
        "validator_ready": validator_ready,
        "fallback_active": fallback_active,
        "production_ready": cnn_ready and validator_ready,
        "validator": {
            "ready": validator_ready,
            "model_file": MODEL_PATH.name,
            "classes": ["invalid_image", "valid_cut_test"],
            "detail": (
                "Cut-test validator loaded successfully."
                if validator_ready
                else validator_error
            ),
        },
    }
    return JSONResponse(status_code=http_status, content=payload)


@app.post("/predict")
async def predict_image(file: UploadFile = File(...)):
    """Validate an uploaded cut-test image and classify its fermentation stage."""

    if file.content_type not in ALLOWED_TYPES:
        raise HTTPException(
            status_code=400,
            detail="Only JPG and PNG images are allowed.",
        )

    image_bytes = await file.read()

    if not image_bytes:
        raise HTTPException(
            status_code=400,
            detail="The uploaded image is empty.",
        )

    if len(image_bytes) > MAX_BYTES:
        raise HTTPException(
            status_code=400,
            detail="Image size must not exceed 10MB.",
        )

    # STAGE 1: Image validation
    try:
        validation = validate_image(image_bytes)
    except Exception as exc:
        raise HTTPException(
            status_code=422,
            detail=f"Could not validate the uploaded image: {exc}",
        ) from exc

    # Reject invalid images before classification
    if not validation["valid"]:
        raise HTTPException(
            status_code=422,
            detail={
                "message": (
                    "Invalid cut-test image. Please upload a clear "
                    "photo showing cut-open cacao beans."
                ),
                "validation": validation,
            },
        )

    # STAGE 2: Fermentation-stage classification
    try:
        result = predict(image_bytes)
    except RuntimeError as exc:
        raise HTTPException(
            status_code=503,
            detail=f"CNN classifier unavailable: {exc}",
        ) from exc
    except Exception as exc:
        raise HTTPException(
            status_code=422,
            detail=f"Could not classify the fermentation stage: {exc}",
        ) from exc

    return {
        "status": "success",
        "filename": file.filename,
        "validation": validation,
        "classes": CLASS_LABELS,
        **result,
    }