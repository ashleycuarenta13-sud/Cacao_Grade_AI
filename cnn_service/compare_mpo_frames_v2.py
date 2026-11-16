from pathlib import Path
from PIL import Image, ImageDraw
import math

source = Path("CacaoFermentations_dataset")
output = Path("yolo_review_samples")
output.mkdir(exist_ok=True)

files = []

for file in source.rglob("*"):
    if file.is_file():
        try:
            with Image.open(file) as img:
                if img.format == "MPO":
                    files.append(file)
        except Exception:
            pass

thumb_w, thumb_h = 300, 230
cell_w, cell_h = 630, 280
columns = 2
rows = math.ceil(len(files) / columns)

sheet = Image.new("RGB", (columns * cell_w, rows * cell_h), "white")
draw = ImageDraw.Draw(sheet)

for index, file in enumerate(files):
    with Image.open(file) as img:
        img.seek(0)
        frame0 = img.convert("RGB")
        frame0.thumbnail((thumb_w, thumb_h))

        img.seek(1)
        frame1 = img.convert("RGB")
        frame1.thumbnail((thumb_w, thumb_h))

    x = (index % columns) * cell_w
    y = (index // columns) * cell_h

    draw.text((x + 5, y + 5), file.name[:65], fill="black")
    draw.text((x + 5, y + 28), "FRAME 0", fill="black")
    draw.text((x + 320, y + 28), "FRAME 1", fill="black")

    sheet.paste(frame0, (x + 5, y + 48))
    sheet.paste(frame1, (x + 320, y + 48))

sheet.save(output / "mpo_frame_comparison_v2.jpg", quality=90)

print("Saved:", output / "mpo_frame_comparison_v2.jpg")
print("MPO files:", len(files))
