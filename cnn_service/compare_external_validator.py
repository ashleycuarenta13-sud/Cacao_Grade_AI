
from pathlib import Path
import numpy as np
import onnxruntime as ort
from PIL import Image

BASE_DIR = Path(__file__).resolve().parent
DATASET_DIR = BASE_DIR / "external_validation"
MODEL_DIR = BASE_DIR / "model"

MODEL_PATHS = {
    "ORIGINAL": MODEL_DIR / "cut_test_validator.onnx",
    "CANDIDATE": MODEL_DIR / "cut_test_validator_candidate.onnx",
}

CLASS_NAMES = ["invalid_image", "valid_cut_test"]
IMAGE_SIZE = (224, 224)

def load_model(model_path):
    if not model_path.exists():
        raise FileNotFoundError(f"Model not found: {model_path}")

    return ort.InferenceSession(
        str(model_path),
        providers=["CPUExecutionProvider"]
    )

def preprocess_image(image_path):
    image = Image.open(image_path).convert("RGB")
    image = image.resize(IMAGE_SIZE)

    array = np.asarray(image, dtype=np.float32) / 255.0

    mean = np.array([0.485, 0.456, 0.406], dtype=np.float32)
    std = np.array([0.229, 0.224, 0.225], dtype=np.float32)

    array = (array - mean) / std
    array = np.transpose(array, (2, 0, 1))
    array = np.expand_dims(array, axis=0)

    return array.astype(np.float32)

def predict(session, image_path):
    input_name = session.get_inputs()[0].name
    image = preprocess_image(image_path)

    output = session.run(None, {input_name: image})[0]
    output = np.asarray(output).reshape(-1)

    # Convert logits to probabilities when necessary.
    if (
        np.any(output < 0)
        or np.any(output > 1)
        or not np.isclose(np.sum(output), 1.0, atol=1e-3)
    ):
        exp_output = np.exp(output - np.max(output))
        output = exp_output / np.sum(exp_output)

    predicted_index = int(np.argmax(output))
    confidence = float(output[predicted_index])

    return CLASS_NAMES[predicted_index], confidence

def main():
    sessions = {
        name: load_model(path)
        for name, path in MODEL_PATHS.items()
    }

    categories = {
        "valid_cut_test": "valid_cut_test",
        "invalid_image": "invalid_image",
    }

    results = {
        model: {
            category: {"correct": 0, "incorrect": 0, "errors": 0}
            for category in categories
        }
        for model in sessions
    }

    print("=" * 60)
    print("EXTERNAL VALIDATION: ORIGINAL vs CANDIDATE")
    print("=" * 60)

    for folder_name, expected_class in categories.items():
        folder = DATASET_DIR / folder_name

        if not folder.exists():
            print(f"\nMissing folder: {folder}")
            continue

        images = [
            p for p in folder.rglob("*")
            if p.is_file() and p.suffix.lower() in
            {".jpg", ".jpeg", ".png", ".bmp", ".webp"}
        ]

        print(f"\n{folder_name}: {len(images)} images")

        for image_path in images:
            for model_name, session in sessions.items():
                try:
                    predicted, confidence = predict(session, image_path)

                    correct = predicted == expected_class
                    key = "correct" if correct else "incorrect"
                    results[model_name][folder_name][key] += 1

                    status = "CORRECT" if correct else "WRONG"

                    print(
                        f"{model_name:9} | {image_path.name:25} | "
                        f"{predicted:15} | {confidence:.4f} | {status}"
                    )

                except Exception as error:
                    results[model_name][folder_name]["errors"] += 1
                    print(
                        f"{model_name:9} | {image_path.name:25} | "
                        f"ERROR: {error}"
                    )

    print("\n" + "=" * 60)
    print("FINAL SUMMARY")
    print("=" * 60)

    for model_name in sessions:
        print(f"\n{model_name}")

        total_correct = 0
        total_images = 0

        for category in categories:
            stats = results[model_name][category]
            total = stats["correct"] + stats["incorrect"]

            total_correct += stats["correct"]
            total_images += total

            accuracy = (
                stats["correct"] / total * 100
                if total else 0
            )

            print(
                f"{category}: "
                f"{stats['correct']}/{total} correct "
                f"({accuracy:.2f}%) | "
                f"Errors: {stats['errors']}"
            )

        overall = (
            total_correct / total_images * 100
            if total_images else 0
        )

        print(
            f"Overall: {total_correct}/{total_images} "
            f"({overall:.2f}%)"
        )

if __name__ == "__main__":
    main()
