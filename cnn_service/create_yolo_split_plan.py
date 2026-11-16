from pathlib import Path
from collections import defaultdict, Counter
import csv
import hashlib
import random

ROOT = Path("yolo_prepared_v1")
OUT = Path("yolo_split_plan")
SEED = 42

random.seed(SEED)
OUT.mkdir(exist_ok=True)

with open(ROOT / "manifest.csv", newline="", encoding="utf-8") as f:
    rows = list(csv.DictReader(f))

# Identify exact duplicates by file hash.
hash_groups = defaultdict(list)

for row in rows:
    path = Path(row["prepared_file"])
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    hash_groups[digest].append(row)

# Keep one representative from each duplicate group.
unique_rows = []
excluded = []

for digest, group in hash_groups.items():
    group = sorted(group, key=lambda r: r["prepared_file"])
    unique_rows.append(group[0])

    for duplicate in group[1:]:
        excluded.append(duplicate)

# Group related MPO images and exact duplicate groups.
groups = defaultdict(list)

for row in unique_rows:
    source = row["source"].replace("\\", "/")
    filename = Path(source).name

    if "cut__cocoa_cuttest_batch01" in filename:
        group_id = "MPO_BATCH_01"
    elif "cut__cocoa_cuttest_batch02" in filename:
        group_id = "MPO_BATCH_02"
    else:
        path = Path(row["prepared_file"])
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        group_id = "IMAGE_" + digest

    groups[group_id].append(row)

# Assign whole groups to approximate 70/15/15 proportions.
items = list(groups.items())
random.shuffle(items)
items.sort(key=lambda item: len(item[1]), reverse=True)

targets = {
    "train": len(unique_rows) * 0.70,
    "valid": len(unique_rows) * 0.15,
    "test": len(unique_rows) * 0.15,
}

assigned = {"train": [], "valid": [], "test": []}
counts = Counter()

for group_id, group_rows in items:
    split = min(
        targets,
        key=lambda name: counts[name] / targets[name]
    )
    assigned[split].extend(group_rows)
    counts[split] += len(group_rows)

# Save split manifest.
with open(OUT / "split_manifest.csv", "w", newline="", encoding="utf-8") as f:
    writer = csv.writer(f)
    writer.writerow(["split", "category", "source", "prepared_file", "group_id"])

    for split, split_rows in assigned.items():
        for row in split_rows:
            source = row["source"].replace("\\", "/")
            filename = Path(source).name

            if "cut__cocoa_cuttest_batch01" in filename:
                group_id = "MPO_BATCH_01"
            elif "cut__cocoa_cuttest_batch02" in filename:
                group_id = "MPO_BATCH_02"
            else:
                digest = hashlib.sha256(
                    Path(row["prepared_file"]).read_bytes()
                ).hexdigest()
                group_id = "IMAGE_" + digest

            writer.writerow([
                split, row["category"], row["source"],
                row["prepared_file"], group_id
            ])

with open(OUT / "excluded_duplicates.csv", "w", newline="", encoding="utf-8") as f:
    writer = csv.DictWriter(f, fieldnames=rows[0].keys())
    writer.writeheader()
    writer.writerows(excluded)

print("===== YOLO SPLIT PLAN =====")
print("Unique images:", len(unique_rows))
print("Excluded duplicate copies:", len(excluded))

for split, split_rows in assigned.items():
    positive = sum(r["category"] == "positive" for r in split_rows)
    negative = sum(r["category"] == "negative" for r in split_rows)
    print(f"{split.upper()}: {len(split_rows)} total | {positive} positive | {negative} negative")

print("\nMPO batch assignments:")
with open(OUT / "split_manifest.csv", newline="", encoding="utf-8") as f:
    for row in csv.DictReader(f):
        if row["group_id"].startswith("MPO_BATCH"):
            print(row["group_id"], "=>", row["split"])

print("\nSaved:", OUT.resolve())
print("No source images were moved or deleted.")
