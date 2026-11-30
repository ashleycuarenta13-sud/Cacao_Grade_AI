# CNN Near-Duplicate Review and Class-Specific Error Investigation

Generated: `2026-11-30T08:13:37Z`  
Scope: read-only follow-up to `cnn_service/evaluation/cnn_evaluation_report.md`.  
Output folder: `cnn_service/evaluation/near_duplicate_review/`.

No models, datasets, splits, labels, application code, database records, or prior evaluation artifacts were modified. No retraining or inference was performed beyond reading prior artifacts and existing image bytes for hashing/comparison.

## 1. Executive summary

- The previous evaluation artifacts were independently recomputed from `evaluation_results.csv`. The reported accuracy, confusion matrix, per-class precision/recall/F1, error counts, confidence counts, and validator metrics all match the stored artifacts.
- The reported **2,086** train-test perceptual pairs at Hamming distance `<=10` were reproduced exactly. They are **ordered image pairs**, not unique images: 554 unique training images and 186 unique test images are involved, out of 332,682 possible pairs.
- The exact hashing method and threshold were recovered from `run_evaluation.py::phash`: 32x32 grayscale LANCZOS resize, 32x32 DCT, low 8x8 coefficients, DC zeroed, median threshold over the remaining 63 coefficients, 64-bit MSB-first packing, Hamming distance `<=10`.
- Distance distribution: no distance-0 pairs; 1 at distance 1, 9 at 2, 12 at 3, 36 at 4, 64 at 5, then increasing to 759 at 10.
- **0** train-test pairs are raw-byte identical. **0** pairs share the same nearest source image in the prior content-mapping evidence.
- A conservative computational classification found **0** confirmed exact duplicates and **0** strong near-duplicate candidates; 101 pairs are numerically similar (visual unverified) and 1,985 remain uncertain. No pair was called "not visually similar" because no visual inspection was possible in this environment.
- Contact sheets were created for 94 sampled pairs, but this environment cannot display images to the reviewer. Therefore no visual classification is claimed. Human visual review remains pending.
- The primary `dataset/test` set has no exact duplicate contamination and no shared-source evidence among the 2,086 similarity pairs. This supports treating the 88.76% accuracy as a **trustworthy preliminary estimate**, not as definitive production acceptance.

## 2. Verification of previous evaluation artifacts

Independent recomputation from `evaluation_results.csv`:

| Item | Recomputed | Stored | Match |
|---|---:|---:|---|
| Rows | 267 | 267 | Yes |
| Confusion matrix | `[[14,1,0,0],[5,71,8,0],[0,3,35,5],[0,0,8,117]]` | Same | Yes |
| Accuracy | 0.8876404494382022 | 0.8876404494382022 | Yes |
| Macro precision | 0.8321999187940923 | 0.8321999187940923 | Yes |
| Macro recall | 0.8821312292358804 | 0.8821312292358804 | Yes |
| Macro F1 | 0.8521651112218641 | 0.8521651112218641 | Yes |
| Incorrect predictions | 30 | 30 | Yes |
| Errors `>=0.80` | 13 | 13 | Yes |
| Errors `>=0.90` | 5 | 5 | Yes |
| Per-class precision/recall/F1/support | Matches sklearn recomputation | Stored JSON | Yes |
| Test source-mapping agreement | 267/267 True | 267/267 True | Yes |

Confirmed issue in the previous report: none of the numerical metrics checked were inaccurate. The report's characterization of near-duplicate risk as unresolved is supported, but its wording should be read carefully: the 2,086 pairs are similarity candidates, not confirmed leakage.

Validator artifact verification:

| Set | Images | Correct | Matrix | Matches stored metrics |
|---|---:|---:|---|---|
| `validator_dataset/test` | 86 | 86 | `[[65,0],[0,21]]` | Yes |
| `validator_dataset/valid` | 85 | 85 | `[[64,0],[0,21]]` | Yes |
| `external_validation` | 61 | 61 | `[[31,0],[0,30]]` | Yes |

## 3. Exact perceptual hashing method

Source: `cnn_service/evaluation/run_evaluation.py::phash`.

1. Open image with PIL.
2. Convert to grayscale (`L`).
3. Resize to `32x32` using `Image.Resampling.LANCZOS`.
4. Normalize pixel values to `0..1`.
5. Build a 32x32 cosine DCT basis.
6. Retain the low `8x8` coefficients.
7. Set the DC coefficient to zero.
8. Threshold the remaining 63 coefficients at their median.
9. Set a bit to 1 when coefficient > median.
10. Pack bits row-major, MSB-first, into a 64-bit integer.
11. Distance = Hamming distance between two 64-bit hashes.
12. Pair included if distance `<= 10`.

The threshold `<=10` is a heuristic similarity screen, not a leakage rule. Exact raw-byte duplicates are checked separately by SHA-256.

## 4. Count semantics and distribution

The 2,086 count is:

- **Ordered image pairs**: every `train` image was compared with every `test` image using `itertools.product`.
- Denominator: 1,246 train images x 267 test images = **332,682** possible pairs.
- Fraction of possible pairs at threshold: **0.63%**.
- Not a count of unique images.
- Not a count of duplicate groups.
- Exact raw-byte duplicates would have been included in the count if present; there were none.

Unique-image coverage:

| Measure | Value |
|---|---:|
| Unique train images in any pair | 554 |
| Unique test images in any pair | 186 |
| Total train images | 1,246 |
| Total test images | 267 |

Hamming distance distribution:

| Distance | Pairs |
|---:|---:|
| 0 | 0 |
| 1 | 1 |
| 2 | 9 |
| 3 | 12 |
| 4 | 36 |
| 5 | 64 |
| 6 | 95 |
| 7 | 216 |
| 8 | 365 |
| 9 | 529 |
| 10 | 759 |
| **Total** | **2,086** |

The absence of distance-0 pairs is significant: exact re-encodes of the same source image generally produce distance 0.

## 5. Class combinations

Recorded dataset folder labels are used here as labels only; they are not independently visual-verified.

All 2,086 pairs by train class -> test class:

| Pair | Count |
|---|---:|
| over_fermented -> over_fermented | 470 |
| well_fermented -> over_fermented | 282 |
| partially_fermented -> partially_fermented | 253 |
| partially_fermented -> over_fermented | 252 |
| over_fermented -> partially_fermented | 202 |
| well_fermented -> partially_fermented | 140 |
| over_fermented -> well_fermented | 131 |
| well_fermented -> well_fermented | 71 |
| partially_fermented -> well_fermented | 63 |
| partially_fermented -> unfermented | 62 |
| over_fermented -> unfermented | 51 |
| unfermented -> partially_fermented | 33 |
| well_fermented -> unfermented | 30 |
| unfermented -> over_fermented | 27 |
| unfermented -> unfermented | 10 |
| unfermented -> well_fermented | 9 |

Overall: 804 pairs have agreeing recorded classes; 1,282 have differing recorded classes.

At the stricter `<=5` threshold, 122 pairs remain. The largest class combinations are `over_fermented->over_fermented` (46), `well_fermented->over_fermented` (16), `over_fermented->well_fermented` (10), and `partially_fermented->partially_fermented` (9).

The distribution is dominated by the darker/fermented classes, consistent with broad color/structure similarity among cocoa-bean close-ups rather than evidence of duplicated files.

## 6. Exact, source, and pixel-similarity evidence

| Check | Result |
|---|---:|
| Raw SHA-256 identical train-test pairs | 0 |
| Same nearest source image in prior content mapping | 0 |
| Minimum 32x32 RGB thumbnail MAE among the 2,086 pairs | 0.0269 |
| Median thumbnail MAE | 0.1012 |
| Known exact re-encode pairs (`dataset/train` vs `dataset_v2/test`) | 43, all MAE = 0.0 |

The known exact re-encode calibration matters: byte-identical files have MAE 0.0, while the closest train-test pair has MAE 0.0269. The train-test similarity pairs are therefore not pixel-level copies by this measure.

Computational classification applied to all 2,086 pairs:

| Classification basis | Count |
|---|---:|
| Confirmed exact duplicate (raw SHA identical) | 0 |
| Strong near-duplicate candidate (same source OR pHash `<=3` and MAE `<=0.02`) | 0 |
| Numerically similar, visual unverified (pHash `<=5` and MAE `<=0.12`) | 101 |
| Uncertain (remaining pHash `<=10`) | 1,985 |
| Not visually similar | Not assigned; requires visual inspection |

These are computational classes, not visual classifications.

## 7. Visual review status

Contact sheets were created in `contact_sheets/`:

- `train_test_closest_d_le_3_sheet01.png` — all 22 pairs at distance `<=3`
- `train_test_distance_4_to_5_sheet01.png` — 24 sampled pairs at distance 4-5
- `train_test_class_mismatch_le_5_sheet01.png` — 24 sampled class-mismatch pairs at distance `<=5`
- `train_test_distance_6_to_10_sheet01.png` — 24 sampled pairs at distance 6-10
- `well_fermented_errors_sheet01.png` — 24 well-fermented error images
- `high_confidence_errors_ge080_sheet01.png` — 13 errors at confidence `>=0.80`
- `high_confidence_errors_ge090_sheet01.png` — 5 errors at confidence `>=0.90`
- `validator_overlap_d0_sheet01.png` — 14 sampled external/validator pHash-0 pairs

However, this environment cannot display images to the reviewer. No visual classification was performed. The contact sheets are non-destructive and available for human inspection. Every sampled pair is marked `Uncertain` in `train_test_pair_summary.json` with its contact-sheet reference.

## 8. Train-test similarity conclusion

Confirmed findings:

- The 2,086 count is reproducible and correctly described as pairs.
- There are no raw-byte exact duplicates between primary train and test.
- No similarity pair shares the same nearest source image from the prior content-mapping check.
- No pair is a strong near-duplicate candidate under the conservative computational rule.
- The pHash screen mostly captures broad visual/color similarity among fermented-bean images.

Unconfirmed concerns:

- Human visual review has not been performed.
- Folder labels are not independently visual-verified.
- Training provenance is inferred from script defaults and timestamps; no run manifest exists.
- Perceptual hashing can miss crops, rotations, occlusions, and different photos of the same beans.

Leakage declaration: **No data leakage is declared.** The evidence does not support an exact-duplicate or shared-source leakage claim. Residual uncertainty remains because visual inspection was unavailable and provenance is inferred.

## 9. Files created for this phase

- `near_duplicate_review.md`
- `train_test_pair_summary.json`
- `well_fermented_error_analysis.json`
- `high_confidence_error_analysis.json`
- `validator_independence_review.md`
- `evaluation_reliability_assessment.md`
- `investigate.py`
- `_validator_overlap_data.json`
- `contact_sheets/*.png`
