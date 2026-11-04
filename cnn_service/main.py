
"""CacaoGrade AI - CNN Inference Service.

Image processing flow:
1. Validate whether the uploaded image is a valid cut-test photo.
2. Reject invalid images.
3. Run the existing fermentation classifier for valid images.
"""

from fastapi import FastAPI, File, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware

from classifier import CLASS_LABELS, predict, status
from validator import validate_image, load_model

app = FastAPI(title="CacaoGrade AI - CNN Inference Service")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

ALLOWED_TYPES = {"image/jpeg", "image/jpg", "image/png"}
MAX_BYTES = 10 * 1024 * 1024


@app.get("/health")
def health():
    """Check the readiness of both CNN models."""

    # Existing fermentation classifier
    info = status()

    # Separate cut-test validator
    validator_ready = False
    validator_error = None

    try:
        load_model()
        validator_ready = True
    except Exception as exc:
        validator_error = str(exc)

    return {
        "status": (
            "success"
            if info["ready"] and validator_ready
            else "error"
        ),
        "service": "cnn-inference",
        **info,
        "validator": {
            "ready": validator_ready,
            "model_file": "cut_test_validator.onnx",
            "classes": [
                "invalid_image",
                "valid_cut_test",
            ],
            "detail": (
                "Cut-test validator loaded successfully."
                if validator_ready
                else validator_error
            ),
        },
    }


@app.post("/predict")
async def predict_image(file: UploadFile = File(...)):
    """Validate an image before running fermentation classification."""

    # Check image format
    if file.content_type not in ALLOWED_TYPES:
        raise HTTPException(
            status_code=400,
            detail="Only JPG and PNG images are allowed.",
        )

    # Read uploaded image
    image_bytes = await file.read()

    if not image_bytes:
        raise HTTPException(
            status_code=400,
            detail="The uploaded image is empty.",
        )

    # Check image size
    if len(image_bytes) > MAX_BYTES:
        raise HTTPException(
            status_code=400,
            detail="Image size must not exceed 10MB.",
        )

    # STAGE 1: Cut-test image validation
    try:
        validation = validate_image(image_bytes)

    except Exception as exc:
        raise HTTPException(
            status_code=422,
            detail=f"Could not validate the uploaded image: {exc}",
        ) from exc

    # Reject invalid images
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

    # STAGE 2: Existing fermentation classification
    try:
        result = predict(image_bytes)

    except Exception as exc:
        raise HTTPException(
            status_code=422,
            detail=f"Could not classify the fermentation stage: {exc}",
        ) from exc

    # Return combined result
    return {
        "status": "success",
        "filename": file.filename,
        "validation": validation,
        "classes": CLASS_LABELS,
        **result,
    }
