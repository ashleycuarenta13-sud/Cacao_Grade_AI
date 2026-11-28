from PIL import Image, ImageDraw
import os

ROOT = r"cnn_service\dataset"

FILES = [
    ("train", "over_fermented", "00457.jpg"),
    ("valid", "well_fermented", "00040.jpg"),
    ("train", "partially_fermented", "00079.jpg"),
    ("test", "well_fermented", "00043.jpg"),
    ("train", "unfermented", "00036.jpg"),
    ("test", "partially_fermented", "00083.jpg"),
]

OUTPUT = r"cnn_service\model\duplicate_label_review.jpg"

w, h = 400, 330
sheet = Image.new("RGB", (w * 2, h * 3), "white")
draw = ImageDraw.Draw(sheet)

for i, (split, class_name, filename) in enumerate(FILES):
    path = os.path.join(ROOT, split, class_name, filename)

    img = Image.open(path).convert("RGB")
    img.thumbnail((370, 260))

    x = (i % 2) * w
    y = (i // 2) * h

    px = x + (w - img.width) // 2
    py = y + 5

    sheet.paste(img, (px, py))

    label = f"{split}/{class_name}/{filename}"
    draw.text((x + 10, y + 275), label, fill="black")

sheet.save(OUTPUT)

print("Duplicate review sheet created:", OUTPUT)
print("Six files included.")
