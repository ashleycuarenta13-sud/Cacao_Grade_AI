
from pathlib import Path

import numpy as np
import onnxruntime as ort
from PIL import Image


BASE = Path(__file__).resolve().parent
DATASET = BASE / "validator_dataset"

MODELS = {
    "ORIGINAL": BASE / "model" / "cut_test_validator.onnx",
    "CANDIDATE": BASE / "model" / "cut_test_validator_candidate.onnx",
}

SPLITS = ["valid", "test"]
IMAGE_SIZE = 224
MEAN = np.array([0.485, 0.456, 0.406], dtype=np.float32)
STD = np.array([0.229, 0.224, 0.225], dtype=np.float32)

EXTENSIONS = {".jpg", ".jpeg", ".png", ".bmp", ".webp"}


def preprocess(image_path):
    with Image.open(image_path) as image:
        image = image.convert("RGB")
        image = image.resize((IMAGE_SIZE, IMAGE_SIZE))
        pixels = np.asarray(image, dtype=np.float32) / 255.0

    pixels = (pixels - MEAN) / STD
    pixels = np.transpose(pixels, (2, 0, 1))

    return np.expand_dims(pixels, axis=0).astype(np.float32)


def predict(session, image_path):
    tensor = preprocess(image_path)
    input_name = session.get_inputs()[0].name

    scores = session.run(None, {input_name: tensor})[0][0]
    scores = np.asarray(scores, dtype=np.float64).reshape(-1)

    scores -= np.max(scores)
    probabilities = np.exp(scores)
    probabilities /= probabilities.sum()

    # Class order: invalid_image, valid_cut_test
    valid_index = 1

    return (
        "valid_cut_test" if int(np.argmax(probabilities)) == valid_index
        else "invalid_image",
        float(probabilities[valid_index])
    )


def main():
    sessions = {}

    print("==========================================")
    print("GENUINE CACAO CUT-TEST IMAGE EVALUATION")
    print("==========================================")

    for name, model_path in MODELS.items():
        if not model_path.is_file():
            raise FileNotFoundError(f"Missing model: {model_path}")

        sessions[name] = ort.InferenceSession(
            str(model_path),
            providers=["CPUExecutionProvider"]
        )

        print(f"{name} loaded: {model_path.name}")

    results = {
        split: {
            name: {"tested": 0, "accepted": 0, "rejected": 0, "errors": 0}
            for name in MODELS
        }
        for split in SPLITS
    }

    for split in SPLITS:
        folder = DATASET / split / "valid_cut_test"

        if not folder.is_dir():
            print(f"\nMissing folder: {folder}")
            continue

        images = sorted(
            p for p in folder.rglob("*")
            if p.is_file() and p.suffix.lower() in EXTENSIONS
        )

        print(f"\nTesting {split}: {len(images)} genuine images")

        for image_path in images:
            for model_name, session in sessions.items():
                try:
                    predicted, confidence = predict(session, image_path)

                    item = results[split][model_name]
                    item["tested"] += 1

                    if predicted == "valid_cut_test":
                        item["accepted"] += 1
                        status = "ACCEPTED"
                    else:
                        item["rejected"] += 1
                        status = "FALSE REJECTION"

                    print(
                        f"{model_name} | {image_path.name} | "
                        f"{status} | valid confidence: {confidence:.4f}"
                    )

                except Exception as exc:
                    results[split][model_name]["errors"] += 1
                    print(f"ERROR | {model_name} | {image_path.name} | {exc}")

    print("\n========== SUMMARY ==========")

    for split in SPLITS:
        print(f"\n{split.upper()}")

        for model_name, item in results[split].items():
            tested = item["tested"]
            rate = item["accepted"] / tested * 100 if tested else 0

            print(
                f"{model_name}: "
                f"Accepted {item['accepted']}/{tested} ({rate:.2f}%) | "
                f"False rejections: {item['rejected']} | "
                f"Errors: {item['errors']}"
            )

    print("\nEvaluation completed.")


if __name__ == "__main__":
    main()
