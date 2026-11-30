# CacaoGradeAI Deployed CNN Evaluation Report

Generated: `2026-11-30T07:54:16Z`  
Scope: read-only evaluation of the currently deployed classifier and validator.  
Working directory: repository root.  
Harness: `cnn_service/evaluation/run_evaluation.py` (new file, writes only inside `cnn_service/evaluation/`).

Final decision: **VALIDATED FOR LIMITED EVALUATION**

This decision means the deployed artifacts were positively identified and evaluated against the best available labeled test split, producing a usable baseline. It does **not** mean production acceptance: label provenance is not independently visual-verified, training provenance is inferred rather than manifested, near-duplicate leakage risk remains, and several class-specific performance concerns are documented below.

---

## A. Scope and read-only guarantees

- Evaluated artifacts:
  - Active classifier: `cnn_service/model/cacao_model.onnx`
  - Active validator: `cnn_service/model/cut_test_validator_candidate.onnx`
- No retraining, fine-tuning, model export/replacement, relabeling, image moves/deletes, database changes, frontend/backend changes, or production inference changes were performed.
- All outputs were written only to `cnn_service/evaluation/`.
- No existing report was overwritten. The directory did not previously exist.
- `git status --short` after the run showed the same pre-existing dirty/untracked work and only the new `cnn_service/evaluation/` directory as evaluation-related change.
- Existing untracked items such as `cnn_service/CacaoFermentations_dataset.zip` and `database/migrations/0003_schema_consistency.sql` were untouched.
- No accuracy metrics were computed on training data. Where validation-split results are reported, they are explicitly marked as checkpoint-selection data, not held-out evidence.

Required output files are present:

- `cnn_service/evaluation/cnn_evaluation_report.md`
- `cnn_service/evaluation/dataset_inventory.json`
- `cnn_service/evaluation/confusion_matrix.json`
- `cnn_service/evaluation/per_class_metrics.json`
- `cnn_service/evaluation/duplicate_audit.json`
- `cnn_service/evaluation/evaluation_results.csv`

Additional evidence files:

- `confidence_analysis.json`
- `error_analysis.json`
- `smoke_test_analysis.json`
- `validator_evaluation.json`
- `inference_consistency.json`
- `performance_benchmark.json`
- `model_identification.json`
- `evaluation_summary.json`
- `run_evaluation.py`

---

## B. Evaluation environment

| Item | Value |
|---|---|
| Timestamp | `2026-11-30T07:54:16+00:00` |
| OS | Windows 10, build 19045 |
| CPU | Intel64, 4 logical processors |
| Python | 3.12.10 |
| NumPy | 2.5.4 |
| ONNX | 1.23.2 |
| ONNX Runtime | 1.31.0 |
| ONNX Runtime provider | `CPUExecutionProvider` |
| Session threading | Production sessions configured with 1 intra-op and 1 inter-op thread |
| Executed with | `backend/.venv` Python, `PYTHONDONTWRITEBYTECODE=1`, `-B` |

Memory usage was not measured. Docker build/runtime was not verified because the Docker CLI is unavailable in this environment; only static configuration was inspected.

---

## C. Active classifier identity and contract

| Field | Value |
|---|---|
| Path | `cnn_service/model/cacao_model.onnx` |
| SHA-256 | `20b42d5e20d41e508144b747e006dee230f721fa4930908d93de074b1cdc1466` |
| Size | 3,728,495 bytes |
| Producer | PyTorch 2.14.1 |
| IR / opset | IR 8 / opset 17 |
| Graph | `main_graph` |
| Input | `image [1,224,224,3] tensor(float)` |
| Output | `scores [1,4] tensor(float)` |
| Nodes / initializers | 123 / 108 |
| Operators | Conv, Add, Mul, Relu, HardSigmoid, HardSwish, GlobalAveragePool, Flatten, Gemm, Transpose, Div, Sub |
| ONNX checker | PASS |
| Runtime status | `ready=true`, `engine="cnn"`, `production_ready` semantics satisfied via required model present |
| Heuristic fallback | Disabled by default; not used in this evaluation |

Class order used by runtime and evaluation:

1. `unfermented`
2. `partially_fermented`
3. `well_fermented`
4. `over_fermented`

Runtime preprocessing and postprocessing were confirmed from `classifier.py`:

- PIL RGB conversion
- resize to `224x224` using PIL default resampling
- scale to `0..1`
- NHWC float32 tensor
- softmax over four logits
- argmax class
- confidence = max softmax probability rounded to 4 decimals

Provenance note: `train.py` defaults to `--data cnn_service/dataset` and `--out model/cacao_model.onnx`, and the active model timestamp aligns with the 28 Nov 2026 training run. No persisted training manifest was found, so the `dataset/test` held-out designation is inferred from defaults, scripts, and timestamps rather than proven by a run artifact.

---

## D. Active validator identity and contract

| Field | Value |
|---|---|
| Path | `cnn_service/model/cut_test_validator_candidate.onnx` |
| SHA-256 | `ef80c2ebfba6d2163ecf0f51a4b38e68ba4497e00cd13ba5567e95657865783c` |
| Size | 6,089,255 bytes |
| Producer | PyTorch 2.14.1 |
| IR / opset | IR 8 / opset 17 |
| Input | `input [batch_size,3,224,224] tensor(float)` |
| Output | `logits [batch_size,2] tensor(float)` |
| Nodes / initializers | 122 / 108 |
| ONNX checker | PASS |
| Classes | `invalid_image`, `valid_cut_test` |

Runtime preprocessing and postprocessing were confirmed from `validator.py`:

- PIL RGB conversion
- resize to `224x224` using PIL default resampling
- scale to `0..1`
- ImageNet mean/std normalization
- HWC to CHW
- NCHW float32 tensor
- softmax over two logits
- valid when argmax is `valid_cut_test`

`main.py` runs this validator before the classifier, so validator rejections are not classified by the API.

---

## E. Dataset inventory

Full details are in `dataset_inventory.json`.

| Directory | Role | Images | Split counts | Class/folder counts | Notes |
|---|---:|---:|---|---|---|
| `CacaoFermentations_dataset` | Original source | 1,788 | source only | over 831, partial 566, unfermented 100, well 291 | 1,770 JPEG + 18 MPO content; all `.jpg` extension; 11 dimensions |
| `dataset` | Training-split root | 1,781 | train 1,246 / valid 268 / test 267 | over 830, partial 564, unfermented 100, well 287 | All 224x224 JPEG; current primary split; 1 text file |
| `dataset_v2` | Additional split | 1,778 | train 1,243 / valid 265 / test 270 | over 829, partial 563, unfermented 99, well 287 | All 224x224 JPEG; not independent of `dataset` |
| `dataset_backup` | Backup | 1,788 | train 1,250 / valid 269 / test 269 | over 831, partial 566, unfermented 100, well 291 | Pre-quarantine backup; not used for metrics |
| `dataset_backup_before_audit` | Backup | 1,788 | train 1,250 / valid 269 / test 269 | over 831, partial 566, unfermented 100, well 291 | Pre-quarantine backup; not used for metrics |
| `validation_dataset` | Validator source | 578 | source only | invalid 438, valid 140 | 432 JPEG + 146 PNG content; 156 dimensions |
| `validation_dataset_v2` | Validator source copy | 578 | source only | invalid 438, valid 140 | Content-matched to `validation_dataset` |
| `validator_dataset` | Validator split root | 583 | train 412 / valid 85 / test 86 | invalid 443, valid 140 | Prepared by `prepare_validator_data.py`; all `.jpg` extension, 9 AVIF-content files |
| `validator_dataset_backup` | Validator backup | 286 | train 200 / valid 42 / test 44 | invalid 146, valid 140 | Not used for metrics |
| `external_validation` | Additional validator evaluation | 61 | source only | invalid 31, valid 30 | Folder labels only; 56 JPEG + 5 AVIF content; not independent |
| `duplicate_quarantine` | Quarantined duplicates | 7 | train/source/valid/test mix | partial 1, well 2, plus train conflicts | Not used for metrics |
| Frontend smoke fixtures | Unverified fixture | 4 | fixture | No verified labels | All are JPEG content with `.png` extension |

All images in every scanned dataset were readable by PIL.

---

## F. Label provenance and split verification

### Classifier labels

- Source folder labels were cross-checked against `source_filenames.csv`.
- Manifest: 1,788 rows, class counts exactly matching source folder counts.
- Missing from manifest: 0.
- Folder/manifest class conflicts: 4:
  - `grano__Fermentado-F417...jpg`: folder `over_fermented`, manifest `well_fermented`
  - `grano__Fermentado-F419...jpg`: folder `over_fermented`, manifest `well_fermented`
  - `grano__Violeta-F246...jpg`: folder `partially_fermented`, manifest `unfermented`
  - `grano__Violeta-F270...jpg`: folder `partially_fermented`, manifest `well_fermented`

Content-to-source matching at a strict thumbnail distance threshold `<= 0.03`:

| Target | Confident matches | Label agreements | Label mismatches | Reused source images |
|---|---:|---:|---:|---:|
| `dataset` | 1,781 / 1,781 | 1,780 | 1 | 0 |
| `dataset_v2` | 1,778 / 1,778 | 1,778 | 0 | 0 |
| `dataset_backup` | 1,788 / 1,788 | 1,783 | 5 | 5 |
| `dataset_backup_before_audit` | 1,788 / 1,788 | 1,783 | 5 | 5 |

The single current `dataset` mismatch is `dataset/train/unfermented/00036.jpg`, which maps to a `partially_fermented` source image. This is a training-set label concern, not a test-set finding. All 267 primary test images mapped confidently to source images with label agreement `True`.

### Split provenance

- `train.py` defaults to `cnn_service/dataset`, selects the best checkpoint on `valid`, and reports final test metrics from `test`.
- `prepare_data.py` recreates `dataset_v2` from the original source using seed 42 and 70/15/15 splits.
- `prepare_validator_data.py` recreates `validator_dataset` from `validation_dataset` using seed 42 and 70/15/15 splits.
- `train_validator.py` selects the best checkpoint on `validator_dataset/valid` and reports final metrics on `validator_dataset/test`.

Primary classifier evaluation used only `dataset/test`. `dataset_v2/test` was **not** used for classifier metrics because exact overlaps with `dataset/train` were confirmed.

---

## G. Duplicate and leakage audit

Full details are in `duplicate_audit.json`.

### Exact raw-byte duplicates

| Measure | Value |
|---|---:|
| Images scanned across all inventories and fixtures | 11,020 |
| Unique SHA-256 hashes | 5,830 |
| Duplicate groups | 2,662 |
| Files inside duplicate groups | 7,852 |
| Cross-dataset groups | 2,659 |
| Conflicting-class groups | 302 |
| Smoke fixture exact matches | 0 |
| `dataset` internal duplicate groups | 0 |
| `dataset` cross-split exact groups | 0 |
| `validator_dataset` internal duplicate groups | 0 |
| `dataset_v2` internal duplicate groups | 0 |

The 302 conflicting-class groups are mostly taxonomy crossings between fermentation-stage labels and validator `valid_cut_test` labels, not proof of classifier-label corruption. Four are the source manifest conflicts listed in section F; five affect backups, including the known quarantined conflicts.

### Exact overlap relevant to independence

| Relationship | Exact groups |
|---|---:|
| `dataset/train` ↔ `dataset_v2/train` | 207 |
| `dataset/train` ↔ `dataset_v2/valid` | 52 |
| `dataset/train` ↔ `dataset_v2/test` | 43 |
| `CacaoFermentations_dataset` ↔ `external_validation` | 16 |
| `CacaoFermentations_dataset` ↔ both validation source copies and `external_validation` | 14 |
| `dataset` ↔ both backups | 1,350 |

Conclusion: `dataset/test` is the only defensible primary held-out classifier test set in the current tree. `dataset_v2/test` is contaminated for this active model and was excluded.

### Perceptual near-duplicates

Method: 64-bit DCT perceptual hash, Hamming distance `<= 10`; exact byte duplicates excluded from pair lists. Limitations are recorded in `duplicate_audit.json`: perceptual similarity is evidence, not proof of shared origin, and heavy crops/rotations/distinct photos of the same beans may be missed.

Global result: **265,967** pairs at Hamming distance `<= 10` across all 11,020 scanned images; stored pair list capped at 5,000.

Supplemental same-method checks focused on evaluation independence:

| Split pair | Pairs ≤10 | ≤5 | ≤3 | Distance 0 |
|---|---:|---:|---:|---:|
| `dataset/train` ↔ `dataset/valid` | 1,797 | 83 | 21 | 2 |
| `dataset/train` ↔ `dataset/test` | 2,086 | 122 | 22 | 0 |
| `dataset/valid` ↔ `dataset/test` | 445 | 23 | 3 | 0 |
| `dataset/train` ↔ `dataset_v2/test` | 2,039 | 298 | 204 | 177 |

The 177 zero-distance pairs between `dataset/train` and `dataset_v2/test`, together with 43 exact byte overlaps, decisively disqualify `dataset_v2/test` as independent. The 2,086 `dataset/train` ↔ `dataset/test` pairs at `<=10` mean exact-duplicate cleanliness does not fully rule out visual leakage in the primary test set.

Validator external-set independence check:

| Relationship | Pairs ≤10 | Distance 0 |
|---|---:|---:|
| `external_validation` ↔ `validator_dataset/train` | 31 | 11 |
| `external_validation` ↔ `validator_dataset/valid` | 9 | 1 |
| `external_validation` ↔ `validator_dataset/test` | 6 | 2 |

Therefore `external_validation` is not independent of validator training/checkpoint data and its 100% result is corroborating only, not independent validation.

---

## H. Evaluation method

- Loaded the active models through the same runtime modules used by the service (`classifier.py`, `validator.py`).
- Confirmed `classifier.status()` reports the required CNN and no heuristic fallback.
- Evaluated all 267 images in `dataset/test/<class>`.
- For each image:
  - ran direct ONNX inference using the production preprocessing contract,
  - ran `classifier.predict()` to capture production behavior,
  - ran `validator.validate_image()` to capture gate behavior,
  - recorded softmax probabilities, raw logits, confidence, validator output, image metadata, and source-mapping evidence in `evaluation_results.csv`.
- Confusion matrix and per-class metrics were computed from folder ground truth versus `classifier.predict()` output.
- Validator was evaluated separately on `validator_dataset/test`, `validator_dataset/valid`, `external_validation`, and smoke fixtures.
- Direct ONNX output and production `classifier.predict()` output were cross-checked on every primary test row.
- A diagnostic bilinear-resize variant was run for consistency analysis only; production code was not modified.

---

## I. Primary classifier results

Source: `confusion_matrix.json`, `per_class_metrics.json`, `evaluation_summary.json`, `evaluation_results.csv`.

| Measure | Value |
|---|---:|
| Test root | `cnn_service/dataset/test` |
| Images evaluated | 267 |
| Correct | 237 |
| Incorrect | 30 |
| Accuracy | 0.887640 (88.76%) |
| Macro precision | 0.832200 |
| Macro recall | 0.882131 |
| Macro F1 | 0.852165 |
| Engine used for every row | `cnn` |
| Model file used for every row | `cacao_model.onnx` |
| Validator accepted | 266 |
| Validator rejected | 1 |
| Accepted-only accuracy | 236/266 = 0.887218 (88.72%) |

The validator rejected `dataset/test/over_fermented/00028.jpg` as `invalid_image` with confidence 0.9669. The classifier would have predicted it correctly as `over_fermented`; in production the gate prevents it from being classified.

No training-set accuracy is reported. This is a held-out test evaluation only, with the provenance limitation stated in section C.

---

## J. Confusion matrix

Rows are ground truth, columns are prediction.

| True \ Predicted | unfermented | partially_fermented | well_fermented | over_fermented | Support |
|---|---:|---:|---:|---:|---:|
| unfermented | **14** | 1 | 0 | 0 | 15 |
| partially_fermented | 5 | **71** | 8 | 0 | 84 |
| well_fermented | 0 | 3 | **35** | 5 | 43 |
| over_fermented | 0 | 0 | 8 | **117** | 125 |

Dominant errors are adjacent-stage confusions: `over_fermented → well_fermented` (8), `partially_fermented → well_fermented` (8), `well_fermented → over_fermented` (5), and `partially_fermented → unfermented` (5).

---

## K. Per-class metrics

| Class | Support | Correct | Incorrect | Precision | Recall | F1 | False positives |
|---|---:|---:|---:|---:|---:|---:|---:|
| unfermented | 15 | 14 | 1 | 0.7368 | 0.9333 | 0.8235 | 5 |
| partially_fermented | 84 | 71 | 13 | 0.9467 | 0.8452 | 0.8931 | 4 |
| well_fermented | 43 | 35 | 8 | 0.6863 | 0.8140 | 0.7447 | 16 |
| over_fermented | 125 | 117 | 8 | 0.9590 | 0.9360 | 0.9474 | 5 |

Performance concern: `well_fermented` has the weakest precision and F1. Sixteen false positives are concentrated there: 8 from true `over_fermented` and 8 from true `partially_fermented`. `unfermented` precision is also low (0.7368) but has only 15 support samples.

---

## L. Confidence analysis

Source: `confidence_analysis.json`.

| Measure | All predictions | Correct | Incorrect |
|---|---:|---:|---:|
| Count | 267 | 237 | 30 |
| Mean | 0.8919 | 0.9105 | 0.7451 |
| Std | 0.1438 | 0.1313 | 0.1534 |
| Median | 0.9698 | 0.9737 | 0.7630 |
| Min | 0.3760 | 0.4681 | 0.3760 |
| Max | 1.0000 | 1.0000 | 0.9922 |

Confidence bins:

| Bin | Count |
|---|---:|
| 0.3–0.4 | 1 |
| 0.4–0.5 | 3 |
| 0.5–0.6 | 16 |
| 0.6–0.7 | 17 |
| 0.7–0.8 | 23 |
| 0.8–0.9 | 33 |
| 0.9–1.0 | 174 |

- Incorrect predictions with confidence `>= 0.90`: **5**
- Incorrect predictions with confidence `>= 0.80`: **13**
- Predictions with confidence `< 0.60`: **20**

Mean predicted confidence by predicted class:

| Predicted class | Mean confidence |
|---|---:|
| unfermented | 0.8675 |
| partially_fermented | 0.8244 |
| well_fermented | 0.8277 |
| over_fermented | 0.9641 |

The confidence is raw softmax output, not a calibrated probability. The presence of high-confidence errors means confidence should not be interpreted as a reliable correctness probability without a separate calibration study.

---

## M. Error analysis

Source: `error_analysis.json`.

| True → Predicted | Count | Mean confidence | Max confidence |
|---|---:|---:|---:|
| over_fermented → well_fermented | 8 | 0.8492 | 0.9901 |
| partially_fermented → well_fermented | 8 | 0.7160 | 0.8777 |
| partially_fermented → unfermented | 5 | 0.6988 | 0.9115 |
| well_fermented → over_fermented | 5 | 0.7382 | 0.9922 |
| well_fermented → partially_fermented | 3 | 0.6900 | 0.7719 |
| unfermented → partially_fermented | 1 | 0.5753 | 0.5753 |

Confirmed observations:

- All 30 classifier errors were accepted by the validator as `valid_cut_test`; validator gating does not explain those errors.
- All 267 test images were confidently content-matched to source images with label agreement `True`.
- The two highest-confidence error groups include errors near 0.99, so confidence alone is not a safe rejection rule.

Possible explanations, not confirmed:

- Visual similarity between adjacent fermentation stages.
- Dataset label ambiguity inherited from source folder labels.
- Runtime/training resize-method mismatch. This was tested diagnostically and did not change any of the 267 predictions.

Not assessable here:

- Expert visual relabeling.
- Lighting, background, or composition root causes without visual review.

---

## N. Validator evaluation

Source: `validator_evaluation.json`.

| Dataset | Split status | Images | Accuracy | Confusion matrix | Mean confidence |
|---|---|---:|---:|---|---:|
| `validator_dataset/test` | Held-out test | 86 | 1.0000 | `[[65,0],[0,21]]` | 0.9996 |
| `validator_dataset/valid` | Used for checkpoint selection | 85 | 1.0000 | `[[64,0],[0,21]]` | 0.9990 |
| `external_validation` | Corroborating, not independent | 61 | 1.0000 | `[[31,0],[0,30]]` | 0.9983 |

Interpretation:

- The validator reproduces its stored test metrics exactly: 86/86, invalid recall 1.0, valid recall 1.0.
- The `valid` split result is reported for completeness but is not independent because `train_validator.py` selects the best checkpoint on it.
- The `external_validation` result is corroborating only: it has exact byte overlap with validation sources and pHash-distance-0 overlap with validator train/valid/test images as shown in section G.
- Minimum confidence on `validator_dataset/test` was 0.9887; no incorrect predictions occurred in any labeled validator set.
- Folder labels for validator datasets and external validation were not independently visual-verified.

---

## O. Smoke fixture analysis

Source: `smoke_test_analysis.json`.

| Fixture | Filename label | Prediction | Confidence | Filename label matched | Validator |
|---|---|---|---:|---|---|
| `unfermented-cacao.png` | unfermented | over_fermented | 0.8026 | No | invalid_image, 0.9999 |
| `partially-fermented.png` | partially_fermented | over_fermented | 0.3670 | No | invalid_image, 0.9999 |
| `well-fermented.png` | well_fermented | over_fermented | 0.6938 | No | invalid_image, 0.9977 |
| `over-fermented.png` | over_fermented | over_fermented | 0.7625 | Yes | invalid_image, 0.9983 |

Result: **1/4** matched the filename-derived label, and all four predictions were `over_fermented`.

Critical caveats:

- The expected labels exist only in `smoke_test.py` filenames; no independent label source was found.
- Labels are **UNVERIFIED** and are not ground truth.
- Files have `.png` extensions but are JPEG-encoded.
- Dimensions: `948x1024`, `948x1024`, `1024x559`, `948x1024`.
- Nearest dataset perceptual matches were distance 17–20, so they are not close duplicates of labeled dataset images.
- All four were rejected by the validator, consistent with the observation that they are UI/marketing assets rather than verified cut-test photos.
- This is an inference smoke test only and was **not** used as accuracy evidence.

---

## P. Inference consistency and existing script assessment

Source: `inference_consistency.json`.

Consistency checks on 267 primary test images:

| Check | Mismatches |
|---|---:|
| `classifier.predict()` class vs direct ONNX softmax argmax | 0 |
| Raw-logit argmax vs softmax argmax | 0 |
| Reported API confidence vs rounded softmax confidence | 0 |
| Production resize vs bilinear diagnostic prediction changes | 0 / 267 |

The exported classifier graph contains normalization operations, while runtime preprocessing scales pixels to `0..1` before ONNX inference. The observed outputs are finite and consistent with the service's postprocessing contract.

Existing `cnn_service/evaluate_model.py` was inspected but not run because it is unsuitable for evaluating the deployed model:

- It loads `model/cacao_model_v3_candidate.onnx`, not the active `cacao_model.onnx`.
- It reports raw logits as `confidence`, which is not a probability.
- It writes to the existing `cnn_service/misclassified_images.txt`.
- It does not evaluate validator gating.

Production configuration was confirmed: `classifier.REQUIRED_MODEL_FILE = "cacao_model.onnx"` and heuristic fallback is disabled unless explicitly enabled by environment variable. Fallback was not allowed or used.

---

## Q. Performance timing

Measured, not estimated; environment details in section B.

| Operation | Samples | Mean | Median | P95 | Total |
|---|---:|---:|---:|---:|---:|
| Classifier model load | 1 | 0.0549 s | — | — | 0.0549 s |
| Validator model load | 1 | 0.0557 s | — | — | 0.0557 s |
| `classifier.predict()` on 224x224 test images | 267 | 5.80 ms | 5.10 ms | 7.78 ms | 1.548 s |
| `validator.validate_image()` on same test images | 267 | 6.66 ms | 6.24 ms | 8.93 ms | 1.779 s |
| Validator on `external_validation` images | 61 | 67.25 ms | — | — | 4.102 s |

The larger external images are materially slower because validation resizes full-resolution inputs. Memory was not profiled. These numbers are host-specific and should not be treated as production SLA measurements.

---

## R. Limitations, risks, and final decision

### Established evidence

- Both deployed ONNX artifacts are present, hash-identified, structurally valid, and load through the production modules.
- Active classifier is the required CNN; no heuristic fallback was involved.
- Direct ONNX inference and production `classifier.predict()` are consistent on all 267 primary test images.
- Primary held-out classifier baseline: **88.76% accuracy**, macro F1 **0.8522**.
- Validator held-out baseline: **100% on 86 images**, with high confidence and no errors.
- Exact duplicate contamination in the current primary `dataset` split is zero, and all primary test images content-match source labels.

### Limitations and risks

1. Labels are folder-derived and cross-checked against a manifest; no independent expert visual verification was available. Four source manifest conflicts exist.
2. No training run manifest was found. The held-out status of `dataset/test` is inferred from script defaults and timestamps.
3. `dataset_v2/test` is not independent and was excluded.
4. Although exact duplicates are absent in `dataset`, perceptual near-duplicate signals across splits are substantial: 2,086 train↔test pairs at distance `<=10`, including 122 at `<=5`.
5. `well_fermented` performance is materially weaker than other classes: precision 0.6863, F1 0.7447, with 16 false positives.
6. Softmax confidence is not calibrated and 5 incorrect predictions had confidence `>=0.90`.
7. Validator `external_validation` results are not independent due exact/perceptual overlap with validator source and split data.
8. Smoke fixtures are unverified and are unsuitable as accuracy evidence.
9. Docker runtime/build was not exercised; memory was not measured; API HTTP path was not end-to-end tested.

### Final decision

**VALIDATED FOR LIMITED EVALUATION.**

This baseline is trustworthy for the evaluated scope: the deployed artifacts were correctly identified, the primary classifier was evaluated on the best available held-out labeled split, and the validator was evaluated separately. The result should be used as a limited baseline only. It should not be represented as independent production acceptance because of the label/provenance limitations, residual near-duplicate leakage risk, validator external-set overlap, and class-specific performance concerns documented above.

No remediation, retraining, model replacement, relabeling, dataset mutation, or production inference change was performed as part of this evaluation.
