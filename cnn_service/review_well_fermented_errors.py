import os
import csv
import numpy as np
from PIL import Image
import onnxruntime as ort

DATASET = r"cnn_service\dataset\test"
MODEL = r"cnn_service\model\cacao_model_20epochs_candidate.onnx"
OUTPUT_CSV = r"cnn_service\model\well_fermented_misclassified.csv"

CLASSES = [
    "unfermented",
    "partially_fermented",
    "well_fermented",
    "over_fermented"
]

TARGET_CLASS = "well_fermented"

session = ort.InferenceSession(
    MODEL,
    providers=["CPUExecutionProvider"]
)

input_name = session.get_inputs()[0].name
target_index = CLASSES.index(TARGET_CLASS)

rows = []

target_folder = os.path.join(DATASET, TARGET_CLASS)

for filename in os.listdir(target_folder):
    filepath = os.path.join(target_folder, filename)

    if not os.path.isfile(filepath):
        continue

    try:
        image = Image.open(filepath).convert("RGB")
        image = image.resize((224, 224))

        arr = np.asarray(image, dtype=np.float32) / 255.0
        arr = np.expand_dims(arr, axis=0)

        output = session.run(None, {input_name: arr})[0]

        logits = output[0]
        exp_logits = np.exp(logits - np.max(logits))
        probabilities = exp_logits / exp_logits.sum()

        predicted_index = int(np.argmax(probabilities))
        predicted_class = CLASSES[predicted_index]

        if predicted_index != target_index:
            rows.append({
                "filename": filename,
                "actual_class": TARGET_CLASS,
                "predicted_class": predicted_class,
                "predicted_confidence_percent": round(
                    float(probabilities[predicted_index]) * 100, 2
                ),
                "well_fermented_probability_percent": round(
                    float(probabilities[target_index]) * 100, 2
                ),
                "filepath": filepath
            })

    except Exception as e:
        print(f"Skipped {filename}: {e}")

with open(OUTPUT_CSV, "w", newline="", encoding="utf-8") as f:
    writer = csv.DictWriter(f, fieldnames=[
        "filename",
        "actual_class",
        "predicted_class",
        "predicted_confidence_percent",
        "well_fermented_probability_percent",
        "filepath"
    ])
    writer.writeheader()
    writer.writerows(rows)

print("\n" + "=" * 60)
print("WELL-FERMENTED MISCLASSIFICATION REVIEW")
print("=" * 60)
print(f"Misclassified images: {len(rows)}")
print(f"Report saved: {OUTPUT_CSV}")

for row in rows:
    print(
        f"{row['filename']} | Predicted: {row['predicted_class']} "
        f"| Confidence: {row['predicted_confidence_percent']}% "
        f"| Well-fermented probability: "
        f"{row['well_fermented_probability_percent']}%"
    )
