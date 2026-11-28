
"""Binary cut-test image validator for CacaoGrade AI."""

import io
from pathlib import Path

import numpy as np
import onnxruntime as ort
from PIL import Image


MODEL_PATH = Path(__file__).resolve().parent / "model" / "cut_test_validator_candidate.onnx"

IMAGE_SIZE = 224
CLASS_NAMES = ["invalid_image", "valid_cut_test"]

# Same ImageNet normalization used during validator training.
MEAN = np.array([0.485, 0.456, 0.406], dtype=np.float32)
STD = np.array([0.229, 0.224, 0.225], dtype=np.float32)

_model = None

def load_model():
    """Load the validator ONNX model once."""
    global _model

    if _model is None:
        if not MODEL_PATH.exists():
            raise FileNotFoundError(
                f"Validator model not found: {MODEL_PATH}"
            )

        session_options = ort.SessionOptions()
        session_options.intra_op_num_threads = 1
        session_options.inter_op_num_threads = 1
        session_options.execution_mode = ort.ExecutionMode.ORT_SEQUENTIAL

        _model = ort.InferenceSession(
            str(MODEL_PATH),
            sess_options=session_options,
            providers=["CPUExecutionProvider"],
        )

        input_shape = _model.get_inputs()[0].shape

        if len(input_shape) != 4 or input_shape[1:] != [3, 224, 224]:
            raise ValueError(
                f"Unexpected validator input shape: {input_shape}"
            )

        if len(_model.get_outputs()) != 1:
            raise ValueError("Unexpected validator output configuration.")

    return _model

def preprocess_image(image_bytes: bytes) -> np.ndarray:
    """Prepare an uploaded image using the training normalization."""
    with Image.open(io.BytesIO(image_bytes)) as image:
        image = image.convert("RGB")
        image = image.resize((IMAGE_SIZE, IMAGE_SIZE))

        pixels = np.asarray(image, dtype=np.float32) / 255.0

    pixels = (pixels - MEAN) / STD

    # HWC -> CHW, then add batch dimension.
    pixels = np.transpose(pixels, (2, 0, 1))
    return np.expand_dims(pixels, axis=0).astype(np.float32)


def validate_image(image_bytes: bytes) -> dict:
    """Classify an uploaded image as valid or invalid cut-test input."""
    if not image_bytes:
        raise ValueError("The uploaded image is empty.")

    model = load_model()
    image_tensor = preprocess_image(image_bytes)

    input_name = model.get_inputs()[0].name
    scores = model.run(None, {input_name: image_tensor})[0][0]

    scores = np.asarray(scores, dtype=np.float64).reshape(-1)

    if len(scores) != len(CLASS_NAMES):
        raise ValueError(
            f"Expected {len(CLASS_NAMES)} output scores, got {len(scores)}."
        )

    # Convert logits to probabilities.
    scores -= np.max(scores)
    probabilities = np.exp(scores)
    probabilities /= probabilities.sum()

    index = int(np.argmax(probabilities))
    predicted_class = CLASS_NAMES[index]

    return {
        "valid": predicted_class == "valid_cut_test",
        "predicted_class": predicted_class,
        "confidence": round(float(probabilities[index]), 4),
        "engine": "onnx",
        "model_file": MODEL_PATH.name,
    }
