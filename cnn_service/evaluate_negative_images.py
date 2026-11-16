
from pathlib import Path
from collections import defaultdict

from validator import validate_image

BASE_DIR = Path(__file__).resolve().parent
NEGATIVE_DIR = BASE_DIR / "additional_negative_images"

SUPPORTED_EXTENSIONS = {
    ".jpg", ".jpeg", ".png", ".bmp", ".webp"
}

results = defaultdict(lambda: {
    "total": 0,
    "rejected": 0,
    "accepted": 0,
    "errors": 0
})

misclassified = []

def main():
    if not NEGATIVE_DIR.is_dir():
        raise FileNotFoundError(NEGATIVE_DIR)

    for category_dir in sorted(NEGATIVE_DIR.iterdir()):
        if not category_dir.is_dir():
            continue

        images = sorted(
            p for p in category_dir.iterdir()
            if p.is_file()
            and p.suffix.lower() in SUPPORTED_EXTENSIONS
        )

        print(f"\nTesting {category_dir.name}: {len(images)} images")

        for image_path in images:
            try:
                result = validate_image(image_path.read_bytes())

                predicted = result["predicted_class"]
                confidence = result["confidence"]

                results[category_dir.name]["total"] += 1

                if predicted == "invalid_image":
                    results[category_dir.name]["rejected"] += 1
                else:
                    results[category_dir.name]["accepted"] += 1

                    misclassified.append({
                        "category": category_dir.name,
                        "file": image_path.name,
                        "prediction": predicted,
                        "confidence": confidence
                    })

            except Exception as exc:
                results[category_dir.name]["errors"] += 1
                print(f"ERROR: {image_path.name}: {exc}")

    total = 0
    rejected = 0
    accepted = 0
    errors = 0

    print("\n========== NEGATIVE IMAGE EVALUATION ==========")

    for category, data in sorted(results.items()):
        total += data["total"]
        rejected += data["rejected"]
        accepted += data["accepted"]
        errors += data["errors"]

        rate = (
            data["rejected"] / data["total"] * 100
            if data["total"] else 0
        )

        print(f"\n{category}")
        print(f"  Tested: {data['total']}")
        print(f"  Rejected correctly: {data['rejected']}")
        print(f"  Accepted incorrectly: {data['accepted']}")
        print(f"  Errors: {data['errors']}")
        print(f"  Rejection rate: {rate:.2f}%")

    rate = rejected / total * 100 if total else 0

    print("\n========== OVERALL RESULTS ==========")
    print(f"Total tested: {total}")
    print(f"Correctly rejected: {rejected}")
    print(f"Incorrectly accepted: {accepted}")
    print(f"Errors: {errors}")
    print(f"Overall rejection rate: {rate:.2f}%")

    print("\n========== MISCLASSIFIED IMAGES ==========")

    for item in misclassified:
        print(
            f"{item['category']} | {item['file']} | "
            f"{item['prediction']} | {item['confidence']:.4f}"
        )


if __name__ == "__main__":
    main()
