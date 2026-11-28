from pathlib import Path
import numpy as np
import onnxruntime as ort
from PIL import Image

ROOT = Path(__file__).resolve().parent
MODEL_DIR = ROOT / "model"
TEST_DIR = ROOT / "dataset" / "test"

MODELS = {
    "PRODUCTION": MODEL_DIR / "cacao_model.onnx",
    "CANDIDATE_20EPOCHS": MODEL_DIR / "cacao_model_20epochs_candidate.onnx",
}

CLASSES = [
    "unfermented",
    "partially_fermented",
    "well_fermented",
    "over_fermented",
]

IMAGE_SIZE = 224


def evaluate(model_path):
    session = ort.InferenceSession(
        str(model_path),
        providers=["CPUExecutionProvider"],
    )

    input_name = session.get_inputs()[0].name
    matrix = np.zeros((len(CLASSES), len(CLASSES)), dtype=int)
    total = 0
    errors = []

    for true_idx, label in enumerate(CLASSES):
        folder = TEST_DIR / label

        if not folder.is_dir():
            raise FileNotFoundError(f"Missing class folder: {folder}")

        for path in sorted(folder.iterdir()):
            if path.suffix.lower() not in (".jpg", ".jpeg", ".png"):
                continue

            try:
                with Image.open(path) as source:
                    image = source.convert("RGB").resize(
                        (IMAGE_SIZE, IMAGE_SIZE)
                    )

                pixels = np.asarray(image, dtype=np.float32) / 255.0
                batch = np.expand_dims(pixels, axis=0).astype(np.float32)

                scores = session.run(None, {input_name: batch})[0]
                pred_idx = int(np.argmax(scores.reshape(-1)))

                matrix[true_idx, pred_idx] += 1
                total += 1

            except Exception as exc:
                errors.append(f"{path.name}: {exc}")

    correct = int(np.trace(matrix))
    recalls = []

    print(f"\n{'=' * 65}")
    print(f"MODEL: {model_path.name}")
    print(f"Images evaluated: {total}")
    print(f"Accuracy: {correct}/{total} = {correct / total:.2%}" if total else "No images")

    print("\nConfusion matrix (rows=actual, columns=predicted):")
    print("Actual \\ Predicted | " + " | ".join(CLASSES))

    for i, label in enumerate(CLASSES):
        print(f"{label:20} | " + " | ".join(str(v) for v in matrix[i]))

    print("\nPer-class recall:")

    for i, label in enumerate(CLASSES):
        support = int(matrix[i].sum())
        recall = float(matrix[i, i] / support) if support else 0.0
        recalls.append(recall)
        print(f"{label}: {recall:.2%} ({matrix[i, i]}/{support})")

    macro_recall = float(np.mean(recalls)) if recalls else 0.0
    print(f"\nMacro Recall: {macro_recall:.2%}")

    if errors:
        print(f"\nErrors: {len(errors)}")
        for error in errors[:10]:
            print("-", error)

    return {
        "accuracy": correct / total if total else 0.0,
        "macro_recall": macro_recall,
        "matrix": matrix,
        "total": total,
    }


if __name__ == "__main__":
    results = {}

    for name, path in MODELS.items():
        if not path.exists():
            raise FileNotFoundError(f"Model not found: {path}")

        results[name] = evaluate(path)

    print("\n\n" + "=" * 65)
    print("FINAL COMPARISON")
    print("=" * 65)

    for name, result in results.items():
        print(
            f"{name}: Accuracy={result['accuracy']:.2%} | "
            f"Macro Recall={result['macro_recall']:.2%}"
        )

    print("\nAccuracy difference (candidate - production):")
    difference = (
        results["CANDIDATE_20EPOCHS"]["accuracy"]
        - results["PRODUCTION"]["accuracy"]
    )
    print(f"{difference:+.2%}")
