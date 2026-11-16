from PIL import Image
from pathlib import Path
from collections import Counter

folders = [
    "CacaoFermentations_dataset",
    "additional_negative_images"
]

for folder in folders:
    dims = Counter()
    formats = Counter()
    total = 0

    for file in Path(folder).rglob("*"):
        if file.is_file():
            try:
                with Image.open(file) as img:
                    dims[img.size] += 1
                    formats[img.format] += 1
                    total += 1
            except Exception:
                pass

    print(f"\n===== {folder} =====")
    print("Total readable images:", total)
    print("Dimensions:", dims.most_common(10))
    print("Formats:", formats)
