# Evaluation Reliability and Limitations for Human Review Preparation

Generated: `2026-11-30T08:26:29.466440+00:00`

## Computationally verified

- `evaluation_results.csv` contains 267 rows; 237 are correct and 30 incorrect.
- Accuracy recomputes to `0.8876404494382022`; macro F1 recomputes to `0.8521651112218641`.
- The stored confusion matrix and per-class precision/recall/F1/support values match independent recomputation.
- Incorrect predictions with confidence `>=0.80`: 13. With confidence `>=0.90`: 5.
- The active classifier SHA-256 in `model_identification.json` matches the file currently present: `20b42d5e20d41e508144b747e006dee230f721fa4930908d93de074b1cdc1466`.
- The active validator SHA-256 in `model_identification.json` matches the file currently present: `ef80c2ebfba6d2163ecf0f51a4b38e68ba4497e00cd13ba5567e95657865783c`.
- The prior pHash screen reproduced 2,086 ordered train-test pairs at distance `<=10`; none is a raw-byte exact duplicate and none shares a nearest source image in the prior content-mapping evidence.
- The `<=5` similarity subset prepared here contains 122 pairs.
- Validator evidence includes exact raw-byte overlap groups involving `external_validation`, and recomputed external-vs-validator pHash pairs at distance `<=10`.

## Requires human visual review

- Whether any similarity pair is the same original photograph, the same source sample/batch, merely similar-looking, or different.
- Whether well-fermented errors reflect adjacent-stage visual ambiguity, questionable recorded labels, image-quality issues, or ordinary model error.
- Whether high-confidence errors show any observable visual factor.
- Whether validator overlap candidates visually support the exact or pHash evidence.
- Whether any recorded class appears plausible or requires expert review.

No visual conclusion is made in this package. All visual fields are `Not reviewed`.

## What pHash alone cannot establish

- It cannot prove data leakage or shared origin.
- It cannot prove that two images are the same photograph.
- It cannot prove that a class label is correct or incorrect.
- It can miss crops, rotations, occlusion, different photographs of the same beans, and resizing effects.
- A small Hamming distance is a screening signal only; the method used 32x32 grayscale LANCZOS resizing, low 8x8 DCT coefficients, DC zeroed, median threshold over 63 bits, and distance threshold `<=10`.

## What confidence alone cannot establish

- Confidence is the raw softmax maximum, not a calibrated probability.
- A high-confidence error remains an error against the recorded label.
- A low-confidence correct prediction remains correct against the recorded label.
- Confidence does not identify the cause of an error and cannot by itself justify exclusion or relabeling.

## Why folder-derived labels are not independently verified labels

Recorded classes come from dataset folder names and a source-mapping/manifest cross-check. The cross-check confirms consistency between the current folders and the recorded source mapping; it does not provide independent expert visual annotation. A folder label can be consistent with provenance and still be biologically ambiguous or wrong. Human/expert label review is required before treating labels as independently verified ground truth.

## Why 88.76% remains preliminary

The 88.76% figure is verified arithmetic over the primary `dataset/test` split using the active classifier hash. It remains preliminary because:

- training provenance is inferred rather than tied to a persisted run manifest;
- labels are not expert visual-verified;
- similarity pairs were not visually reviewed;
- well-fermented precision is `0.6862745098039216` and F1 is `0.7446808510638299`;
- class support is small for `unfermented` (15) and `well_fermented` (43);
- confidence is uncalibrated and high-confidence errors exist;
- the validator external set has documented overlap and is not independent.

No sample was excluded and no metric was recalculated to improve the headline result.

## Evidence required for stronger generalization claims

1. Completed human review of the contact sheets with neutral decisions recorded.
2. Expert visual verification of class labels, especially well/partial/over-fermented boundaries.
3. A persisted training-run manifest linking the active model hash to exact split hashes and preprocessing code.
4. A truly independent external fermentation test set with no exact or shared-source overlap.
5. Calibration analysis before using confidence as an acceptance or rejection rule.
6. Transparently documented separate analyses for any image exclusion proposed after human review.

## Discrepancies reviewed

No numerical discrepancy was found between the raw evaluation CSV and the stored metrics used here. No prior report was overwritten or silently corrected. The only unresolved item is the lack of human visual review, which is recorded as a limitation rather than a corrected finding.
