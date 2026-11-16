from pathlib import Path
from PIL import Image

root = Path("yolo_dataset")
total = 0

for split in ["train", "valid", "test"]:
    folder = root / "images" / split
    files = list(folder.glob("*.jpg"))

    valid = 0
    invalid = 0

    for file in files:
        try:
            with Image.open(file) as img:
                img.verify()
            valid += 1
        except Exception:
            invalid += 1

    total += valid

    print(f"\n{split.upper()}")
    print("Images:", len(files))
    print("Valid:", valid)
    print("Invalid:", invalid)

print("\nTOTAL VALID IMAGES:", total)
