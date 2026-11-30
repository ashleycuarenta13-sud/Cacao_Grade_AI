# Evaluation Reliability Assessment

Question: how trustworthy is the current 88.76% fermentation-CNN accuracy estimate before any model-development decisions?

Conclusion: **A trustworthy preliminary estimate.** It is not invalid, and no evidence found in this review justifies calling it optically duplicated or leaked. It is also not a definitive production acceptance number: label verification and training provenance are incomplete, visual review of similarity pairs was unavailable, and class-specific performance is uneven.

No accuracy was recalculated by excluding samples. No exclusion criterion was independently justified, so the original 237/267 result is retained.

## 1. Evidence-by-dimension

| Dimension | Assessment | Evidence | Limitation |
|---|---|---|---|
| Test-set independence | Supported, with residual uncertainty | 0 raw-byte exact duplicates in `dataset`; 0 exact train-test duplicates; 0 of 2,086 similarity pairs share a nearest source image; 554 unique train and 186 unique test images involved | pHash pairs at `<=10` not visually reviewed; no run manifest |
| Dataset provenance | Partially verified | `train.py` defaults to `dataset`; `prepare_data.py` and `train_validator.py` define split generation; timestamps align | No persisted training manifest proving the active checkpoint used this exact split |
| Label verification | Partial | Source folder labels cross-checked with 1,788-row manifest; all 267 test rows map to agreeing source labels | Folder/manifest are not independent expert labels; 4 source conflicts and 1 current train mismatch exist |
| Duplicate risk | Low for exact leakage; uncertain for broad similarity | Exactly clean current `dataset`; `dataset_v2` contamination identified and excluded; no same-source train-test pairs | 2,086 pHash pairs `<=10`; human visual review unavailable; perceptual hashing is not exhaustive |
| Class-specific performance | Uneven | Well-fermented precision 0.6863, F1 0.7447; over-fermented F1 0.9474 | Well-fermented support only 43; unfermented support 15 |
| Confidence behavior | Not reliable as correctness probability | 13/30 errors at `>=0.80`; 5/30 at `>=0.90`; mean confidence correct 0.9105 vs incorrect 0.7451 | No calibration study was performed |
| Sample size | Adequate for preliminary overall estimate | 267 test images; Wilson 95% interval for 237/267 is 0.8441-0.9202 | Class-level intervals are wide; well precision interval 0.5497-0.7967 |
| Validator separation | Appropriate | Validator evaluated separately; 86/86 test result verified; 61/61 external verified | External set not independent; validator `valid` used for checkpoint selection |

## 2. Why "trustworthy preliminary estimate" rather than other choices

### Not invalid

The evaluation used the active model file identified by hash, the runtime preprocessing/postprocessing path, and folder-labeled test records. Direct ONNX and service-level predictions matched on all 267 rows. The confusion matrix and metrics recomputed exactly from raw results.

### Not shown to be potentially optimistic by duplication

The strongest duplication indicators are absent:

- no exact byte duplicates between train and test,
- no pHash distance-0 train-test pair,
- no train-test pair sharing a nearest source image,
- known exact re-encodes have MAE 0.0, while the closest train-test pair has MAE 0.0269.

The 2,086 pHash pairs are better interpreted as broad visual similarity among cocoa-bean close-ups until human review says otherwise. Declaring leakage from hash distance alone would not be evidence-based.

### Not a definitive acceptance figure

The estimate remains preliminary because:

- test-set status is inferred, not manifested in a training run artifact;
- labels are folder-derived and not expert visual-verified;
- visual inspection of similarity pairs could not be performed in this environment;
- class-level support is small for `unfermented` and `well_fermented`;
- confidence is not calibrated and high-confidence errors exist.

If a downstream decision requires strong independent generalization evidence, the current result should be treated as **uncertain** until those gaps are addressed. For an internal baseline before model-development decisions, it is trustworthy.

## 3. Confirmed issues

1. **Well-fermented precision weakness.** Verified from raw CSV: 35 correct / 51 predicted well-fermented = 0.6863; F1 0.7447. Errors are bidirectional with over-fermented and partially-fermented.
2. **High-confidence errors exist.** 13 incorrect predictions at confidence `>=0.80`; 5 at `>=0.90`.
3. **No visual verification of labels.** All labels come from folders/manifest; no expert visual confirmation was available.
4. **Training provenance is inferred.** No run manifest links the active model checkpoint to the exact split.
5. **`dataset_v2` is not independent.** Exact overlap with `dataset/train` was previously found; exclusion was correct.
6. **Validator external set is not independent.** Exact and pHash-0 overlaps with validator source/split data were found.
7. **Primary similarity pairs are unresolved visually.** 94 pairs have contact sheets, but no visual classification was possible here.

## 4. Unconfirmed concerns

- Whether any of the 2,086 pHash pairs are true near-duplicate photographs rather than merely similar-looking beans.
- Whether the well-fermented confusion reflects genuine stage similarity, label ambiguity, or image-composition bias.
- Whether the active checkpoint was produced by the exact documented split, because no manifest survives.
- Whether confidence thresholds could safely reject uncertain predictions; calibration was not tested.
- Whether the 1/4 smoke-fixture result indicates a real model weakness; those fixture labels are unverified and the validator rejected all four.

Computational evidence and contact sheets are provided, but none of these concerns is asserted as fact.

## 5. Recommended next steps (non-destructive)

1. Human visual review of the generated contact sheets, especially the 22 pairs at distance `<=3` and the 24 class-mismatch pairs at distance `<=5`.
2. If human review confirms any shared-origin image, document exact file IDs and perform a transparent separate analysis with those samples excluded; do not silently change the headline metric.
3. Recover or create a training-run manifest for the deployed model, recording model hash, split hashes, script version, epochs, and checkpoint selection.
4. Obtain expert visual label verification for at least the `well_fermented`, `over_fermented`, and `partially_fermented` test subsets.
5. Evaluate confidence calibration on held-out labels before using confidence as a rejection threshold.
6. Treat validator external 61/61 as corroborating only; build a truly independent external cut-test set if generalization claims are needed.
7. Do not retrain or replace the model until the above evidence gaps are resolved.

## 6. Files supporting this assessment

- `train_test_pair_summary.json`
- `well_fermented_error_analysis.json`
- `high_confidence_error_analysis.json`
- `validator_independence_review.md`
- `contact_sheets/*.png`
- Prior artifacts under `cnn_service/evaluation/` (unchanged)
