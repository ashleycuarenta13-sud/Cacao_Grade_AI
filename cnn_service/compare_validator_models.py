
from pathlib import Path
import io

import numpy as np
import onnxruntime as ort
from PIL import Image


BASE = Path(__file__).resolve().parent

IMAGE_DIR = BASE / "additional_negative_images"

MODELS = {
    "ORIGINAL": BASE / "model" / "cut_test_validator.onnx",
    "CANDIDATE": BASE / "model" / "cut_test_validator_candidate.onnx",
}

IMAGE_SIZE = 224
CLASS_NAMES = ["invalid_image", "valid_cut_test"]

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

    index = int(np.argmax(probabilities))

    return CLASS_NAMES[index], float(probabilities[index])


def main():
    print("==========================================")
    print("ORIGINAL vs CANDIDATE VALIDATOR")
    print("==========================================")

    if not IMAGE_DIR.is_dir():
        raise FileNotFoundError(f"Dataset not found: {IMAGE_DIR}")

    sessions = {}

    for name, model_path in MODELS.items():
        if not model_path.is_file():
            raise FileNotFoundError(f"Model not found: {model_path}")

        sessions[name] = ort.InferenceSession(
            str(model_path),
            providers=["CPUExecutionProvider"]
        )

        print(f"{name} loaded: {model_path.name}")

    categories = sorted(
        folder for folder in IMAGE_DIR.iterdir()
        if folder.is_dir()
    )

    totals = {
        name: {"tested": 0, "rejected": 0, "accepted": 0, "errors": 0}
        for name in MODELS
    }

    category_results = {}
    misclassified = {name: [] for name in MODELS}

    for category in categories:
        images = sorted(
            path for path in category.rglob("*")
            if path.is_file() and path.suffix.lower() in EXTENSIONS
        )

        category_results[category.name] = {
            name: {"tested": 0, "rejected": 0, "accepted": 0}
            for name in MODELS
        }

        print(f"\nTesting {category.name}: {len(images)} images")

        for image_path in images:
            for model_name, session in sessions.items():
                try:
                    predicted, confidence = predict(session, image_path)

                    totals[model_name]["tested"] += 1
                    category_results[category.name][model_name]["tested"] += 1

                    if predicted == "invalid_image":
                        totals[model_name]["rejected"] += 1
                        category_results[category.name][model_name]["rejected"] += 1
                    else:
                        totals[model_name]["accepted"] += 1
                        category_results[category.name][model_name]["accepted"] += 1

                        misclassified[model_name].append(
                            (category.name, image_path.name, confidence)
                        )

                except Exception as exc:
                    totals[model_name]["errors"] += 1
                    print(f"ERROR | {model_name} | {image_path.name} | {exc}")

    print("\n========== CATEGORY COMPARISON ==========")

    for category, results in category_results.items():
        print(f"\n{category}")

        for model_name, result in results.items():
            tested = result["tested"]
            rate = (result["rejected"] / tested * 100) if tested else 0

            print(
                f"  {model_name}: "
                f"Rejected {result['rejected']}/{tested} "
                f"({rate:.2f}%) | "
                f"Accepted {result['accepted']}"
            )

    print("\n========== OVERALL COMPARISON ==========")

    for model_name, result in totals.items():
        tested = result["tested"]
        rate = (result["rejected"] / tested * 100) if tested else 0

        print(f"\n{model_name}")
        print(f"  Tested: {tested}")
        print(f"  Correctly rejected: {result['rejected']}")
        print(f"  Incorrectly accepted: {result['accepted']}")
        print(f"  Errors: {result['errors']}")
        print(f"  Rejection rate: {rate:.2f}%")

    print("\n========== MISCLASSIFIED IMAGES ==========")

    for model_name, items in misclassified.items():
        print(f"\n{model_name}: {len(items)}")

        for category, filename, confidence in items:
            print(
                f"  {category} | {filename} | "
                f"valid_cut_test | {confidence:.4f}"
            )

    print("\n========== COMPARISON SUMMARY ==========")

    original = totals["ORIGINAL"]
    candidate = totals["CANDIDATE"]

    print(
        "Original rejection rate:",
        f"{original['rejected'] / original['tested'] * 100:.2f}%"
        if original["tested"] else "N/A"
    )

    print(
        "Candidate rejection rate:",
        f"{candidate['rejected'] / candidate['tested'] * 100:.2f}%"
        if candidate["tested"] else "N/A"
    )

    print(
        "Change in correctly rejected images:",
        candidate["rejected"] - original["rejected"]
    )

    print("\nEvaluation completed.")


if __name__ == "__main__":
    main()
