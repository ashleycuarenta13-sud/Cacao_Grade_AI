import os
import hashlib
from collections import defaultdict

ROOT = r"cnn_service\dataset"
SPLITS = ["train", "valid"]
CLASSES = [
    "unfermented",
    "partially_fermented",
    "well_fermented",
    "over_fermented"
]

hash_groups = defaultdict(list)
extensions = {".jpg", ".jpeg", ".png", ".bmp", ".webp"}

print("=" * 65)
print("TRAINING AND VALIDATION DATASET AUDIT")
print("=" * 65)

for split in SPLITS:
    print(f"\n{split.upper()}")

    split_path = os.path.join(ROOT, split)
    total = 0

    for class_name in CLASSES:
        folder = os.path.join(split_path, class_name)

        if not os.path.isdir(folder):
            print(f"{class_name}: MISSING FOLDER")
            continue

        files = [
            f for f in os.listdir(folder)
            if os.path.isfile(os.path.join(folder, f))
            and os.path.splitext(f)[1].lower() in extensions
        ]

        print(f"{class_name}: {len(files)} images")
        total += len(files)

        for filename in files:
            filepath = os.path.join(folder, filename)

            with open(filepath, "rb") as f:
                digest = hashlib.sha256(f.read()).hexdigest()

            hash_groups[digest].append(
                (split, class_name, filename)
            )

    print(f"TOTAL {split}: {total}")

print("\n" + "=" * 65)
print("EXACT DUPLICATE AUDIT WITHIN TRAIN AND VALID")
print("=" * 65)

duplicate_groups = []

for digest, files in hash_groups.items():
    if len(files) > 1:
        duplicate_groups.append(files)

print(f"Duplicate groups found: {len(duplicate_groups)}")

for group in duplicate_groups:
    print("\nDuplicate group:")
    for split, class_name, filename in group:
        print(f"  {split}/{class_name}/{filename}")

print("\n" + "=" * 65)
print("CROSS-CLASS DUPLICATE GROUPS")
print("=" * 65)

cross_class_groups = [
    group for group in duplicate_groups
    if len(set(item[1] for item in group)) > 1
]

print(f"Groups with conflicting class folders: {len(cross_class_groups)}")

for group in cross_class_groups:
    print("\nConflicting duplicate group:")
    for split, class_name, filename in group:
        print(f"  {split}/{class_name}/{filename}")

print("\nAudit completed. No files were modified.")
