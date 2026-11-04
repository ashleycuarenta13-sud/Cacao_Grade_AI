
from pathlib import Path

from validator import validate_image


BASE_DIR = Path(__file__).resolve().parent
DATASET_DIR = BASE_DIR / "validator_dataset" / "test"

TEST_CLASSES = ["invalid_image", "valid_cut_test"]


def main():
    total = 0
    correct = 0

    for class_name in TEST_CLASSES:
        folder = DATASET_DIR / class_name

        if not folder.exists():
            print(f"Missing folder: {folder}")
            continue

        images = sorted(
            path for path in folder.iterdir()
            if path.suffix.lower() in {".jpg", ".jpeg", ".png"}
        )

        print(f"\nTesting {class_name}: {len(images)} images")

        for image_path in images:
            try:
                result = validate_image(image_path.read_bytes())

                predicted = result["predicted_class"]
                confidence = result["confidence"]
                is_correct = predicted == class_name

                total += 1
                correct += int(is_correct)

                status = "PASS" if is_correct else "WRONG"

                print(
                    f"{status} | {image_path.name} | "
                    f"Predicted: {predicted} | "
                    f"Confidence: {confidence:.2%}"
                )

            except Exception as exc:
                print(f"ERROR | {image_path.name} | {exc}")

    print("\n========== TEST SUMMARY ==========")
    print(f"Total tested: {total}")
    print(f"Correct: {correct}")
    print(f"Incorrect: {total - correct}")

    if total:
        print(f"Accuracy: {(correct / total) * 100:.2f}%")


if __name__ == "__main__":
    main()
