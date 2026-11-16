from pathlib import Path
from PIL import Image, ImageOps
import csv

sources = {
    "positive": Path("CacaoFermentations_dataset"),
    "negative": Path("additional_negative_images"),
}

output = Path("yolo_prepared_v1")
manifest = []
errors = []

for category, source in sources.items():
    target = output / category
    target.mkdir(parents=True, exist_ok=True)

    files = [p for p in source.rglob("*") if p.is_file()]
    print(f"\n{category.upper()}: {len(files)} source files")

    for index, file in enumerate(sorted(files), 1):
        relative = file.relative_to(source)
        name = "__".join(relative.with_suffix("").parts) + ".jpg"
        destination = target / name

        try:
            if destination.exists() and destination.stat().st_size > 0:
                with Image.open(destination) as check:
                    check.verify()
                with Image.open(destination) as check:
                    width, height = check.size
            else:
                with Image.open(file) as original:
                    if original.format == "MPO":
                        original.seek(0)

                    img = ImageOps.exif_transpose(original)
                    img = img.convert("RGB")
                    width, height = img.size
                    img.save(destination, "JPEG", quality=95)

            manifest.append([
                category, str(file), str(destination), width, height
            ])

        except Exception as error:
            errors.append((str(file), str(error)))
            print("FAILED:", file.name, error)

        if index % 50 == 0:
            print(f"Progress: {index}/{len(files)}")

with open(output / "manifest.csv", "w", newline="", encoding="utf-8") as f:
    writer = csv.writer(f)
    writer.writerow(["category", "source", "prepared_file", "width", "height"])
    writer.writerows(manifest)

print("\n===== FINAL SUMMARY =====")
print("Positive:", sum(r[0] == "positive" for r in manifest))
print("Negative:", sum(r[0] == "negative" for r in manifest))
print("Total:", len(manifest))
print("Errors:", len(errors))

if errors:
    with open(output / "conversion_errors.txt", "w", encoding="utf-8") as f:
        for filename, error in errors:
            f.write(f"{filename} | {error}\n")
