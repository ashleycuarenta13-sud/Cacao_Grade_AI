import os
import shutil

files = [
    r"cnn_service\dataset\train\partially_fermented\00104.jpg",
    r"cnn_service\dataset\train\well_fermented\00107.jpg",
    r"cnn_service\dataset\train\well_fermented\00084.jpg",
    r"cnn_service\dataset\train\over_fermented\00051.jpg",
]

quarantine_root = r"cnn_service\duplicate_quarantine\train_conflicts"

os.makedirs(quarantine_root, exist_ok=True)

for source in files:
    if not os.path.exists(source):
        print(f"NOT FOUND: {source}")
        continue

    destination = os.path.join(
        quarantine_root,
        os.path.basename(os.path.dirname(source)) + "_" + os.path.basename(source)
    )

    if os.path.exists(destination):
        print(f"ALREADY QUARANTINED: {destination}")
        continue

    shutil.move(source, destination)
    print(f"QUARANTINED: {source}")

print("\nTraining label-conflict duplicates quarantined.")
print("Original backup remains untouched.")
