from PIL import Image, ImageDraw
import os

files = [
    ("partially_fermented", r"cnn_service\dataset\train\partially_fermented\00104.jpg"),
    ("well_fermented", r"cnn_service\dataset\train\well_fermented\00107.jpg"),
    ("well_fermented", r"cnn_service\dataset\train\well_fermented\00084.jpg"),
    ("over_fermented", r"cnn_service\dataset\train\over_fermented\00051.jpg"),
]

thumb_size = (400, 300)
canvas = Image.new("RGB", (850, 680), "white")
draw = ImageDraw.Draw(canvas)

positions = [(20, 40), (440, 40), (20, 370), (440, 370)]

for (label, path), pos in zip(files, positions):
    if not os.path.exists(path):
        print("MISSING:", path)
        continue

    img = Image.open(path).convert("RGB")
    img.thumbnail(thumb_size)
    canvas.paste(img, pos)
    draw.text((pos[0], pos[1] - 25), label, fill="black")

canvas.save(r"cnn_service\train_duplicate_review.jpg")
print("Saved: cnn_service\\train_duplicate_review.jpg")
