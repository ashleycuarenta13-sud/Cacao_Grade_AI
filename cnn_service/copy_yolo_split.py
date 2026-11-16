from pathlib import Path
import csv
import shutil

manifest = Path("yolo_split_plan/split_manifest.csv")
root = Path("yolo_dataset")

if not manifest.exists():
    raise SystemExit("Split manifest not found.")

for split in ["train", "valid", "test"]:
    image_dir = root / "images" / split
    label_dir = root / "labels" / split

    image_dir.mkdir(parents=True, exist_ok=True)
    label_dir.mkdir(parents=True, exist_ok=True)

    if any(image_dir.iterdir()) or any(label_dir.iterdir()):
        raise SystemExit(
            f"STOP: {split} destination is not empty. No copying performed."
        )

with open(manifest, newline="", encoding="utf-8") as f:
    rows = list(csv.DictReader(f))

copied = {"train": 0, "valid": 0, "test": 0}
errors = []

for row in rows:
    split = row["split"]
    source = Path(row["prepared_file"])
    destination = root / "images" / split / source.name

    try:
        if not source.exists():
            raise FileNotFoundError(source)

        shutil.copy2(source, destination)
        copied[split] += 1

    except Exception as error:
        errors.append((str(source), str(error)))

print("===== YOLO IMAGE COPY SUMMARY =====")
for split in ["train", "valid", "test"]:
    print(f"{split.upper()}: {copied[split]} images")

print("Total copied:", sum(copied.values()))
print("Errors:", len(errors))

if errors:
    for source, error in errors:
        print("ERROR:", source, error)

print("\nOriginal prepared images were not moved or deleted.")
