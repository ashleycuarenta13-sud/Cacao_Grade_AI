
"""CacaoGrade AI - Train MobileNetV3-Small and export ONNX.

Input:  (1, 224, 224, 3), float32, values from 0 to 1.
Output: Four scores ordered according to CLASS_LABELS.
"""

from __future__ import annotations

import argparse
import time
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader
from torchvision import datasets, models, transforms

CLASS_LABELS = [
    "unfermented",
    "partially_fermented",
    "well_fermented",
    "over_fermented",
]

SIZE = 224
MEAN = (0.485, 0.456, 0.406)
STD = (0.229, 0.224, 0.225)
HERE = Path(__file__).resolve().parent


class Net(nn.Module):
    def __init__(self, pretrained=True):
        super().__init__()

        weights = (
            models.MobileNet_V3_Small_Weights.DEFAULT
            if pretrained
            else None
        )

        self.features = models.mobilenet_v3_small(
            weights=weights
        ).features

        self.pool = nn.AdaptiveAvgPool2d(1)
        self.head = nn.Sequential(
            nn.Dropout(0.3),
            nn.Linear(576, 4),
        )

        self.register_buffer(
            "mean",
            torch.tensor(MEAN).view(1, 3, 1, 1),
        )
        self.register_buffer(
            "std",
            torch.tensor(STD).view(1, 3, 1, 1),
        )

    def forward(self, x):
        x = (x - self.mean) / self.std
        x = self.features(x)
        x = self.pool(x).flatten(1)
        return self.head(x)


class ExportWrapper(nn.Module):
    def __init__(self, net):
        super().__init__()
        self.net = net

    def forward(self, x):
        return self.net(
            x.permute(0, 3, 1, 2).contiguous()
        )


def load_split(root, name, augment):
    if augment:
        transform = transforms.Compose([
            transforms.Resize((SIZE, SIZE)),
            transforms.RandomHorizontalFlip(),
            transforms.RandomRotation(15),
            transforms.ColorJitter(0.2, 0.2),
            transforms.ToTensor(),
        ])
    else:
        transform = transforms.Compose([
            transforms.Resize((SIZE, SIZE)),
            transforms.ToTensor(),
        ])

    dataset = datasets.ImageFolder(
        root / name,
        transform=transform,
    )

    if set(dataset.classes) != set(CLASS_LABELS):
        raise SystemExit(
            f"{name}: Expected classes {CLASS_LABELS}, "
            f"but found {dataset.classes}"
        )

    original_classes = list(dataset.classes)

    dataset.samples = [
        (path, CLASS_LABELS.index(original_classes[index]))
        for path, index in dataset.samples
    ]

    dataset.imgs = dataset.samples
    dataset.targets = [target for _, target in dataset.samples]
    dataset.classes = list(CLASS_LABELS)
    dataset.class_to_idx = {
        label: index
        for index, label in enumerate(CLASS_LABELS)
    }

    return dataset


def evaluate(net, loader, criterion, device):
    net.eval()

    total_loss = 0.0
    total_correct = 0
    total_samples = 0

    all_predictions = []
    all_labels = []

    with torch.no_grad():
        for images, labels in loader:
            images = images.to(device)
            labels = labels.to(device)

            outputs = net(images)
            loss = criterion(outputs, labels)

            predictions = outputs.argmax(1)

            total_loss += float(loss) * labels.size(0)
            total_correct += int(
                (predictions == labels).sum()
            )
            total_samples += labels.size(0)

            all_predictions.extend(
                predictions.cpu().tolist()
            )
            all_labels.extend(labels.cpu().tolist())

    average_loss = total_loss / max(total_samples, 1)
    accuracy = total_correct / max(total_samples, 1)

    return average_loss, accuracy, all_predictions, all_labels


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument(
        "--data",
        default=str(HERE / "dataset"),
    )
    parser.add_argument(
        "--epochs",
        type=int,
        default=50,
    )
    parser.add_argument(
        "--patience",
        type=int,
        default=7,
    )
    parser.add_argument(
        "--batch",
        type=int,
        default=8,
    )
    parser.add_argument(
        "--lr",
        type=float,
        default=1e-3,
    )
    parser.add_argument(
        "--no-pretrained",
        action="store_true",
    )
    parser.add_argument(
        "--out",
        default=str(HERE / "model" / "cacao_model.onnx"),
    )

    args = parser.parse_args()
    root = Path(args.data)

    for split in ("train", "valid", "test"):
        if not (root / split).is_dir():
            raise SystemExit(
                f"Missing dataset folder: {root / split}"
            )

    train_data = load_split(root, "train", True)
    valid_data = load_split(root, "valid", False)
    test_data = load_split(root, "test", False)

    train_loader = DataLoader(
        train_data,
        batch_size=args.batch,
        shuffle=True,
        num_workers=0,
    )

    valid_loader = DataLoader(
        valid_data,
        batch_size=args.batch,
        shuffle=False,
        num_workers=0,
    )

    test_loader = DataLoader(
        test_data,
        batch_size=args.batch,
        shuffle=False,
        num_workers=0,
    )

    class_counts = torch.bincount(
        torch.tensor(train_data.targets),
        minlength=4,
    ).float()

    class_weights = (
        class_counts.sum()
        / (4 * class_counts.clamp(min=1))
    )

    device = torch.device(
        "cuda" if torch.cuda.is_available() else "cpu"
    )

    criterion = nn.CrossEntropyLoss(
        weight=class_weights.to(device)
    )

    net = Net(not args.no_pretrained).to(device)

    optimizer = torch.optim.AdamW(
        net.parameters(),
        lr=args.lr,
        weight_decay=1e-4,
    )

    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(
        optimizer,
        T_max=args.epochs,
    )

    print("=" * 60)
    print("CACOGRADE AI TRAINING")
    print("=" * 60)

    print(f"Device: {device}")
    print(
        f"Train/Validation/Test: "
        f"{len(train_data)}/{len(valid_data)}/{len(test_data)}"
    )
    print(f"Maximum epochs: {args.epochs}")
    print(f"Early stopping patience: {args.patience}")

    print(
        "Training class counts:",
        dict(
            zip(
                CLASS_LABELS,
                class_counts.int().tolist(),
            )
        ),
    )

    print(
        "Class weights:",
        [round(w, 3) for w in class_weights.tolist()],
    )

    best_state = None
    best_valid_loss = float("inf")
    best_epoch = 0
    epochs_without_improvement = 0

    start_time = time.time()

    for epoch in range(1, args.epochs + 1):
        net.train()

        running_loss = 0.0
        total_samples = 0
        total_correct = 0

        for images, labels in train_loader:
            images = images.to(device)
            labels = labels.to(device)

            optimizer.zero_grad()

            outputs = net(images)
            loss = criterion(outputs, labels)

            loss.backward()
            optimizer.step()

            predictions = outputs.argmax(1)

            running_loss += float(loss) * labels.size(0)
            total_samples += labels.size(0)
            total_correct += int(
                (predictions == labels).sum()
            )

        scheduler.step()

        train_loss = running_loss / max(total_samples, 1)
        train_accuracy = total_correct / max(total_samples, 1)

        valid_loss, valid_accuracy, _, _ = evaluate(
            net,
            valid_loader,
            criterion,
            device,
        )

        improved = valid_loss < best_valid_loss

        if improved:
            best_valid_loss = valid_loss
            best_epoch = epoch
            epochs_without_improvement = 0

            best_state = {
                key: value.detach().clone()
                for key, value in net.state_dict().items()
            }
        else:
            epochs_without_improvement += 1

        elapsed = time.time() - start_time

        print(
            f"Epoch {epoch:02d}/{args.epochs} | "
            f"Train Loss: {train_loss:.4f} | "
            f"Train Acc: {train_accuracy:.4f} | "
            f"Val Loss: {valid_loss:.4f} | "
            f"Val Acc: {valid_accuracy:.4f} | "
            f"Elapsed: {elapsed:.0f}s"
        )

        if improved:
            print("  -> Best validation loss improved.")

        if epochs_without_improvement >= args.patience:
            print(
                f"\nEarly stopping triggered at epoch {epoch}."
            )
            break

    if best_state is None:
        raise SystemExit(
            "Training failed: no best model was saved."
        )

    # Restore the best model checkpoint.
    net.load_state_dict(best_state)

    print("\n" + "=" * 60)
    print("BEST MODEL")
    print("=" * 60)
    print(f"Best epoch: {best_epoch}")
    print(f"Best validation loss: {best_valid_loss:.4f}")

    # Final test evaluation using the restored best checkpoint.
    test_loss, test_accuracy, predictions, labels = evaluate(
        net,
        test_loader,
        criterion,
        device,
    )

    print(f"Test Loss: {test_loss:.4f}")
    print(f"Test Accuracy: {test_accuracy:.4f}")

    # Confusion matrix and classification report.
    try:
        from sklearn.metrics import (
            classification_report,
            confusion_matrix,
        )

        cm = confusion_matrix(
            labels,
            predictions,
            labels=list(range(4)),
        )

        print("\nCONFUSION MATRIX")
        print(cm)

        print("\nCLASSIFICATION REPORT")
        print(
            classification_report(
                labels,
                predictions,
                labels=list(range(4)),
                target_names=CLASS_LABELS,
                zero_division=0,
            )
        )

    except ImportError:
        print(
            "\nInstall scikit-learn to generate "
            "the classification report."
        )

    # Export the restored best checkpoint.
    output_path = Path(args.out)
    output_path.parent.mkdir(parents=True, exist_ok=True)

    wrapper = ExportWrapper(net).eval()
    dummy_input = torch.zeros(
        1, SIZE, SIZE, 3
    )

    export_options = [
        {
            "opset_version": 17,
            "input_names": ["image"],
            "output_names": ["scores"],
            "dynamo": False,
        },
        {
            "opset_version": 17,
            "input_names": ["image"],
            "output_names": ["scores"],
        },
        {
            "input_names": ["image"],
            "output_names": ["scores"],
            "dynamo": True,
        },
    ]

    export_errors = []

    for options in export_options:
        try:
            torch.onnx.export(
                wrapper,
                (dummy_input,),
                str(output_path),
                **options,
            )
            break
        except Exception as error:
            export_errors.append(
                f"{type(error).__name__}: {error}"
            )
    else:
        raise SystemExit(
            "ONNX export failed:\n"
            + "\n".join(export_errors)
        )

    # Verify ONNX export.
    try:
        import onnxruntime as ort

        session = ort.InferenceSession(
            str(output_path),
            providers=["CPUExecutionProvider"],
        )

        test_input = np.random.rand(
            1, SIZE, SIZE, 3
        ).astype("float32")

        scores = session.run(
            None,
            {
                session.get_inputs()[0].name:
                    test_input
            },
        )[0]

        print(
            "\nONNX verification successful:",
            session.get_inputs()[0].shape,
            "->",
            scores.shape,
        )

    except ImportError:
        print(
            "\nONNX Runtime not installed. "
            "Skipping ONNX verification."
        )

    print("\n" + "=" * 60)
    print("TRAINING COMPLETED")
    print("=" * 60)
    print(f"Best epoch: {best_epoch}")
    print(f"Test accuracy: {test_accuracy:.4f}")
    print(f"Model exported to: {output_path}")
    print(
        f"Total training time: "
        f"{time.time() - start_time:.0f}s"
    )


if __name__ == "__main__":
    main()
