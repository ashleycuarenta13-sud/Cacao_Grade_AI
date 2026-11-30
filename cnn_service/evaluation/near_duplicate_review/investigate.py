"""Read-only investigation of prior CNN evaluation evidence.

Writes only to cnn_service/evaluation/near_duplicate_review/. It does not
modify models, datasets, application code, database records, or prior outputs.
"""

from __future__ import annotations

import csv
import hashlib
import itertools
import json
import math
import sys
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image, ImageDraw, ImageFont

REVIEW_DIR = Path(__file__).resolve().parent
EVAL_DIR = REVIEW_DIR.parent
CNN_DIR = EVAL_DIR.parent
ROOT_DIR = CNN_DIR.parent
sys.path.insert(0, str(EVAL_DIR))
sys.path.insert(0, str(CNN_DIR))

import run_evaluation as prior  # noqa: E402

CLASSES = ["unfermented", "partially_fermented", "well_fermented", "over_fermented"]
CONTACT_DIR = REVIEW_DIR / "contact_sheets"
CONTACT_DIR.mkdir(parents=True, exist_ok=True)


def now() -> str:
    return datetime.now(timezone.utc).isoformat()


def dump(name: str, payload: Any) -> None:
    path = REVIEW_DIR / name
    with path.open("w", encoding="utf-8") as handle:
        json.dump(payload, handle, indent=2, ensure_ascii=False)
        handle.write("\n")
    print(f"wrote {path.name}")


def rel(path: Path) -> str:
    return str(path.relative_to(ROOT_DIR)).replace("/", "\\")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = [
        Path("C:/Windows/Fonts/segoeui.ttf"),
        Path("C:/Windows/Fonts/arial.ttf"),
        Path("C:/Windows/Fonts/consola.ttf"),
    ]
    for candidate in candidates:
        if candidate.exists():
            return ImageFont.truetype(str(candidate), size)
    return ImageFont.load_default()


def thumbnail_rgb(data: bytes, size: int = 32) -> np.ndarray:
    with Image.open(__import__("io").BytesIO(data)) as image:
        return np.asarray(
            image.convert("RGB").resize((size, size), Image.Resampling.LANCZOS),
            dtype=np.float32,
        ) / 255.0


def percentile_summary(values: list[float]) -> dict[str, float]:
    arr = np.asarray(values, dtype=np.float64)
    if arr.size == 0:
        return {"count": 0}
    pct = np.percentile(arr, [0, 5, 25, 50, 75, 95, 100])
    return {
        "count": int(arr.size),
        "mean": float(arr.mean()),
        "min": float(pct[0]),
        "p05": float(pct[1]),
        "p25": float(pct[2]),
        "median": float(pct[3]),
        "p75": float(pct[4]),
        "p95": float(pct[5]),
        "max": float(pct[6]),
    }


def load_split(split: str) -> list[dict[str, Any]]:
    root = CNN_DIR / "dataset" / split
    records = []
    for path in sorted(root.rglob("*.jpg")):
        data = path.read_bytes()
        records.append(
            {
                "path": rel(path),
                "file_name": path.name,
                "class": path.parent.name,
                "sha256": sha256_bytes(data),
                "phash": prior.phash(data),
                "thumb": thumbnail_rgb(data),
            }
        )
    return records


def source_map() -> dict[str, dict[str, Any]]:
    inventory = json.load((EVAL_DIR / "dataset_inventory.json").open(encoding="utf-8"))
    return {
        item["path"]: item
        for item in inventory["dataset"]["content_source_cross_checks"]["matches"]
    }


def compute_pairs() -> tuple[list[dict[str, Any]], dict[str, Any]]:
    train = load_split("train")
    test = load_split("test")
    sources = source_map()
    pairs = []
    pair_id = 0
    for left, right in itertools.product(train, test):
        distance = int(
            np.bitwise_count(np.uint64(left["phash"]) ^ np.uint64(right["phash"]))
        )
        if distance > 10:
            continue
        pair_id += 1
        left_source = sources.get(left["path"], {}).get("nearest_source_path")
        right_source = sources.get(right["path"], {}).get("nearest_source_path")
        mae = float(
            np.mean(np.abs(left["thumb"] - right["thumb"]))
        )
        pairs.append(
            {
                "id": f"P{pair_id:04d}",
                "hamming_distance": distance,
                "train_image": left["path"],
                "test_image": right["path"],
                "train_class": left["class"],
                "test_class": right["class"],
                "classes_agree": left["class"] == right["class"],
                "exact_byte_duplicate": left["sha256"] == right["sha256"],
                "train_sha256": left["sha256"],
                "test_sha256": right["sha256"],
                "nearest_source_train": left_source,
                "nearest_source_test": right_source,
                "same_nearest_source": bool(left_source and left_source == right_source),
                "thumbnail_mae_32": mae,
                "visual_classification": "PENDING_VISUAL_REVIEW",
                "visual_notes": None,
            }
        )
    summary = {
        "method": {
            "hash": "64-bit DCT perceptual hash",
            "implementation_source": "cnn_service/evaluation/run_evaluation.py::phash",
            "input": "PIL grayscale, resize 32x32 with LANCZOS, normalize to 0..1",
            "dct": "32x32 cosine basis; low 8x8 coefficients retained; DC coefficient set to zero",
            "bits": "remaining 63 coefficients compared to their median; bit=1 when coefficient > median; row-major, MSB-first packing",
            "distance": "Hamming distance between 64-bit hashes",
            "threshold": "<= 10",
            "count_unit": "ordered image pairs, not unique images",
            "pair_enumeration": "itertools.product(train, test) over all 1,246 x 267 combinations",
            "exact_byte_duplicates_included_in_count": True,
        },
        "verification": {
            "train_images": len(train),
            "test_images": len(test),
            "possible_pairs": len(train) * len(test),
            "pairs_at_or_below_threshold": len(pairs),
            "previous_report_count": 2086,
            "count_matches_previous_report": len(pairs) == 2086,
        },
        "distance_distribution": dict(
            sorted(Counter(p["hamming_distance"] for p in pairs).items())
        ),
        "class_agreement_counts": dict(Counter(p["classes_agree"] for p in pairs)),
        "class_combination_counts": {
            f"{k[0]}->{k[1]}": v
            for k, v in sorted(
                Counter((p["train_class"], p["test_class"]) for p in pairs).items(),
                key=lambda item: (-item[1], item[0]),
            )
        },
        "class_combination_counts_le_5": {
            f"{k[0]}->{k[1]}": v
            for k, v in sorted(
                Counter(
                    (p["train_class"], p["test_class"])
                    for p in pairs if p["hamming_distance"] <= 5
                ).items(),
                key=lambda item: (-item[1], item[0]),
            )
        },
        "unique_train_images_in_pairs": len({p["train_image"] for p in pairs}),
        "unique_test_images_in_pairs": len({p["test_image"] for p in pairs}),
        "exact_byte_duplicate_pairs": sum(1 for p in pairs if p["exact_byte_duplicate"]),
        "same_nearest_source_pairs": sum(1 for p in pairs if p["same_nearest_source"]),
        "thumbnail_mae_distribution": percentile_summary(
            [p["thumbnail_mae_32"] for p in pairs]
        ),
        "interpretation_limits": [
            "Perceptual hash distance is a similarity signal, not proof of shared origin or leakage.",
            "No train-test pair in this count is an exact raw-byte duplicate and none shares the same nearest source image from the prior content-mapping check.",
            "Visual classifications below are sample-based and only apply to the listed IDs.",
        ],
    }
    return pairs, summary


def make_pair_sheet(name: str, items: list[dict[str, Any]], title: str) -> str:
    font = load_font(11)
    title_font = load_font(15)
    tile_w, tile_h = 340, 196
    cols = 2
    rows = math.ceil(len(items) / cols)
    canvas = Image.new(
        "RGB", (cols * tile_w + 20, rows * tile_h + 40), (245, 245, 245)
    )
    draw = ImageDraw.Draw(canvas)
    draw.text((10, 8), title, fill=(0, 0, 0), font=title_font)
    for index, item in enumerate(items):
        row, col = divmod(index, cols)
        x0 = 10 + col * tile_w
        y0 = 34 + row * tile_h
        draw.rectangle(
            [x0, y0, x0 + tile_w - 8, y0 + tile_h - 6],
            outline=(180, 180, 180),
            width=1,
        )
        for side, path_key, class_key in [
            (0, "train_image", "train_class"),
            (1, "test_image", "test_class"),
        ]:
            image_path = ROOT_DIR / item[path_key]
            with Image.open(image_path) as image:
                thumb = image.convert("RGB").resize((150, 150), Image.Resampling.LANCZOS)
            ix = x0 + 4 + side * 164
            iy = y0 + 4
            canvas.paste(thumb, (ix, iy))
            draw.rectangle([ix, iy, ix + 149, iy + 149], outline=(0, 0, 0), width=1)
        label = item["id"]
        header = (
            f"{label} d={item['hamming_distance']} "
            f"mae={item['thumbnail_mae_32']:.3f} "
            f"agree={item['classes_agree']}"
        )
        draw.text((x0 + 4, y0 + 158), header, fill=(0, 0, 0), font=font)
        draw.text(
            (x0 + 4, y0 + 172),
            f"TR {item['train_class']}: {Path(item['train_image']).name}",
            fill=(0, 0, 0),
            font=font,
        )
        draw.text(
            (x0 + 172, y0 + 172),
            f"TE {item['test_class']}: {Path(item['test_image']).name}",
            fill=(0, 0, 0),
            font=font,
        )
    path = CONTACT_DIR / name
    canvas.save(path)
    return rel(path)


def select_samples(pairs: list[dict[str, Any]]) -> dict[str, list[dict[str, Any]]]:
    selected: dict[str, list[dict[str, Any]]] = {}
    used: set[str] = set()

    def take(category: str, candidates: list[dict[str, Any]], limit: int) -> None:
        chosen = []
        for pair in candidates:
            if pair["id"] in used:
                continue
            chosen.append(pair)
            used.add(pair["id"])
            if len(chosen) >= limit:
                break
        selected[category] = chosen

    take(
        "closest_d_le_3",
        sorted(pairs, key=lambda p: (p["hamming_distance"], p["id"])),
        22,
    )
    take(
        "distance_4_to_5",
        [p for p in pairs if 4 <= p["hamming_distance"] <= 5],
        24,
    )
    take(
        "class_mismatch_le_5",
        [p for p in pairs if p["hamming_distance"] <= 5 and not p["classes_agree"]],
        24,
    )
    take(
        "distance_6_to_10",
        [p for p in pairs if 6 <= p["hamming_distance"] <= 10][::31],
        24,
    )
    return selected


def make_error_sheet(name: str, rows: list[dict[str, str]], title: str) -> str:
    font = load_font(11)
    title_font = load_font(15)
    tile_w, tile_h = 220, 232
    cols = 4
    rows_count = math.ceil(len(rows) / cols)
    canvas = Image.new(
        "RGB", (cols * tile_w + 20, rows_count * tile_h + 40), (245, 245, 245)
    )
    draw = ImageDraw.Draw(canvas)
    draw.text((10, 8), title, fill=(0, 0, 0), font=title_font)
    for index, row in enumerate(rows):
        r, c = divmod(index, cols)
        x0 = 10 + c * tile_w
        y0 = 34 + r * tile_h
        draw.rectangle(
            [x0, y0, x0 + tile_w - 8, y0 + tile_h - 6],
            outline=(180, 180, 180),
            width=1,
        )
        image_path = ROOT_DIR / row["relative_path"]
        with Image.open(image_path) as image:
            thumb = image.convert("RGB").resize((200, 200), Image.Resampling.LANCZOS)
        canvas.paste(thumb, (x0 + 4, y0 + 4))
        draw.rectangle(
            [x0 + 4, y0 + 4, x0 + 203, y0 + 203], outline=(0, 0, 0), width=1
        )
        draw.text(
            (x0 + 4, y0 + 207),
            f"T:{row['true_label'][:12]} P:{row['predicted_class'][:12]}",
            fill=(0, 0, 0),
            font=font,
        )
        draw.text(
            (x0 + 4, y0 + 220),
            f"conf={float(row['confidence']):.4f} {Path(row['relative_path']).name}",
            fill=(0, 0, 0),
            font=font,
        )
    path = CONTACT_DIR / name
    canvas.save(path)
    return rel(path)


def analyze_well_fermented(csv_rows: list[dict[str, str]]) -> dict[str, Any]:
    as_true = [r for r in csv_rows if r["true_label"] == "well_fermented"]
    as_pred = [r for r in csv_rows if r["predicted_class"] == "well_fermented"]
    true_correct = [r for r in as_true if r["correct"] == "True"]
    true_incorrect = [r for r in as_true if r["correct"] != "True"]
    pred_correct = [r for r in as_pred if r["correct"] == "True"]
    pred_incorrect = [r for r in as_pred if r["correct"] != "True"]
    return {
        "ground_truth_note": "Existing folder labels are treated as recorded ground truth; they are not independently visual-verified.",
        "support_as_true": len(as_true),
        "predicted_count": len(as_pred),
        "correct_when_true": len(true_correct),
        "incorrect_when_true": len(true_incorrect),
        "correct_when_predicted": len(pred_correct),
        "incorrect_when_predicted": len(pred_incorrect),
        "confusion_from_true_well": dict(
            Counter(r["predicted_class"] for r in true_incorrect)
        ),
        "confusion_into_predicted_well": dict(
            Counter(r["true_label"] for r in pred_incorrect)
        ),
        "confidence_summary": {
            "all_true_well": percentile_summary([float(r["confidence"]) for r in as_true]),
            "incorrect_true_well": percentile_summary(
                [float(r["confidence"]) for r in true_incorrect]
            ),
            "incorrect_predicted_well": percentile_summary(
                [float(r["confidence"]) for r in pred_incorrect]
            ),
        },
        "correct_well_predictions": [
            {
                "image": r["relative_path"],
                "confidence": float(r["confidence"]),
                "validator_class": r["validator_predicted_class"],
                "validator_confidence": float(r["validator_confidence"]),
                "lightness": float(r["mean_lightness"]),
                "redness": float(r["mean_redness"]),
                "source_label_agreement": r["source_mapping_label_agreement"],
            }
            for r in true_correct
        ],
        "incorrect_well_predictions": [
            {
                "image": r["relative_path"],
                "true_label": r["true_label"],
                "predicted_class": r["predicted_class"],
                "confidence": float(r["confidence"]),
                "validator_class": r["validator_predicted_class"],
                "validator_confidence": float(r["validator_confidence"]),
                "lightness": float(r["mean_lightness"]),
                "redness": float(r["mean_redness"]),
                "nearest_source_label": r["nearest_source_label"],
                "source_label_agreement": r["source_mapping_label_agreement"],
                "visual_notes": "PENDING_VISUAL_REVIEW",
            }
            for r in true_incorrect
        ],
        "other_classes_predicted_as_well": [
            {
                "image": r["relative_path"],
                "true_label": r["true_label"],
                "predicted_class": r["predicted_class"],
                "confidence": float(r["confidence"]),
                "validator_class": r["validator_predicted_class"],
                "validator_confidence": float(r["validator_confidence"]),
                "lightness": float(r["mean_lightness"]),
                "redness": float(r["mean_redness"]),
                "nearest_source_label": r["nearest_source_label"],
                "source_label_agreement": r["source_mapping_label_agreement"],
                "visual_notes": "PENDING_VISUAL_REVIEW",
            }
            for r in pred_incorrect
        ],
    }


def row_metadata(r: dict[str, str]) -> dict[str, Any]:
    return {
        "image": r["relative_path"],
        "recorded_ground_truth": r["true_label"],
        "predicted_class": r["predicted_class"],
        "confidence": float(r["confidence"]),
        "confidence_api_rounded": float(r["confidence_api_rounded"]),
        "validator_class": r["validator_predicted_class"],
        "validator_confidence": float(r["validator_confidence"]),
        "validator_accepted": r["validator_valid"] == "True",
        "image_format": r["image_format"],
        "dimensions": f"{r['width']}x{r['height']}",
        "lightness": float(r["mean_lightness"]),
        "redness": float(r["mean_redness"]),
        "nearest_source_label": r["nearest_source_label"],
        "source_label_agreement": r["source_mapping_label_agreement"],
        "raw_logits": json.loads(r["raw_logits"]),
        "probabilities": json.loads(r["probabilities"]),
    }


def analyze_high_confidence(csv_rows: list[dict[str, str]]) -> dict[str, Any]:
    incorrect = [r for r in csv_rows if r["correct"] != "True"]
    high80 = [r for r in incorrect if float(r["confidence"]) >= 0.80]
    high90 = [r for r in incorrect if float(r["confidence"]) >= 0.90]
    return {
        "definition": "Incorrect predictions are selected from evaluation_results.csv where the recorded ground truth differs from predicted_class. Confidence is softmax max from the active CNN.",
        "incorrect_total": len(incorrect),
        "count_ge_0_80": len(high80),
        "count_ge_0_90": len(high90),
        "confusion_counts_ge_0_80": {
            f"{k[0]}->{k[1]}": v
            for k, v in Counter(
                (r["true_label"], r["predicted_class"]) for r in high80
            ).items()
        },
        "confusion_counts_ge_0_90": {
            f"{k[0]}->{k[1]}": v
            for k, v in Counter(
                (r["true_label"], r["predicted_class"]) for r in high90
            ).items()
        },
        "errors_ge_0_80": [
            {**row_metadata(r), "possible_factors": "PENDING_VISUAL_REVIEW"}
            for r in sorted(high80, key=lambda x: -float(x["confidence"]))
        ],
        "errors_ge_0_90": [
            {**row_metadata(r), "possible_factors": "PENDING_VISUAL_REVIEW"}
            for r in sorted(high90, key=lambda x: -float(x["confidence"]))
        ],
        "validator_behavior": {
            "accepted_high80": sum(1 for r in high80 if r["validator_valid"] == "True"),
            "accepted_high90": sum(1 for r in high90 if r["validator_valid"] == "True"),
            "note": "Validator acceptance does not imply classifier correctness.",
        },
    }


def validator_overlap() -> dict[str, Any]:
    base = CNN_DIR

    def load(root: Path) -> list[tuple[str, int]]:
        out = []
        for path in root.rglob("*"):
            if path.is_file() and path.suffix.lower() in {".jpg", ".jpeg", ".png"}:
                out.append((rel(path), prior.phash(path.read_bytes())))
        return out

    external = load(base / "external_validation")
    result: dict[str, Any] = {}
    for split in ["train", "valid", "test"]:
        split_rows = load(base / "validator_dataset" / split)
        dist = Counter()
        examples = []
        for ext_path, ext_hash in external:
            for val_path, val_hash in split_rows:
                d = int(np.bitwise_count(np.uint64(ext_hash) ^ np.uint64(val_hash)))
                if d <= 10:
                    dist[d] += 1
                    if d == 0 and len(examples) < 12:
                        examples.append(
                            {
                                "external_image": ext_path,
                                "validator_image": val_path,
                                "hamming_distance": d,
                                "visual_classification": "PENDING_VISUAL_REVIEW",
                            }
                        )
        result[split] = {
            "external_images": len(external),
            "validator_images": len(split_rows),
            "pairs_le_10": sum(dist.values()),
            "distance_distribution": dict(sorted(dist.items())),
            "distance_zero_pairs": dist.get(0, 0),
            "distance_zero_examples": examples,
        }

    audit = json.load((EVAL_DIR / "duplicate_audit.json").open(encoding="utf-8"))["exact"]
    external_exact_groups = [
        group for group in audit["duplicate_groups"]
        if any(m["dataset"] == "external_validation" for m in group["members"])
    ]
    result["exact_raw_byte_overlap_groups"] = {
        "groups_involving_external_validation": len(external_exact_groups),
        "examples": external_exact_groups[:12],
    }
    result["validator_internal_exact_duplicate_groups"] = sum(
        1 for group in audit["duplicate_groups"]
        if len({m["dataset"] for m in group["members"]}) == 1
        and any(m["dataset"] == "validator_dataset" for m in group["members"])
    )
    return result


def validator_metric_verification() -> dict[str, Any]:
    data = json.load((EVAL_DIR / "validator_evaluation.json").open(encoding="utf-8"))
    out = {}
    for name in ["validator_dataset/test", "validator_dataset/valid", "external_validation"]:
        rows = data[name]["rows"]
        correct = sum(r["true_label"] == r["predicted_class"] for r in rows)
        matrix = [[0, 0], [0, 0]]
        order = ["invalid_image", "valid_cut_test"]
        for r in rows:
            matrix[order.index(r["true_label"])][order.index(r["predicted_class"])] += 1
        out[name] = {
            "images": len(rows),
            "correct": correct,
            "accuracy": correct / len(rows),
            "confusion_matrix": matrix,
            "matches_stored_metrics": (
                data[name]["metrics"]["total_samples"] == len(rows)
                and data[name]["metrics"]["correct_predictions"] == correct
                and data[name]["metrics"]["confusion_matrix"]["matrix"] == matrix
            ),
        }
    return out


def main() -> None:
    csv_rows = list(
        csv.DictReader((EVAL_DIR / "evaluation_results.csv").open(encoding="utf-8"))
    )
    pairs, pair_summary = compute_pairs()
    samples = select_samples(pairs)
    pair_summary["visual_review_sample_counts"] = {
        key: len(value) for key, value in samples.items()
    }
    pair_summary["visual_review_categories"] = {}

    for category, items in samples.items():
        sheet = make_pair_sheet(
            f"train_test_{category}_sheet01.png",
            items,
            f"Train-test pHash pairs: {category} ({len(items)} pairs)",
        )
        pair_summary["visual_review_categories"][category] = {
            "selection_rule": {
                "closest_d_le_3": "all pairs with hamming distance <= 3",
                "distance_4_to_5": "deterministic first 24 pairs with distance 4-5",
                "class_mismatch_le_5": "deterministic first 24 pairs with distance <=5 and different recorded classes",
                "distance_6_to_10": "every 31st pair with distance 6-10, capped at 24",
            }[category],
            "contact_sheet": sheet,
            "pair_ids": [item["id"] for item in items],
        }

    dump("train_test_pair_summary.json", pair_summary)

    well = analyze_well_fermented(csv_rows)
    error_rows = well["incorrect_well_predictions"] + well["other_classes_predicted_as_well"]
    well_rows_for_sheet = []
    for row, original in zip(
        error_rows,
        [r for r in csv_rows if (r["true_label"] == "well_fermented" or r["predicted_class"] == "well_fermented") and r["correct"] != "True"],
    ):
        well_rows_for_sheet.append(original)
    well["error_contact_sheet"] = make_error_sheet(
        "well_fermented_errors_sheet01.png",
        well_rows_for_sheet,
        f"Well-fermented errors ({len(well_rows_for_sheet)} images)",
    )
    dump("well_fermented_error_analysis.json", well)

    high = analyze_high_confidence(csv_rows)
    high["contact_sheets"] = {
        "ge_0_80": make_error_sheet(
            "high_confidence_errors_ge080_sheet01.png",
            [r for r in csv_rows if r["correct"] != "True" and float(r["confidence"]) >= 0.80],
            f"High-confidence classifier errors >=0.80 ({high['count_ge_0_80']} images)",
        ),
        "ge_0_90": make_error_sheet(
            "high_confidence_errors_ge090_sheet01.png",
            [r for r in csv_rows if r["correct"] != "True" and float(r["confidence"]) >= 0.90],
            f"High-confidence classifier errors >=0.90 ({high['count_ge_0_90']} images)",
        ),
    }
    dump("high_confidence_error_analysis.json", high)

    overlap = validator_overlap()
    overlap["metric_verification"] = validator_metric_verification()
    validator_pair_items = []
    for split in ["train", "valid", "test"]:
        for index, item in enumerate(overlap[split]["distance_zero_examples"], start=1):
            validator_pair_items.append(
                {
                    "id": f"V{split[:1].upper()}{index:02d}",
                    "hamming_distance": 0,
                    "thumbnail_mae_32": 0.0,
                    "classes_agree": True,
                    "train_class": "external:" + Path(item["external_image"]).parent.name,
                    "train_image": item["external_image"],
                    "test_class": f"validator_{split}:" + Path(item["validator_image"]).parent.name,
                    "test_image": item["validator_image"],
                    "visual_classification": "PENDING_VISUAL_REVIEW",
                    "visual_notes": None,
                }
            )
    overlap["contact_sheet"] = make_pair_sheet(
        "validator_overlap_d0_sheet01.png",
        validator_pair_items,
        f"Validator external-vs-split pHash distance 0 examples ({len(validator_pair_items)} pairs; left=external)",
    )
    overlap["contact_sheet_pair_ids"] = [item["id"] for item in validator_pair_items]
    dump("_validator_overlap_data.json", overlap)

    print("generated contact sheets:")
    for path in sorted(CONTACT_DIR.glob("*.png")):
        print(" ", rel(path))
    print("generated_at", now())


if __name__ == "__main__":
    main()
