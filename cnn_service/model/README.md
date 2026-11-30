# CNN model directory

The CNN inference service requires the intended production classifier model:

- `cacao_model.onnx` (required production classifier)

The image validator model is also required:

- `cut_test_validator_candidate.onnx`

## Classifier contract

- Input: RGB image resized to **224 x 224**, normalized to `0..1`, shape `[1,224,224,3]` float32.
- Output: **4 scores** in this order:
  1. `unfermented`
  2. `partially_fermented`
  3. `well_fermented`
  4. `over_fermented`

## Deployment

- ONNX model files are ignored by Git and must be provisioned during deployment/build.
- `cnn_service/Dockerfile` fails fast if required models are missing.
- `GET /health` reports active engine/readiness. `engine="cnn"` and `production_ready=true` indicate the intended production CNN is ready.
- Heuristic fallback is **disabled by default**. It is only allowed for explicit non-production scenarios when `CACAO_ALLOW_HEURISTIC_FALLBACK=true` is set. Fallback is never reported as production CNN readiness.

Do not replace or retrain `cacao_model.onnx` as part of audit remediation unless explicitly requested.