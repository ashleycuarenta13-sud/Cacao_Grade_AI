from pathlib import Path
import onnx
import numpy as np
import onnxruntime as ort

model_path = Path(__file__).resolve().parent / "model" / "cacao_model_20epochs_candidate.onnx"

print("Checking file...")
if not model_path.exists():
    raise FileNotFoundError(model_path)

print("Checking ONNX structure...")
model = onnx.load(str(model_path))
onnx.checker.check_model(model)
print("ONNX structure: VALID")

print("\nLoading ONNX Runtime...")
session = ort.InferenceSession(str(model_path), providers=["CPUExecutionProvider"])

print("Input:", session.get_inputs()[0].name, session.get_inputs()[0].shape)
print("Output:", session.get_outputs()[0].name, session.get_outputs()[0].shape)

print("\nTesting inference...")
dummy_image = np.random.rand(1, 224, 224, 3).astype(np.float32)
output = session.run(None, {session.get_inputs()[0].name: dummy_image})[0]

print("Output shape:", output.shape)
print("Output values:", output)
print("Finite values:", np.isfinite(output).all())

if output.shape == (1, 4) and np.isfinite(output).all():
    print("\nMODEL VERIFICATION PASSED")
else:
    print("\nMODEL VERIFICATION FAILED")
