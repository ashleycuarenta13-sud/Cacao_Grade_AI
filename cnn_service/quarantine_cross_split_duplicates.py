import os
import shutil

ROOT = r"cnn_service\dataset"
QUARANTINE = r"cnn_service\duplicate_quarantine"

FILES_TO_MOVE = [
    ("valid", "well_fermented", "00040.jpg"),
    ("test", "well_fermented", "00043.jpg"),
    ("test", "partially_fermented", "00083.jpg"),
]

for split, class_name, filename in FILES_TO_MOVE:
    source = os.path.join(ROOT, split, class_name, filename)

    destination_dir = os.path.join(
        QUARANTINE, split, class_name
    )
    os.makedirs(destination_dir, exist_ok=True)

    destination = os.path.join(destination_dir, filename)

    if not os.path.isfile(source):
        print(f"NOT FOUND: {source}")
        continue

    if os.path.exists(destination):
        print(f"ALREADY QUARANTINED: {destination}")
        continue

    shutil.move(source, destination)
    print(f"QUARANTINED: {source}")

print("\nDuplicate copies quarantined.")
print("Original backup remains untouched.")
