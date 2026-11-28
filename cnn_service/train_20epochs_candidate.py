"""CacaoGrade AI - 20 epoch candidate training for MobileNetV3-Small.

This is a separate training script. It does NOT overwrite the existing model.
It trains from pretrained MobileNetV3 weights (not from the prior ONNX export).
"""
from __future__ import annotations

import argparse
import copy
import csv
import time
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader
from torchvision import datasets, models, transforms

CLASS_LABELS = ["unfermented", "partially_fermented", "well_fermented", "over_fermented"]
SIZE = 224
MEAN = (0.485, 0.456, 0.406)
STD = (0.229, 0.224, 0.225)
HERE = Path(__file__).resolve().parent


class Net(nn.Module):
    def __init__(self, pretrained=True):
        super().__init__()
        weights = models.MobileNet_V3_Small_Weights.DEFAULT if pretrained else None
        self.features = models.mobilenet_v3_small(weights=weights).features
        self.pool = nn.AdaptiveAvgPool2d(1)
        self.head = nn.Sequential(nn.Dropout(0.3), nn.Linear(576, 4))
        self.register_buffer("mean", torch.tensor(MEAN).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor(STD).view(1, 3, 1, 1))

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
        return self.net(x.permute(0, 3, 1, 2).contiguous())


def load_split(root, split, augment):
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
    ds = datasets.ImageFolder(root / split, transform=transform)
    if set(ds.classes) != set(CLASS_LABELS):
        raise SystemExit(f"{split}: Expected classes {CLASS_LABELS}, found {ds.classes}")
    original_classes = list(ds.classes)
    ds.samples = [(path, CLASS_LABELS.index(original_classes[idx])) for path, idx in ds.samples]
    ds.imgs = ds.samples
    ds.targets = [target for _, target in ds.samples]
    ds.classes = list(CLASS_LABELS)
    ds.class_to_idx = {label: idx for idx, label in enumerate(CLASS_LABELS)}
    return ds


def evaluate(net, loader, device):
    net.eval()
    correct, total = 0, 0
    per_class_correct = [0] * len(CLASS_LABELS)
    per_class_total = [0] * len(CLASS_LABELS)
    confusion = [[0] * len(CLASS_LABELS) for _ in CLASS_LABELS]
    with torch.no_grad():
        for images, labels in loader:
            preds = net(images.to(device)).argmax(1).cpu()
            for y, p in zip(labels.tolist(), preds.tolist()):
                confusion[y][p] += 1
                per_class_total[y] += 1
                per_class_correct[y] += int(y == p)
                total += 1
                correct += int(y == p)
    recalls = [per_class_correct[i] / per_class_total[i] if per_class_total[i] else 0.0
               for i in range(len(CLASS_LABELS))]
    macro_recall = sum(recalls) / len(recalls)
    return {
        "accuracy": correct / max(total, 1),
        "macro_recall": macro_recall,
        "recalls": recalls,
        "confusion": confusion,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", default=str(HERE / "dataset"))
    parser.add_argument("--epochs", type=int, default=20)
    parser.add_argument("--batch", type=int, default=8)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--out", default=str(HERE / "model" / "cacao_model_20epochs_candidate.onnx"))
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(args.seed)

    root = Path(args.data)
    for split in ("train", "valid", "test"):
        if not (root / split).is_dir():
            raise SystemExit(f"Missing dataset folder: {root / split}")

    train_data = load_split(root, "train", True)
    valid_data = load_split(root, "valid", False)
    test_data = load_split(root, "test", False)

    train_loader = DataLoader(train_data, batch_size=args.batch, shuffle=True, num_workers=0)
    valid_loader = DataLoader(valid_data, batch_size=args.batch, shuffle=False, num_workers=0)
    test_loader = DataLoader(test_data, batch_size=args.batch, shuffle=False, num_workers=0)

    class_counts = torch.bincount(torch.tensor(train_data.targets), minlength=4).float()
    class_weights = class_counts.sum() / (4 * class_counts.clamp(min=1))
    criterion = nn.CrossEntropyLoss(weight=class_weights)

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    net = Net(pretrained=True).to(device)
    optimizer = torch.optim.AdamW(net.parameters(), lr=args.lr, weight_decay=1e-4)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=args.epochs)

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    checkpoint_path = out_path.with_suffix(".pth")
    log_path = out_path.with_suffix(".csv")
    metrics_path = out_path.with_suffix(".metrics.json")

    print(f"Device: {device} | Train/Validation/Test: {len(train_data)}/{len(valid_data)}/{len(test_data)}")
    print("Classes:", CLASS_LABELS)
    print("Train counts:", dict(zip(CLASS_LABELS, class_counts.int().tolist())))
    print("Weights:", [round(float(w), 3) for w in class_weights])
    print(f"Training for {args.epochs} epochs; candidate outputs only.")

    best_macro_recall = -1.0
    best_state = None
    start = time.time()
    log_rows = []

    for epoch in range(1, args.epochs + 1):
        net.train()
        running_loss = 0.0
        seen = 0
        for images, labels in train_loader:
            images, labels = images.to(device), labels.to(device)
            optimizer.zero_grad()
            loss = criterion(net(images), labels)
            loss.backward()
            optimizer.step()
            running_loss += float(loss.item()) * labels.size(0)
            seen += labels.size(0)

        scheduler.step()
        val = evaluate(net, valid_loader, device)
        avg_loss = running_loss / max(seen, 1)
        log_rows.append({
            "epoch": epoch,
            "train_loss": avg_loss,
            "validation_accuracy": val["accuracy"],
            "validation_macro_recall": val["macro_recall"],
        })
        print(f"Epoch {epoch:02d}/{args.epochs} | Loss {avg_loss:.4f} | "
              f"Val acc {val['accuracy']:.4f} | Val macro recall {val['macro_recall']:.4f}")

        # Select by macro recall so minority classes are not ignored.
        if val["macro_recall"] > best_macro_recall:
            best_macro_recall = val["macro_recall"]
            best_state = copy.deepcopy(net.state_dict())
            torch.save({
                "epoch": epoch,
                "model_state_dict": best_state,
                "class_labels": CLASS_LABELS,
                "validation_accuracy": val["accuracy"],
                "validation_macro_recall": val["macro_recall"],
                "seed": args.seed,
            }, checkpoint_path)

    with log_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=["epoch", "train_loss", "validation_accuracy", "validation_macro_recall"])
        writer.writeheader()
        writer.writerows(log_rows)

    if best_state is None:
        raise SystemExit("Training failed: no best checkpoint.")
    net.load_state_dict(best_state)

    test = evaluate(net, test_loader, device)
    print(f"\nBest validation macro recall: {best_macro_recall:.4f}")
    print(f"Test accuracy (final selected checkpoint): {test['accuracy']:.4f}")
    print("Test recalls:")
    for label, recall in zip(CLASS_LABELS, test["recalls"]):
        print(f"  {label}: {recall:.4f}")
    print("Confusion matrix (rows=true, columns=predicted):")
    for row in test["confusion"]:
        print(row)

    import json
    metrics = {
        "class_labels": CLASS_LABELS,
        "best_validation_macro_recall": best_macro_recall,
        "test_accuracy": test["accuracy"],
        "test_macro_recall": test["macro_recall"],
        "test_class_recalls": dict(zip(CLASS_LABELS, test["recalls"])),
        "test_confusion_matrix": test["confusion"],
        "training_epochs": args.epochs,
        "elapsed_seconds": round(time.time() - start, 2),
    }
    metrics_path.write_text(json.dumps(metrics, indent=2), encoding="utf-8")

    wrapper = ExportWrapper(net).eval()
    dummy = torch.zeros(1, SIZE, SIZE, 3)
    torch.onnx.export(
        wrapper, (dummy,), str(out_path),
        opset_version=17, input_names=["image"], output_names=["scores"],
        dynamo=False,
    )
    print(f"\nCandidate ONNX: {out_path}")
    print(f"Checkpoint: {checkpoint_path}")
    print(f"Training log: {log_path}")
    print(f"Metrics: {metrics_path}")


if __name__ == "__main__":
    main()
