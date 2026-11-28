from pathlib import Path
import torch
import torch.nn as nn
from torchvision import models

CLASS_LABELS = ["unfermented", "partially_fermented", "well_fermented", "over_fermented"]
SIZE = 224
MEAN = (0.485, 0.456, 0.406)
STD = (0.229, 0.224, 0.225)

MODEL_DIR = Path(__file__).resolve().parent / "model"
CHECKPOINT_PATH = MODEL_DIR / "cacao_model_20epochs_candidate.pth"
ONNX_PATH = MODEL_DIR / "cacao_model_20epochs_candidate.onnx"

class Net(nn.Module):
    def __init__(self):
        super().__init__()
        self.features = models.mobilenet_v3_small(weights=None).features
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

def main():
    if not CHECKPOINT_PATH.exists():
        raise FileNotFoundError(f"Checkpoint not found: {CHECKPOINT_PATH}")

    checkpoint = torch.load(CHECKPOINT_PATH, map_location="cpu", weights_only=True)

    net = Net()
    net.load_state_dict(checkpoint["model_state_dict"])
    net.eval()

    wrapper = ExportWrapper(net).eval()
    dummy_input = torch.randn(1, SIZE, SIZE, 3)

    torch.onnx.export(
        wrapper,
        dummy_input,
        str(ONNX_PATH),
        input_names=["image"],
        output_names=["logits"],
        dynamic_axes={
            "image": {0: "batch_size"},
            "logits": {0: "batch_size"},
        },
        opset_version=17,
        do_constant_folding=True,
    )

    print("\nEXPORT SUCCESSFUL")
    print(f"Checkpoint epoch: {checkpoint['epoch']}")
    print(f"Validation macro recall: {checkpoint['validation_macro_recall']:.4f}")
    print(f"Candidate ONNX: {ONNX_PATH}")
    print(f"Classes: {checkpoint['class_labels']}")

if __name__ == "__main__":
    main()
