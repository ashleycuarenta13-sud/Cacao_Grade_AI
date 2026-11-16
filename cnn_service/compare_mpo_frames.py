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

thumb_w, thumb_h = 320, 270
cell_w, cell_h = 340, 310
columns = 3
rows = math.ceil(len(files) / columns)

sheet = Image.new(
    "RGB",
    (columns * cell_w, rows * cell_h),
    "white"
)
draw = ImageDraw.Draw(sheet)

for index, file in enumerate(files):
    with Image.open(file) as img:
        frame0 = img.seek(0)
        first = img.convert("RGB")
        first.thumbnail((thumb_w, thumb_h))

        img.seek(1)
        second = img.convert("RGB")
        second.thumbnail((thumb_w, thumb_h))

    x = (index % columns) * cell_w
    y = (index // columns) * cell_h

    # Display frame 0
    sheet.paste(first, (x, y + 25))
    draw.text((x, y + 5), f"{file.name[:35]} - FRAME 0", fill="black")

    # Display frame 1
    sheet.paste(second, (x, y + 25 + thumb_h + 5))
    draw.text((x, y + 25 + thumb_h), "FRAME 1", fill="black")

sheet.save(output / "mpo_frame_comparison.jpg", quality=90)

print("Saved:", output / "mpo_frame_comparison.jpg")
print("MPO files inspected:", len(files))
