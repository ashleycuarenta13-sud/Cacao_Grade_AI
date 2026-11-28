import os
import numpy as np
from PIL import Image, ImageDraw
import onnxruntime as ort

DATASET = r"cnn_service\dataset\test\well_fermented"
MODEL = r"cnn_service\model\cacao_model_20epochs_candidate.onnx"
OUTPUT = r"cnn_service\model\well_fermented_all_test_review.jpg"

CLASSES = [
    "unfermented",
    "partially_fermented",
    "well_fermented",
    "over_fermented"
]

session = ort.InferenceSession(
    MODEL,
    providers=["CPUExecutionProvider"]
)

input_name = session.get_inputs()[0].name

files = sorted([
    f for f in os.listdir(DATASET)
    if os.path.isfile(os.path.join(DATASET, f))
])

thumb_w = 220
thumb_h = 220
label_h = 55
cols = 4
rows_count = (len(files) + cols - 1) // cols

sheet = Image.new(
    "RGB",
    (cols * thumb_w, rows_count * (thumb_h + label_h)),
    "white"
)

draw = ImageDraw.Draw(sheet)

for i, filename in enumerate(files):
    filepath = os.path.join(DATASET, filename)

    image = Image.open(filepath).convert("RGB")
    original = image.copy()
    image = image.resize((224, 224))

    arr = np.asarray(image, dtype=np.float32) / 255.0
    arr = np.expand_dims(arr, axis=0)

    output = session.run(None, {input_name: arr})[0][0]

    exp_logits = np.exp(output - np.max(output))
    probabilities = exp_logits / exp_logits.sum()

    predicted_index = int(np.argmax(probabilities))
    predicted_class = CLASSES[predicted_index]
    confidence = float(probabilities[predicted_index]) * 100

    correct = predicted_class == "well_fermented"

    original.thumbnail((thumb_w - 10, thumb_h - 10))

    x = (i % cols) * thumb_w
    y = (i // cols) * (thumb_h + label_h)

    px = x + (thumb_w - original.width) // 2
    py = y + (thumb_h - original.height) // 2

    sheet.paste(original, (px, py))

    status = "CORRECT" if correct else "ERROR"
    label1 = f"{filename} | {status}"
    label2 = f"{predicted_class} | {confidence:.1f}%"

    draw.text((x + 6, y + thumb_h + 3), label1, fill="black")
    draw.text((x + 6, y + thumb_h + 22), label2, fill="black")

sheet.save(OUTPUT, quality=95)

print(f"Images reviewed: {len(files)}")
print(f"Saved: {OUTPUT}")
