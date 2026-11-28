import os
import hashlib
from collections import defaultdict

ROOT = r"cnn_service\dataset"
SPLITS = ["train", "valid", "test"]

hash_groups = defaultdict(list)

for split in SPLITS:
    split_path = os.path.join(ROOT, split)

    if not os.path.isdir(split_path):
        print(f"Missing split folder: {split_path}")
        continue

    for class_name in os.listdir(split_path):
        class_path = os.path.join(split_path, class_name)

        if not os.path.isdir(class_path):
            continue

        for filename in os.listdir(class_path):
            filepath = os.path.join(class_path, filename)

            if not os.path.isfile(filepath):
                continue

            try:
                with open(filepath, "rb") as f:
                    digest = hashlib.sha256(f.read()).hexdigest()

                hash_groups[digest].append(
                    (split, class_name, filename)
                )
            except Exception as e:
                print(f"Skipped {filepath}: {e}")

cross_split_duplicates = []

for digest, files in hash_groups.items():
    splits_found = set(item[0] for item in files)

    if len(splits_found) > 1:
        cross_split_duplicates.append(files)

print("\n" + "=" * 60)
print("DATASET CROSS-SPLIT DUPLICATE AUDIT")
print("=" * 60)

print(f"Unique file hashes: {len(hash_groups)}")
print(f"Duplicate groups across splits: {len(cross_split_duplicates)}")

for group in cross_split_duplicates:
    print("\nDuplicate group:")
    for split, class_name, filename in group:
        print(f"  {split}/{class_name}/{filename}")

if not cross_split_duplicates:
    print("\nNo exact duplicates found across train, valid and test.")
