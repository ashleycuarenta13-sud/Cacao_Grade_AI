from PIL import Image, ImageDraw
import os
import csv

CSV_PATH = r"cnn_service\model\well_fermented_misclassified.csv"
OUTPUT = r"cnn_service\model\well_fermented_review_sheet.jpg"

with open(CSV_PATH, newline="", encoding="utf-8") as f:
    rows = list(csv.DictReader(f))

thumb_w = 240
thumb_h = 240
label_h = 45
cols = 4
rows_count = (len(rows) + cols - 1) // cols

sheet = Image.new(
    "RGB",
    (cols * thumb_w, rows_count * (thumb_h + label_h)),
    "white"
)

draw = ImageDraw.Draw(sheet)

for i, row in enumerate(rows):
    image = Image.open(row["filepath"]).convert("RGB")
    image.thumbnail((thumb_w - 10, thumb_h - 10))

    x = (i % cols) * thumb_w
    y = (i // cols) * (thumb_h + label_h)

    px = x + (thumb_w - image.width) // 2
    py = y + (thumb_h - image.height) // 2

    sheet.paste(image, (px, py))

    label = f'{row["filename"]} -> {row["predicted_class"]}'
    draw.text((x + 8, y + thumb_h + 5), label, fill="black")

sheet.save(OUTPUT, quality=95)

print(f"Contact sheet saved: {OUTPUT}")
print(f"Images included: {len(rows)}")
