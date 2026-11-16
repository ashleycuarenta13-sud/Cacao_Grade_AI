
from pathlib import Path
import copy
import json
import random

import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader
from torchvision import datasets, models, transforms
from torchvision.models import MobileNet_V3_Small_Weights


# --------------------------------------------------
# CONFIGURATION
# --------------------------------------------------

BASE = Path(__file__).resolve().parent
DATASET_DIR = BASE / "validator_dataset"
MODEL_DIR = BASE / "model"

CLASS_NAMES = ["invalid_image", "valid_cut_test"]

IMAGE_SIZE = 224
BATCH_SIZE = 8
EPOCHS = 20
LEARNING_RATE = 0.0001
SEED = 42
PATIENCE = 5

DEVICE = torch.device(
    "cuda" if torch.cuda.is_available() else "cpu"
)

MODEL_DIR.mkdir(parents=True, exist_ok=True)

# Candidate model files - preserve original model
BEST_MODEL_PATH = MODEL_DIR / "cut_test_validator_candidate.pth"
ONNX_PATH = MODEL_DIR / "cut_test_validator_candidate.onnx"
METRICS_PATH = MODEL_DIR / "cut_test_validator_candidate_metrics.json"


# --------------------------------------------------
# REPRODUCIBILITY
# --------------------------------------------------

random.seed(SEED)
np.random.seed(SEED)
torch.manual_seed(SEED)

if torch.cuda.is_available():
    torch.cuda.manual_seed_all(SEED)


# --------------------------------------------------
# TRANSFORMS
# --------------------------------------------------

train_transform = transforms.Compose([
    transforms.Resize((IMAGE_SIZE, IMAGE_SIZE)),
    transforms.RandomHorizontalFlip(),
    transforms.RandomRotation(10),
    transforms.ColorJitter(
        brightness=0.15,
        contrast=0.15,
        saturation=0.10
    ),
    transforms.ToTensor(),
    transforms.Normalize(
        mean=[0.485, 0.456, 0.406],
        std=[0.229, 0.224, 0.225]
    ),
])

eval_transform = transforms.Compose([
    transforms.Resize((IMAGE_SIZE, IMAGE_SIZE)),
    transforms.ToTensor(),
    transforms.Normalize(
        mean=[0.485, 0.456, 0.406],
        std=[0.229, 0.224, 0.225]
    ),
])


# --------------------------------------------------
# DATASETS
# --------------------------------------------------

def load_datasets():
    train_dir = DATASET_DIR / "train"
    valid_dir = DATASET_DIR / "valid"
    test_dir = DATASET_DIR / "test"

    for folder in [train_dir, valid_dir, test_dir]:
        if not folder.is_dir():
            raise FileNotFoundError(
                f"Missing dataset folder: {folder}"
            )

        for class_name in CLASS_NAMES:
            if not (folder / class_name).is_dir():
                raise FileNotFoundError(
                    f"Missing class folder: {folder / class_name}"
                )

    train_data = datasets.ImageFolder(
        train_dir,
        transform=train_transform
    )

    valid_data = datasets.ImageFolder(
        valid_dir,
        transform=eval_transform
    )

    test_data = datasets.ImageFolder(
        test_dir,
        transform=eval_transform
    )

    if train_data.classes != CLASS_NAMES:
        raise ValueError(
            f"Unexpected class order: {train_data.classes}"
        )

    for name, dataset in [
        ("Training", train_data),
        ("Validation", valid_data),
        ("Testing", test_data),
    ]:
        if len(dataset) == 0:
            raise ValueError(f"{name} dataset is empty.")

        counts = np.bincount(
            [label for _, label in dataset.samples],
            minlength=len(CLASS_NAMES)
        )

        if np.any(counts == 0):
            raise ValueError(
                f"{name} dataset is missing a class."
            )

        print(f"\n{name} images:")
        for class_name, count in zip(CLASS_NAMES, counts):
            print(f"  {class_name}: {count}")

    train_loader = DataLoader(
        train_data,
        batch_size=BATCH_SIZE,
        shuffle=True,
        num_workers=0
    )

    valid_loader = DataLoader(
        valid_data,
        batch_size=BATCH_SIZE,
        shuffle=False,
        num_workers=0
    )

    test_loader = DataLoader(
        test_data,
        batch_size=BATCH_SIZE,
        shuffle=False,
        num_workers=0
    )

    return train_loader, valid_loader, test_loader, train_data


# --------------------------------------------------
# MODEL
# --------------------------------------------------

def build_model():
    weights = MobileNet_V3_Small_Weights.DEFAULT

    model = models.mobilenet_v3_small(weights=weights)

    input_features = model.classifier[-1].in_features

    model.classifier[-1] = nn.Linear(
        input_features,
        len(CLASS_NAMES)
    )

    return model.to(DEVICE)


# --------------------------------------------------
# TRAINING AND EVALUATION
# --------------------------------------------------

def run_epoch(model, loader, criterion, optimizer=None):
    training = optimizer is not None

    model.train() if training else model.eval()

    total_loss = 0.0
    total_correct = 0
    total_images = 0

    all_labels = []
    all_predictions = []

    for images, labels in loader:
        images = images.to(DEVICE)
        labels = labels.to(DEVICE)

        if training:
            optimizer.zero_grad()

        with torch.set_grad_enabled(training):
            outputs = model(images)
            loss = criterion(outputs, labels)

            if training:
                loss.backward()
                optimizer.step()

        predictions = outputs.argmax(dim=1)

        batch_size = labels.size(0)

        total_loss += loss.item() * batch_size
        total_correct += (
            predictions == labels
        ).sum().item()

        total_images += batch_size

        all_labels.extend(labels.cpu().tolist())
        all_predictions.extend(predictions.cpu().tolist())

    return {
        "loss": total_loss / total_images,
        "accuracy": total_correct / total_images,
        "labels": all_labels,
        "predictions": all_predictions,
    }


def calculate_metrics(labels, predictions):
    matrix = [[0, 0], [0, 0]]

    for actual, predicted in zip(labels, predictions):
        matrix[actual][predicted] += 1

    results = {}

    for index, class_name in enumerate(CLASS_NAMES):
        tp = matrix[index][index]
        fp = sum(matrix[row][index] for row in range(2)) - tp
        fn = sum(matrix[index]) - tp

        precision = tp / (tp + fp) if tp + fp else 0
        recall = tp / (tp + fn) if tp + fn else 0

        f1 = (
            2 * precision * recall / (precision + recall)
            if precision + recall else 0
        )

        results[class_name] = {
            "precision": round(precision, 4),
            "recall": round(recall, 4),
            "f1_score": round(f1, 4),
        }

    accuracy = (
        sum(matrix[i][i] for i in range(2)) /
        len(labels)
    )

    return {
        "accuracy": round(accuracy, 4),
        "confusion_matrix": matrix,
        "classes": results,
    }


# --------------------------------------------------
# ONNX EXPORT
# --------------------------------------------------

def export_onnx(model):
    model.eval()

    dummy_input = torch.randn(
        1, 3, IMAGE_SIZE, IMAGE_SIZE,
        device=DEVICE
    )

    torch.onnx.export(
    model,
    dummy_input,
    str(ONNX_PATH),
    input_names=["input"],
    output_names=["logits"],
    dynamic_axes={
        "input": {0: "batch_size"},
        "logits": {0: "batch_size"},
    },
    opset_version=17,
    dynamo=False,
)

    print(f"\nONNX model exported: {ONNX_PATH}")


# --------------------------------------------------
# MAIN
# --------------------------------------------------

def main():
    print("====================================")
    print("CACO GRADE AI - CUT TEST VALIDATOR")
    print("====================================")

    print("Device:", DEVICE)
    print("Dataset:", DATASET_DIR)

    train_loader, valid_loader, test_loader, train_data = (
        load_datasets()
    )

    class_counts = np.bincount(
        [label for _, label in train_data.samples],
        minlength=len(CLASS_NAMES)
    )

    class_weights = len(train_data) / (
        len(CLASS_NAMES) * class_counts
    )

    class_weights = torch.tensor(
        class_weights,
        dtype=torch.float32,
        device=DEVICE
    )

    criterion = nn.CrossEntropyLoss(
        weight=class_weights
    )

    model = build_model()

    optimizer = torch.optim.AdamW(
        model.parameters(),
        lr=LEARNING_RATE
    )

    scheduler = torch.optim.lr_scheduler.ReduceLROnPlateau(
        optimizer,
        mode="min",
        factor=0.5,
        patience=2
    )

    best_loss = float("inf")
    best_state = None
    patience_counter = 0

    for epoch in range(EPOCHS):
        train_result = run_epoch(
            model, train_loader, criterion, optimizer
        )

        valid_result = run_epoch(
            model, valid_loader, criterion
        )

        scheduler.step(valid_result["loss"])

        print(
            f"\nEpoch {epoch + 1}/{EPOCHS}"
        )

        print(
            f"Train Loss: {train_result['loss']:.4f} | "
            f"Train Accuracy: {train_result['accuracy']:.4f}"
        )

        print(
            f"Valid Loss: {valid_result['loss']:.4f} | "
            f"Valid Accuracy: {valid_result['accuracy']:.4f}"
        )

        if valid_result["loss"] < best_loss:
            best_loss = valid_result["loss"]
            best_state = copy.deepcopy(model.state_dict())

            torch.save(
                best_state,
                BEST_MODEL_PATH
            )

            patience_counter = 0

            print("Best model saved.")

        else:
            patience_counter += 1

        if patience_counter >= PATIENCE:
            print("\nEarly stopping triggered.")
            break

    if best_state is None:
        raise RuntimeError("Training did not produce a best model.")

    model.load_state_dict(best_state)

    print("\nEvaluating final model on test dataset...")

    test_result = run_epoch(
        model, test_loader, criterion
    )

    metrics = calculate_metrics(
        test_result["labels"],
        test_result["predictions"]
    )

    metrics["test_loss"] = round(
        test_result["loss"], 4
    )

    metrics["test_accuracy"] = round(
        test_result["accuracy"], 4
    )

    metrics["class_names"] = CLASS_NAMES

    with METRICS_PATH.open("w", encoding="utf-8") as file:
        json.dump(metrics, file, indent=4)

    print("\nTEST RESULTS")
    print(json.dumps(metrics, indent=4))

    export_onnx(model)

    print("\nTraining completed.")
    print("Best PyTorch model:", BEST_MODEL_PATH)
    print("Metrics:", METRICS_PATH)
    print("ONNX model:", ONNX_PATH)


if __name__ == "__main__":
    main()
