from pathlib import Path
from PIL import Image, ImageOps
import csv

SOURCES = {
    "positive": Path("CacaoFermentations_dataset"),
    "negative": Path("additional_negative_images"),
}

OUTPUT = Path("yolo_prepared_v1")

# Safety: never overwrite an existing prepared dataset.
if OUTPUT.exists():
    raise SystemExit(
        f"STOP: {OUTPUT} already exists. No files were changed."
    )

for name in SOURCES:
    if not SOURCES[name].is_dir():
        raise SystemExit(f"Missing source folder: {SOURCES[name]}")

(OUTPUT / "positive").mkdir(parents=True)
(OUTPUT / "negative").mkdir(parents=True)

manifest = []
errors = []

for category, source in SOURCES.items():
    converted = 0

    for file in sorted(source.rglob("*")):
        if not file.is_file():
            continue

        try:
            with Image.open(file) as img:
                # MPO: use only the first frame.
                if img.format == "MPO":
                    img.seek(0)

                img = ImageOps.exif_transpose(img)
                img = img.convert("RGB")

                relative = file.relative_to(source)
                safe_name = "__".join(relative.with_suffix("").parts)
                output_name = safe_name + ".jpg"
                destination = OUTPUT / category / output_name

                if destination.exists():
                    raise ValueError(
                        f"Duplicate output filename: {destination}"
                    )

                img.save(
                    destination,
                    format="JPEG",
                    quality=95,
                    optimize=True
                )

                manifest.append([
                    category,
                    str(file),
                    str(destination),
                    img.width,
                    img.height
                ])
                converted += 1

        except Exception as error:
            errors.append((str(file), str(error)))

    print(f"{category.upper()}: {converted} converted")

with open(OUTPUT / "manifest.csv", "w", newline="", encoding="utf-8") as f:
    writer = csv.writer(f)
    writer.writerow([
        "category",
        "source",
        "prepared_file",
        "width",
        "height"
    ])
    writer.writerows(manifest)

print("\n===== PREPARATION SUMMARY =====")
print("Positive:", sum(x[0] == "positive" for x in manifest))
print("Negative:", sum(x[0] == "negative" for x in manifest))
print("Total:", len(manifest))
print("Errors:", len(errors))
print("Output:", OUTPUT.resolve())

if errors:
    print("\n===== FILES WITH ERRORS =====")
    for filename, error in errors:
        print(filename, "|", error)
