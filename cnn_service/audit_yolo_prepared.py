from pathlib import Path
from collections import Counter, defaultdict
from PIL import Image
import csv
import hashlib

root = Path("yolo_prepared_v1")
manifest = root / "manifest.csv"

if not manifest.exists():
    raise SystemExit("Manifest missing. Stop.")

with open(manifest, newline="", encoding="utf-8") as f:
    rows = list(csv.DictReader(f))

positive_classes = Counter()
negative_classes = Counter()
hash_groups = defaultdict(list)
invalid = []

for row in rows:
    category = row["category"]
    source = Path(row["source"])
    prepared = Path(row["prepared_file"])

    if category == "positive":
        positive_classes[source.parent.name] += 1
    elif category == "negative":
        negative_classes[source.parent.name] += 1

    if not prepared.exists():
        invalid.append(str(prepared))
        continue

    try:
        with Image.open(prepared) as img:
            img.verify()

        digest = hashlib.sha256(prepared.read_bytes()).hexdigest()
        hash_groups[digest].append(str(prepared))
    except Exception:
        invalid.append(str(prepared))

duplicates = [group for group in hash_groups.values() if len(group) > 1]

print("===== POSITIVE SOURCE CLASSES =====")
for name, count in sorted(positive_classes.items()):
    print(f"{name}: {count}")

print("\n===== NEGATIVE SOURCE CATEGORIES =====")
for name, count in sorted(negative_classes.items()):
    print(f"{name}: {count}")

print("\n===== INTEGRITY =====")
print("Manifest rows:", len(rows))
print("Missing or invalid images:", len(invalid))
print("Exact duplicate groups:", len(duplicates))

print("\n===== MPO SOURCE FILES =====")
for row in rows:
    if row["source"].lower().endswith(".jpg") and "cut__cocoa_cuttest_batch" in row["source"]:
        print(row["source"], "=>", row["prepared_file"])
