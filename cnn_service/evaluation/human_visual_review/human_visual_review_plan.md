# Human Visual Evidence Review Plan

Generated: `2026-11-30T08:26:29.466440+00:00`  
Scope: strictly read-only preparation of human-review artifacts for the existing CacaoGradeAI CNN evaluation.  
Output folder: `cnn_service\evaluation\human_visual_review\`.

## Purpose

This package does not make visual conclusions. It organizes existing evidence into neutral review items and contact sheets so that a human reviewer can independently inspect images and record observations.

**Visual inspection was unavailable during preparation.** No image was classified as a duplicate, leakage, mislabel, visually equivalent, or visually ambiguous by this preparation step. Every visual assessment field is `Not reviewed`.

## Existing evidence inspected

- `cnn_evaluation_report.md`
- `evaluation_results.csv`
- `confusion_matrix.json`
- `per_class_metrics.json`
- `confidence_analysis.json`
- `evaluation_summary.json`
- `model_identification.json`
- `duplicate_audit.json`
- `near_duplicate_review/near_duplicate_review.md`
- `near_duplicate_review/train_test_pair_summary.json`
- `near_duplicate_review/well_fermented_error_analysis.json`
- `near_duplicate_review/high_confidence_error_analysis.json`
- `near_duplicate_review/validator_independence_review.md`
- `near_duplicate_review/evaluation_reliability_assessment.md`
- `near_duplicate_review/_validator_overlap_data.json`

Independent recomputation from `evaluation_results.csv` confirmed 267 rows, 237 correct predictions, accuracy `0.8876404494382022`, macro F1 `0.8521651112218641`, the stored confusion matrix, and all stored per-class metrics. The 13 errors at confidence `>=0.80` and 5 errors at `>=0.90` were also reproduced. Active model hashes matched the stored identification artifact.

No discrepancy was found in the numerical evidence used for this package. No prior report was modified or silently corrected.

## Review scope and selection

| Group | Selection rule | Rows prepared |
|---|---|---:|
| Closest similarity pairs | All train-test pairs at pHash distance `<=3` | 22 pairs |
| Class-mismatch similarity candidates | All train-test pairs at recorded-class mismatch and distance `<=5` | 60 pairs |
| Same-class d4-d5 similarity candidates | All agreeing-class train-test pairs at distance 4-5 | 49 pairs |
| Well-fermented errors | True well-fermented misclassified images plus other-class images predicted well-fermented | 24 images |
| High-confidence errors | Incorrect predictions with confidence `>=0.80`, including the `>=0.90` subset | 13 images |
| Validator overlap candidates | External-vs-validator pHash pairs at distance `<=10` plus external-vs-source exact SHA groups | 76 candidate rows |

The full pHash screen produced 2,086 ordered train-test pairs at distance `<=10`. This package prepares the `<=5` subset (122 pairs) for human review because it is the closest and highest-information portion. The remaining pairs at distance 6-10 are summarized in the prior near-duplicate report but are not individually imaged here.

Pairs at distance `<=3` with mismatched recorded classes appear in both the closest sheet and the class-mismatch sheet because they answer two different review questions. `similarity_pair_review.csv` contains one row per pair and lists all applicable reasons.

## Review IDs and deduplication

- `review_inventory.csv` has one row per unique primary image (`RV-0001` onward). Related images and all reasons are aggregated on that row.
- Category CSVs reuse the same `RV-xxxx` review ID and add pair/candidate IDs where applicable.
- If an image belongs to several categories, all reasons are listed; no subjective conclusion is prefilled.

## Priority definitions

- **P1**: closest pair at distance `<=3`; error at confidence `>=0.90`; validator pHash distance 0; or exact raw-byte source overlap.
- **P2**: class-mismatch pair at distance `<=5`; well-fermented error; or error at confidence `>=0.80` but `<0.90`.
- **P3**: same-class similarity pair at distance 4-5; validator pHash distance 1-10.

Priorities are review-order guidance only. They are not conclusions about leakage, label validity, or model correctness.

## Contact sheets

Sheets are in `contact_sheets/`:

- `similarity_closest_pairs_sheet*.png` — two images per pair, left = training image, right = test image.
- `similarity_class_mismatch_sheet*.png` — recorded-class mismatch pairs at distance `<=5`.
- `similarity_same_class_d4_d5_sheet*.png` — agreeing-class pairs at distance 4-5.
- `well_fermented_errors_sheet01.png` — individual well-fermented error images.
- `high_confidence_errors_sheet01.png` — individual errors `>=0.80`; the `>=0.90` subset is marked in metadata.
- `validator_phash_pairs_sheet*.png` — left = external validation image, right = validator split image.
- `validator_exact_source_overlap_sheet*.png` — left = external validation image, right = exact raw-byte matching source image.

Every sheet is a visual aid only. No row has a prefilled visual classification.

## Suggested workflow

1. Open `review_inventory.csv` and work in priority order.
2. For pair items, use `similarity_pair_review.csv` and the referenced contact sheets.
3. For single-image items, use the relevant category CSV and the referenced sheet.
4. Record answers using `human_review_checklist.md`.
5. Keep visual conclusions separate from computational evidence. Do not alter any metric or dataset based on review notes without a separate, documented decision.

## Read-only statement

No model, ONNX/PTH file, dataset image, split, label, production code, database record, prior evaluation artifact, or metric was modified by this preparation step. Only files inside `cnn_service\evaluation\human_visual_review\` were created.
