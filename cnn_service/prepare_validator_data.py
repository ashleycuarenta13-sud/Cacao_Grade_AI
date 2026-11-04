
from pathlib import Path
from collections import defaultdict
import hashlib
import random

from PIL import Image

BASE = Path(__file__).resolve().parent

SRC = BASE / "validation_dataset"
DST = BASE / "validator_dataset"

CLASSES = [
    "invalid_image",
    "valid_cut_test",
]

SPLITS = {
    "train": 0.70,
    "valid": 0.15,
    "test": 0.15,
}

SEED = 42
IMAGE_SIZE = (224, 224)

IMAGE_EXTENSIONS = {
    ".jpg", ".jpeg", ".png", ".bmp", ".webp"
}


def sha256_file(path):
    digest = hashlib.sha256()

    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)

    return digest.hexdigest()


def main():
    if not SRC.is_dir():
        raise SystemExit(f"Source folder not found: {SRC}")

    if DST.exists():
        raise SystemExit(
            f"{DST.name} already exists. "
            "Nothing was changed."
        )

    files_by_hash = defaultdict(list)

    for class_name in CLASSES:
        folder = SRC / class_name

        if not folder.is_dir():
            raise SystemExit(
                f"Missing class folder: {folder}"
            )

        for path in sorted(folder.iterdir()):
            if (
                path.is_file()
                and path.suffix.lower() in IMAGE_EXTENSIONS
            ):
                files_by_hash[sha256_file(path)].append(path)

    duplicate_groups = [
        paths for paths in files_by_hash.values()
        if len(paths) > 1
    ]

    excluded = {
        path
        for paths in duplicate_groups
        for path in paths
    }

    print("Duplicate groups:", len(duplicate_groups))
    print("Files excluded:", len(excluded))

    clean_files = {}

    for class_name in CLASSES:
        clean_files[class_name] = [
            path
            for path in sorted(
                (SRC / class_name).iterdir()
            )
            if (
                path.is_file()
                and path.suffix.lower() in IMAGE_EXTENSIONS
                and path not in excluded
            )
        ]

        if len(clean_files[class_name]) < 3:
            raise SystemExit(
                f"Not enough images in {class_name}"
            )

    print("\nSource image counts:")

    for class_name, paths in clean_files.items():
        print(f"{class_name}: {len(paths)}")

    plan = {}

    for class_name, original_paths in clean_files.items():
        paths = original_paths.copy()
        random.Random(SEED).shuffle(paths)

        total = len(paths)
        train_end = int(total * SPLITS["train"])
        valid_end = (
            train_end + int(total * SPLITS["valid"])
        )

        plan[class_name] = {
            "train": paths[:train_end],
            "valid": paths[train_end:valid_end],
            "test": paths[valid_end:],
        }

    # Create output only after source checks succeed.
    for split in SPLITS:
        for class_name in CLASSES:
            (DST / split / class_name).mkdir(
                parents=True,
                exist_ok=True
            )

    try:
        for class_name in CLASSES:
            for split, paths in plan[class_name].items():
                target_dir = DST / split / class_name

                for index, source_path in enumerate(
                    paths, start=1
                ):
                    target_path = (
                        target_dir / f"{index:05d}.jpg"
                    )

                    with Image.open(source_path) as image:
                        image = image.convert("RGB")
                        image = image.resize(
                            IMAGE_SIZE,
                            Image.Resampling.LANCZOS
                        )
                        image.save(
                            target_path,
                            "JPEG",
                            quality=90
                        )

        print("\nDataset created successfully!")
        print("Output:", DST)

        print("\nFinal image counts:")

        for split in SPLITS:
            print(f"\n{split.upper()}:")
            split_total = 0

            for class_name in CLASSES:
                count = len(
                    list(
                        (DST / split / class_name).glob("*.jpg")
                    )
                )

                split_total += count
                print(f"  {class_name}: {count}")

            print(f"  Total: {split_total}")

    except Exception:
        print(
            "\nERROR during preparation. "
            "Inspect the output folder before rerunning."
        )
        raise


if __name__ == "__main__":
    main()
