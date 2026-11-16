from pathlib import Path
from PIL import Image

folder = Path("CacaoFermentations_dataset")
found = 0

for file in folder.rglob("*"):
    if not file.is_file():
        continue

    try:
        with Image.open(file) as img:
            if img.format == "MPO":
                found += 1
                print(
                    file.name,
                    "| Size:", img.size,
                    "| Format:", img.format,
                    "| Frames:", getattr(img, "n_frames", 1)
                )
    except Exception:
        pass

print("\nTotal MPO images found:", found)
