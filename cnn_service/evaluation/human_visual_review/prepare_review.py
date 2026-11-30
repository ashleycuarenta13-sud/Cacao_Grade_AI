from __future__ import annotations

import csv
import hashlib
import json
import math
import sys
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from sklearn.metrics import accuracy_score, f1_score, precision_recall_fscore_support

ROOT = Path.cwd().resolve()
EVAL = ROOT / "cnn_service" / "evaluation"
TARGET = EVAL / "human_visual_review"
CONTACT = TARGET / "contact_sheets"
NEAR = EVAL / "near_duplicate_review"
CNN = ROOT / "cnn_service"

sys.path.insert(0, str(EVAL))
sys.path.insert(0, str(NEAR))
import run_evaluation as prior  # noqa: E402
import investigate as inv  # noqa: E402

CLASSES = ["unfermented", "partially_fermented", "well_fermented", "over_fermented"]
IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png"}


def now() -> str:
    return datetime.now(timezone.utc).isoformat()


def rel(path: Path) -> str:
    return str(path.relative_to(ROOT)).replace("/", "\\")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def snapshot(paths: list[Path]) -> dict[str, dict]:
    out = {}
    for path in sorted(paths):
        stat = path.stat()
        out[rel(path)] = {
            "sha256": sha256_file(path),
            "size_bytes": stat.st_size,
            "mtime_ns": stat.st_mtime_ns,
        }
    return out


def load_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path: Path, payload) -> None:
    with path.open("w", encoding="utf-8", newline="\n") as handle:
        json.dump(payload, handle, indent=2, ensure_ascii=False)
        handle.write("\n")


def write_text(path: Path, text: str) -> None:
    with path.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


def write_csv(path: Path, fieldnames: list[str], rows: list[dict]) -> None:
    with path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames, extrasaction="raise")
        writer.writeheader()
        for row in rows:
            writer.writerow({key: row.get(key, "") for key in fieldnames})


def hamming(a: int, b: int) -> int:
    return int(np.bitwise_count(np.uint64(a) ^ np.uint64(b)))


def font(size: int, bold: bool = False):
    names = (
        ["segoeuib.ttf", "segoeui.ttf", "arialbd.ttf", "arial.ttf", "consolab.ttf", "consola.ttf"]
        if bold
        else ["segoeui.ttf", "arial.ttf", "consola.ttf"]
    )
    for name in names:
        candidate = Path("C:/Windows/Fonts") / name
        if candidate.exists():
            return ImageFont.truetype(str(candidate), size)
    return ImageFont.load_default()


def clip(text, width: int) -> str:
    text = str(text)
    return text if len(text) <= width else text[: width - 3] + "..."


def short_class(value: str) -> str:
    return {
        "unfermented": "unferm",
        "partially_fermented": "partial",
        "well_fermented": "well",
        "over_fermented": "over",
        "invalid_image": "invalid",
        "valid_cut_test": "valid",
    }.get(value, value)


def draw_pair_sheet(name: str, entries: list[dict], title: str) -> str:
    small = font(10)
    heading = font(15, bold=True)
    tile_w, tile_h, thumb, cols = 390, 244, 160, 2
    rows = math.ceil(len(entries) / cols)
    canvas = Image.new("RGB", (cols * tile_w + 20, rows * tile_h + 48), (246, 246, 246))
    draw = ImageDraw.Draw(canvas)
    draw.text((10, 10), clip(title, 110), fill=(0, 0, 0), font=heading)
    for index, entry in enumerate(entries):
        row, col = divmod(index, cols)
        x0 = 10 + col * tile_w
        y0 = 40 + row * tile_h
        draw.rectangle(
            [x0, y0, x0 + tile_w - 10, y0 + tile_h - 8],
            outline=(175, 175, 175),
            width=1,
        )
        for side, path_key, label_key in [
            (0, "left_path", "left_label"),
            (1, "right_path", "right_label"),
        ]:
            ix = x0 + 6 + side * 190
            draw.text((ix, y0 + 4), clip(entry[label_key], 27), fill=(0, 0, 0), font=small)
            with Image.open(ROOT / entry[path_key]) as image:
                thumb_img = image.convert("RGB").resize((thumb, thumb), Image.Resampling.LANCZOS)
            canvas.paste(thumb_img, (ix, y0 + 22))
            draw.rectangle(
                [ix, y0 + 22, ix + thumb - 1, y0 + 21 + thumb],
                outline=(0, 0, 0),
                width=1,
            )
        draw.text((x0 + 6, y0 + 188), clip(entry["header"], 62), fill=(0, 0, 0), font=small)
        draw.text((x0 + 6, y0 + 204), clip(entry["footer1"], 62), fill=(0, 0, 0), font=small)
        draw.text((x0 + 6, y0 + 220), clip(entry["footer2"], 62), fill=(0, 0, 0), font=small)
    path = CONTACT / name
    canvas.save(path)
    return rel(path)


def draw_image_sheet(name: str, entries: list[dict], title: str) -> str:
    small = font(10)
    heading = font(15, bold=True)
    tile_w, tile_h, thumb, cols = 235, 252, 190, 4
    rows = math.ceil(len(entries) / cols)
    canvas = Image.new("RGB", (cols * tile_w + 20, rows * tile_h + 48), (246, 246, 246))
    draw = ImageDraw.Draw(canvas)
    draw.text((10, 10), clip(title, 110), fill=(0, 0, 0), font=heading)
    for index, entry in enumerate(entries):
        row, col = divmod(index, cols)
        x0 = 10 + col * tile_w
        y0 = 40 + row * tile_h
        draw.rectangle(
            [x0, y0, x0 + tile_w - 10, y0 + tile_h - 8],
            outline=(175, 175, 175),
            width=1,
        )
        with Image.open(ROOT / entry["path"]) as image:
            thumb_img = image.convert("RGB").resize((thumb, thumb), Image.Resampling.LANCZOS)
        canvas.paste(thumb_img, (x0 + 5, y0 + 5))
        draw.rectangle(
            [x0 + 5, y0 + 5, x0 + 4 + thumb, y0 + 4 + thumb],
            outline=(0, 0, 0),
            width=1,
        )
        draw.text((x0 + 5, y0 + 199), clip(entry["line1"], 34), fill=(0, 0, 0), font=small)
        draw.text((x0 + 5, y0 + 213), clip(entry["line2"], 34), fill=(0, 0, 0), font=small)
        draw.text((x0 + 5, y0 + 227), clip(entry["line3"], 34), fill=(0, 0, 0), font=small)
        draw.text((x0 + 5, y0 + 241), clip(entry["line4"], 34), fill=(0, 0, 0), font=small)
    path = CONTACT / name
    canvas.save(path)
    return rel(path)


def chunked(items: list, size: int):
    for start in range(0, len(items), size):
        yield items[start : start + size]


def assign_sheet_names(keys: list[str], prefix: str, size: int) -> tuple[dict[str, str], list[str]]:
    path_map: dict[str, str] = {}
    names: list[str] = []
    for index, part in enumerate(chunked(keys, size), start=1):
        name = f"{prefix}_sheet{index:02d}.png"
        names.append(name)
        for key in part:
            path_map[key] = name
    return path_map, names


def sheet_ref(name: str) -> str:
    return rel(CONTACT / name)


# Integrity snapshots before creating any new file.
pre_existing_paths = sorted(
    p for p in EVAL.rglob("*") if p.is_file() and TARGET not in p.parents
)
model_files = [
    CNN / "model" / "cacao_model.onnx",
    CNN / "model" / "cut_test_validator_candidate.onnx",
]
pre_snapshot = snapshot(pre_existing_paths)
pre_model_snapshot = snapshot(model_files)

TARGET.mkdir(parents=True, exist_ok=True)
CONTACT.mkdir(parents=True, exist_ok=True)

# Load prior evidence.
results_rows = list(csv.DictReader((EVAL / "evaluation_results.csv").open(encoding="utf-8")))
by_path = {row["relative_path"]: row for row in results_rows}
cm = load_json(EVAL / "confusion_matrix.json")
pcm = load_json(EVAL / "per_class_metrics.json")
summary = load_json(EVAL / "evaluation_summary.json")
confidence = load_json(EVAL / "confidence_analysis.json")
model_ident = load_json(EVAL / "model_identification.json")
near_summary = load_json(NEAR / "train_test_pair_summary.json")
well_json = load_json(NEAR / "well_fermented_error_analysis.json")
high_json = load_json(NEAR / "high_confidence_error_analysis.json")

# Independent metric verification from the raw CSV.
y_true = [row["true_label"] for row in results_rows]
y_pred = [row["predicted_class"] for row in results_rows]
matrix = [[0 for _ in CLASSES] for _ in CLASSES]
for row in results_rows:
    matrix[CLASSES.index(row["true_label"])][CLASSES.index(row["predicted_class"])] += 1
precision, recall, f1, support = precision_recall_fscore_support(
    y_true, y_pred, labels=CLASSES, zero_division=0
)
per_class_ok = all(
    pcm[c]["sample_count"] == int(s)
    and abs(pcm[c]["precision"] - float(p)) < 1e-12
    and abs(pcm[c]["recall"] - float(r)) < 1e-12
    and abs(pcm[c]["f1_score"] - float(f)) < 1e-12
    for c, p, r, f, s in zip(CLASSES, precision, recall, f1, support)
)
incorrect = [row for row in results_rows if row["correct"] != "True"]
high80 = [row for row in incorrect if float(row["confidence"]) >= 0.80]
high90 = [row for row in incorrect if float(row["confidence"]) >= 0.90]
accuracy_recomputed = accuracy_score(y_true, y_pred)
macro_f1_recomputed = f1_score(
    y_true, y_pred, labels=CLASSES, average="macro", zero_division=0
)

verification = {
    "rows": len(results_rows),
    "confusion_matrix_recomputed": matrix,
    "confusion_matrix_stored": cm["matrix"],
    "confusion_matrix_match": matrix == cm["matrix"],
    "accuracy_recomputed": accuracy_recomputed,
    "accuracy_stored": summary["primary_metrics"]["accuracy"],
    "accuracy_match": abs(accuracy_recomputed - summary["primary_metrics"]["accuracy"]) < 1e-12,
    "macro_f1_recomputed": macro_f1_recomputed,
    "macro_f1_stored": summary["primary_metrics"]["macro_f1_score"],
    "macro_f1_match": abs(macro_f1_recomputed - summary["primary_metrics"]["macro_f1_score"]) < 1e-12,
    "per_class_metrics_match": per_class_ok,
    "incorrect_predictions": len(incorrect),
    "high_confidence_errors_ge_080": len(high80),
    "high_confidence_errors_ge_090": len(high90),
    "confidence_analysis_match": (
        confidence["high_confidence_incorrect_ge_0_80"] == len(high80)
        and confidence["high_confidence_incorrect_ge_0_90"] == len(high90)
    ),
    "active_classifier_sha256_actual": sha256_file(model_files[0]),
    "active_classifier_sha256_stored": model_ident["active_classifier"]["onnx"]["sha256"],
    "active_classifier_hash_match": (
        sha256_file(model_files[0])
        == model_ident["active_classifier"]["onnx"]["sha256"].lower()
    ),
    "active_validator_sha256_actual": sha256_file(model_files[1]),
    "active_validator_sha256_stored": model_ident["active_validator"]["onnx"]["sha256"],
    "active_validator_hash_match": (
        sha256_file(model_files[1])
        == model_ident["active_validator"]["onnx"]["sha256"].lower()
    ),
}

# Similarity pairs at <=5 from the prior reproducible pHash computation.
all_pairs, _ = inv.compute_pairs()
pairs_le5 = [p for p in all_pairs if p["hamming_distance"] <= 5]
closest_pairs = sorted(
    [p for p in pairs_le5 if p["hamming_distance"] <= 3],
    key=lambda p: (p["hamming_distance"], p["id"]),
)
mismatch_pairs = sorted(
    [p for p in pairs_le5 if not p["classes_agree"]],
    key=lambda p: (p["hamming_distance"], p["id"]),
)
same_class_45 = sorted(
    [p for p in pairs_le5 if 4 <= p["hamming_distance"] <= 5 and p["classes_agree"]],
    key=lambda p: (p["hamming_distance"], p["id"]),
)
assert len(all_pairs) == near_summary["verification"]["pairs_at_or_below_threshold"] == 2086
assert len(pairs_le5) == 122
assert len({p["id"] for p in closest_pairs + mismatch_pairs + same_class_45}) == len(pairs_le5)

# Validator overlap recomputation from existing image bytes and prior audit.
def load_images(root: Path) -> list[dict]:
    out = []
    for path in sorted(root.rglob("*")):
        if path.is_file() and path.suffix.lower() in IMAGE_SUFFIXES:
            data = path.read_bytes()
            out.append(
                {
                    "path": rel(path),
                    "class": path.parent.name,
                    "sha256": hashlib.sha256(data).hexdigest(),
                    "phash": prior.phash(data),
                }
            )
    return out


external_images = load_images(CNN / "external_validation")
validator_splits = {
    split: load_images(CNN / "validator_dataset" / split)
    for split in ["train", "valid", "test"]
}
audit = load_json(EVAL / "duplicate_audit.json")
exact_groups_by_path = defaultdict(list)
for group in audit["exact"]["duplicate_groups"]:
    for member in group["members"]:
        exact_groups_by_path[member["path"]].append(group)

validator_phash_pairs = []
for split in ["train", "valid", "test"]:
    split_counter = 0
    for ext in external_images:
        for val in validator_splits[split]:
            distance = hamming(ext["phash"], val["phash"])
            if distance > 10:
                continue
            split_counter += 1
            groups = exact_groups_by_path.get(ext["path"], [])
            validator_phash_pairs.append(
                {
                    "candidate_id": f"VP-{split[:1].upper()}-{split_counter:03d}",
                    "split": split,
                    "external_path": ext["path"],
                    "external_class": ext["class"],
                    "validator_path": val["path"],
                    "validator_class": val["class"],
                    "phash_distance": distance,
                    "raw_byte_exact_external_validator": ext["sha256"] == val["sha256"],
                    "external_exact_source_group_count": len(groups),
                    "external_exact_source_group_sha256s": ";".join(
                        group["sha256"] for group in groups
                    ),
                }
            )
validator_phash_pairs.sort(
    key=lambda p: (
        ["train", "valid", "test"].index(p["split"]),
        p["phash_distance"],
        p["external_path"],
        p["validator_path"],
    )
)

validator_exact_source_rows = []
external_by_path = {item["path"]: item for item in external_images}
for group in audit["exact"]["duplicate_groups"]:
    external_members = [
        member for member in group["members"] if member["dataset"] == "external_validation"
    ]
    if not external_members:
        continue
    for ext_member in external_members:
        source_members = [
            member for member in group["members"] if member["path"] != ext_member["path"]
        ]
        if not source_members:
            continue
        source_members.sort(
            key=lambda member: (
                0 if member["dataset"] == "CacaoFermentations_dataset" else 1,
                member["path"],
            )
        )
        source = source_members[0]
        ext_item = external_by_path.get(ext_member["path"])
        source_item = None
        source_path = ROOT / source["path"]
        if source_path.exists():
            data = source_path.read_bytes()
            source_item = {
                "sha256": hashlib.sha256(data).hexdigest(),
                "phash": prior.phash(data),
            }
        distance = (
            hamming(ext_item["phash"], source_item["phash"])
            if ext_item and source_item
            else None
        )
        validator_exact_source_rows.append(
            {
                "candidate_id": f"VE-{len(validator_exact_source_rows) + 1:03d}",
                "external_path": ext_member["path"],
                "external_class": ext_member["class"],
                "source_path": source["path"],
                "source_dataset": source["dataset"],
                "source_class": source["class"],
                "sha256": group["sha256"],
                "phash_distance": distance,
                "raw_byte_exact": (
                    ext_item is not None
                    and source_item is not None
                    and ext_item["sha256"] == source_item["sha256"]
                ),
                "related_source_count": len(source_members),
            }
        )

# Sheet assignments.
closest_sheet_map, closest_sheet_names = assign_sheet_names(
    [pair["id"] for pair in closest_pairs], "similarity_closest_pairs", 20
)
mismatch_sheet_map, mismatch_sheet_names = assign_sheet_names(
    [pair["id"] for pair in mismatch_pairs], "similarity_class_mismatch", 20
)
same45_sheet_map, same45_sheet_names = assign_sheet_names(
    [pair["id"] for pair in same_class_45], "similarity_same_class_d4_d5", 20
)
validator_phash_sheet_map, validator_phash_sheet_names = assign_sheet_names(
    [pair["candidate_id"] for pair in validator_phash_pairs], "validator_phash_pairs", 24
)
validator_exact_sheet_map, validator_exact_sheet_names = assign_sheet_names(
    [row["candidate_id"] for row in validator_exact_source_rows],
    "validator_exact_source_overlap",
    30,
)
well_error_sheet_name = "well_fermented_errors_sheet01.png"
high_error_sheet_name = "high_confidence_errors_sheet01.png"

# Deduplicated inventory construction.
items: dict[str, dict] = {}
P1_REASONS = {
    "closest_pair_d<=3",
    "high_confidence_ge_0.90",
    "validator_phash_d0",
    "validator_exact_raw_byte_source_overlap",
}
P2_REASONS = {
    "class_mismatch_pair_d<=5",
    "well_fermented_error",
    "high_confidence_ge_0.80",
}


def priority_for(reasons) -> str:
    reasons = set(reasons)
    if reasons & P1_REASONS:
        return "P1"
    if reasons & P2_REASONS:
        return "P2"
    return "P3"


def get_item(
    path: str,
    dataset: str = "",
    recorded_class: str = "",
    predicted_class: str = "",
    confidence_value: str = "",
) -> dict:
    if path not in items:
        row = by_path.get(path)
        items[path] = {
            "review_id": f"RV-{len(items) + 1:04d}",
            "primary_image_path": path,
            "primary_filename": Path(path).name,
            "source_dataset_or_split": dataset or (row["dataset"] if row else ""),
            "recorded_class": recorded_class or (row["true_label"] if row else ""),
            "predicted_class": predicted_class or (row["predicted_class"] if row else ""),
            "confidence": confidence_value or (row["confidence"] if row else ""),
            "reasons": set(),
            "categories": set(),
            "related_images": [],
            "distances": [],
            "contact_sheets": set(),
        }
    return items[path]


def add_reason(
    item: dict,
    reason: str,
    category: str,
    related: str = "",
    distance=None,
    sheet: str = "",
) -> None:
    item["reasons"].add(reason)
    item["categories"].add(category)
    if related and related not in item["related_images"]:
        item["related_images"].append(related)
    if distance is not None and distance not in item["distances"]:
        item["distances"].append(distance)
    if sheet:
        item["contact_sheets"].add(sheet)


def pair_reasons(pair: dict) -> list[str]:
    reasons = []
    if pair["hamming_distance"] <= 3:
        reasons.append("closest_pair_d<=3")
    if not pair["classes_agree"]:
        reasons.append("class_mismatch_pair_d<=5")
    if 4 <= pair["hamming_distance"] <= 5 and pair["classes_agree"]:
        reasons.append("similar_pair_d4_d5_same_class")
    return reasons


def computational_class(pair: dict) -> str:
    if pair["exact_byte_duplicate"]:
        return "Confirmed exact duplicate"
    if pair["same_nearest_source"] or (
        pair["hamming_distance"] <= 3 and pair["thumbnail_mae_32"] <= 0.02
    ):
        return "Strong near-duplicate candidate"
    if pair["hamming_distance"] <= 5 and pair["thumbnail_mae_32"] <= 0.12:
        return "Numerically similar (visual unverified)"
    return "Uncertain"


similarity_rows = []
for pair in pairs_le5:
    test_item = get_item(pair["test_image"])
    reasons = pair_reasons(pair)
    sheets = []
    if pair["id"] in closest_sheet_map:
        sheets.append(sheet_ref(closest_sheet_map[pair["id"]]))
    if pair["id"] in mismatch_sheet_map:
        sheets.append(sheet_ref(mismatch_sheet_map[pair["id"]]))
    if pair["id"] in same45_sheet_map:
        sheets.append(sheet_ref(same45_sheet_map[pair["id"]]))
    for reason in reasons:
        add_reason(test_item, reason, "similarity_pair", pair["train_image"], pair["hamming_distance"])
    for sheet in sheets:
        test_item["contact_sheets"].add(sheet)
    test_row = by_path.get(pair["test_image"], {})
    similarity_rows.append(
        {
            "review_id": test_item["review_id"],
            "pair_id": pair["id"],
            "test_image_path": pair["test_image"],
            "recorded_class": pair["test_class"],
            "predicted_class": test_row.get("predicted_class", ""),
            "confidence": test_row.get("confidence", ""),
            "test_prediction_correct": test_row.get("correct", ""),
            "train_image_path": pair["train_image"],
            "train_recorded_class": pair["train_class"],
            "phash_distance": pair["hamming_distance"],
            "thumbnail_mae_32": f"{pair['thumbnail_mae_32']:.6f}",
            "classes_agree": pair["classes_agree"],
            "exact_byte_duplicate": pair["exact_byte_duplicate"],
            "same_nearest_source": pair["same_nearest_source"],
            "review_reason": ";".join(reasons),
            "review_priority": priority_for(reasons),
            "computational_similarity_class": computational_class(pair),
            "contact_sheets": ";".join(sheets),
            "visual_assessment": "Not reviewed",
        }
    )

well_rows = []
well_entries = well_json["incorrect_well_predictions"] + well_json["other_classes_predicted_as_well"]
well_entries.sort(key=lambda entry: -float(entry["confidence"]))
for entry in well_entries:
    path = entry["image"]
    item = get_item(path)
    direction = (
        "false_negative_true_well"
        if entry["true_label"] == "well_fermented"
        else "false_positive_predicted_well"
    )
    neighbor = (
        entry["predicted_class"]
        if direction.startswith("false_negative")
        else entry["true_label"]
    )
    reason = "well_fermented_error"
    add_reason(item, reason, "well_fermented", "", None, sheet_ref(well_error_sheet_name))
    csv_row = by_path.get(path, {})
    well_rows.append(
        {
            "review_id": item["review_id"],
            "image_path": path,
            "recorded_class": entry["true_label"],
            "predicted_class": entry["predicted_class"],
            "confidence": csv_row.get("confidence", str(entry["confidence"])),
            "error_direction": direction,
            "neighboring_fermentation_class": neighbor,
            "validator_class": entry["validator_class"],
            "validator_confidence": f"{entry['validator_confidence']:.17g}",
            "image_lightness": csv_row.get("mean_lightness", str(entry["lightness"])),
            "image_redness": csv_row.get("mean_redness", str(entry["redness"])),
            "nearest_source_label": entry["nearest_source_label"],
            "source_label_agreement": entry["source_label_agreement"],
            "review_reason": reason,
            "review_priority": priority_for(item["reasons"]),
            "contact_sheet": sheet_ref(well_error_sheet_name),
            "visual_assessment": "Not reviewed",
        }
    )

high_rows = []
for entry in sorted(high_json["errors_ge_0_80"], key=lambda entry: -float(entry["confidence"])):
    path = entry["image"]
    item = get_item(path)
    reason = (
        "high_confidence_ge_0.90"
        if float(entry["confidence"]) >= 0.90
        else "high_confidence_ge_0.80"
    )
    add_reason(item, reason, "high_confidence", "", None, sheet_ref(high_error_sheet_name))
    csv_row = by_path.get(path, {})
    high_rows.append(
        {
            "review_id": item["review_id"],
            "image_path": path,
            "recorded_class": entry["recorded_ground_truth"],
            "predicted_class": entry["predicted_class"],
            "confidence": csv_row.get("confidence", str(entry["confidence"])),
            "confidence_api_rounded": f"{entry['confidence_api_rounded']:.17g}",
            "threshold_group": (
                ">=0.90" if float(entry["confidence"]) >= 0.90 else ">=0.80 and <0.90"
            ),
            "validator_class": entry["validator_class"],
            "validator_confidence": f"{entry['validator_confidence']:.17g}",
            "validator_accepted": entry["validator_accepted"],
            "image_format": entry["image_format"],
            "dimensions": entry["dimensions"],
            "image_lightness": csv_row.get("mean_lightness", str(entry["lightness"])),
            "image_redness": csv_row.get("mean_redness", str(entry["redness"])),
            "source_label_agreement": entry["source_label_agreement"],
            "review_reason": reason,
            "review_priority": priority_for(item["reasons"]),
            "contact_sheet": sheet_ref(high_error_sheet_name),
            "visual_assessment": "Not reviewed",
        }
    )

validator_rows = []
for pair in validator_phash_pairs:
    item = get_item(pair["external_path"], "external_validation", pair["external_class"])
    reasons = [
        "validator_phash_d0" if pair["phash_distance"] == 0 else "validator_phash_d1_to_d10"
    ]
    if pair["external_exact_source_group_count"]:
        reasons.append("validator_exact_raw_byte_source_overlap")
    sheet = sheet_ref(validator_phash_sheet_map[pair["candidate_id"]])
    for reason in reasons:
        add_reason(item, reason, "validator_overlap", pair["validator_path"], pair["phash_distance"], sheet)
    validator_rows.append(
        {
            "review_id": item["review_id"],
            "candidate_id": pair["candidate_id"],
            "external_image_path": pair["external_path"],
            "external_recorded_class": pair["external_class"],
            "validator_split": pair["split"],
            "related_validator_image_path": pair["validator_path"],
            "validator_recorded_class": pair["validator_class"],
            "predicted_class": "",
            "confidence": "",
            "phash_distance": pair["phash_distance"],
            "evidence_exact_raw_byte_external_validator": pair["raw_byte_exact_external_validator"],
            "evidence_exact_raw_byte_source_overlap": bool(pair["external_exact_source_group_count"]),
            "exact_source_group_sha256s": pair["external_exact_source_group_sha256s"],
            "evidence_previously_known_overlap": True,
            "evidence_unverified_visual_similarity": "Unverified - not reviewed",
            "review_reason": ";".join(reasons),
            "review_priority": priority_for(set(reasons)),
            "contact_sheet": sheet,
            "visual_assessment": "Not reviewed",
        }
    )

for row in validator_exact_source_rows:
    item = get_item(row["external_path"], "external_validation", row["external_class"])
    reasons = ["validator_exact_raw_byte_source_overlap"]
    if row["phash_distance"] == 0:
        reasons.append("validator_phash_d0")
    sheet = sheet_ref(validator_exact_sheet_map[row["candidate_id"]])
    for reason in reasons:
        add_reason(item, reason, "validator_overlap", row["source_path"], row["phash_distance"], sheet)
    validator_rows.append(
        {
            "review_id": item["review_id"],
            "candidate_id": row["candidate_id"],
            "external_image_path": row["external_path"],
            "external_recorded_class": row["external_class"],
            "validator_split": "exact_source:" + row["source_dataset"],
            "related_validator_image_path": row["source_path"],
            "validator_recorded_class": row["source_class"],
            "predicted_class": "",
            "confidence": "",
            "phash_distance": row["phash_distance"] if row["phash_distance"] is not None else "",
            "evidence_exact_raw_byte_external_validator": "",
            "evidence_exact_raw_byte_source_overlap": row["raw_byte_exact"],
            "exact_source_group_sha256s": row["sha256"],
            "evidence_previously_known_overlap": True,
            "evidence_unverified_visual_similarity": "Unverified - not reviewed",
            "review_reason": ";".join(reasons),
            "review_priority": priority_for(set(reasons)),
            "contact_sheet": sheet,
            "visual_assessment": "Not reviewed",
        }
    )

inventory_rows = []
for item in sorted(items.values(), key=lambda item: item["review_id"]):
    reasons = sorted(item["reasons"])
    inventory_rows.append(
        {
            "review_id": item["review_id"],
            "primary_image_path": item["primary_image_path"],
            "primary_filename": item["primary_filename"],
            "source_dataset_or_split": item["source_dataset_or_split"],
            "recorded_class": item["recorded_class"],
            "predicted_class": item["predicted_class"],
            "confidence": item["confidence"],
            "related_images": ";".join(item["related_images"]),
            "phash_distances": ";".join(str(distance) for distance in sorted(set(item["distances"]))),
            "review_reasons": ";".join(reasons),
            "review_categories": ";".join(sorted(item["categories"])),
            "review_priority": priority_for(item["reasons"]),
            "contact_sheets": ";".join(sorted(item["contact_sheets"])),
            "visual_review_status": "Not reviewed",
            "visual_conclusion": "",
            "reviewer_notes": "",
        }
    )

# Contact sheets generated from the same rows used in the CSVs.
sheet_paths: list[str] = []
pair_entry_map: dict[str, list[dict]] = {}
for pair in pairs_le5:
    test_row = by_path.get(pair["test_image"], {})
    base = {
        "left_path": pair["train_image"],
        "right_path": pair["test_image"],
        "left_label": "L TRAIN rec: " + short_class(pair["train_class"]),
        "right_label": "R TEST rec: " + short_class(pair["test_class"]),
        "footer1": "L TRAIN " + pair["train_class"],
        "footer2": (
            "R TEST "
            + pair["test_class"]
            + " pred "
            + test_row.get("predicted_class", "n/a")
            + " conf "
            + test_row.get("confidence", "n/a")[:6]
        ),
    }
    review_id = items[pair["test_image"]]["review_id"]
    if pair["id"] in closest_sheet_map:
        pair_entry_map.setdefault(closest_sheet_map[pair["id"]], []).append(
            {
                **base,
                "key": pair["id"],
                "header": f"{review_id} | {pair['id']} | d={pair['hamming_distance']} | closest",
            }
        )
    if pair["id"] in mismatch_sheet_map:
        pair_entry_map.setdefault(mismatch_sheet_map[pair["id"]], []).append(
            {
                **base,
                "key": pair["id"],
                "header": f"{review_id} | {pair['id']} | d={pair['hamming_distance']} | class mismatch",
            }
        )
    if pair["id"] in same45_sheet_map:
        pair_entry_map.setdefault(same45_sheet_map[pair["id"]], []).append(
            {
                **base,
                "key": pair["id"],
                "header": f"{review_id} | {pair['id']} | d={pair['hamming_distance']} | same class d4-5",
            }
        )

for name in closest_sheet_names + mismatch_sheet_names + same45_sheet_names:
    entries = pair_entry_map[name]
    sheet_paths.append(
        draw_pair_sheet(
            name,
            entries,
            name.replace("_", " ") + " - visual aid only; no conclusion prefilled",
        )
    )

well_entries_for_sheet = [
    {
        "path": row["image_path"],
        "line1": f"{row['review_id']} rec={short_class(row['recorded_class'])} pred={short_class(row['predicted_class'])}",
        "line2": f"conf={float(row['confidence']):.4f} dir={row['error_direction'][:16]}",
        "line3": f"neighbor={short_class(row['neighboring_fermentation_class'])}",
        "line4": Path(row["image_path"]).name[:33],
    }
    for row in well_rows
]
sheet_paths.append(
    draw_image_sheet(
        well_error_sheet_name,
        well_entries_for_sheet,
        "Well-fermented classification errors - visual aid only",
    )
)

high_entries_for_sheet = [
    {
        "path": row["image_path"],
        "line1": f"{row['review_id']} rec={short_class(row['recorded_class'])} pred={short_class(row['predicted_class'])}",
        "line2": f"conf={float(row['confidence']):.6f} {row['threshold_group']}",
        "line3": "source label agree=" + str(row["source_label_agreement"]),
        "line4": Path(row["image_path"]).name[:33],
    }
    for row in high_rows
]
sheet_paths.append(
    draw_image_sheet(
        high_error_sheet_name,
        high_entries_for_sheet,
        "High-confidence classifier errors >=0.80 - visual aid only",
    )
)

validator_pair_entries: dict[str, list[dict]] = defaultdict(list)
for pair in validator_phash_pairs:
    validator_pair_entries[validator_phash_sheet_map[pair["candidate_id"]]].append(
        {
            "key": pair["candidate_id"],
            "left_path": pair["external_path"],
            "right_path": pair["validator_path"],
            "left_label": "L EXT rec: " + short_class(pair["external_class"]),
            "right_label": "R VAL " + pair["split"] + ": " + short_class(pair["validator_class"]),
            "header": f"{items[pair['external_path']]['review_id']} | {pair['candidate_id']} | d={pair['phash_distance']} | pHash",
            "footer1": "Exact source overlap groups=" + str(pair["external_exact_source_group_count"]),
            "footer2": "Raw bytes ext=val: "
            + str(pair["raw_byte_exact_external_validator"])
            + " | visual: Not reviewed",
        }
    )
for name in validator_phash_sheet_names:
    sheet_paths.append(
        draw_pair_sheet(
            name,
            validator_pair_entries[name],
            name.replace("_", " ") + " - visual aid only",
        )
    )

validator_exact_entries: dict[str, list[dict]] = defaultdict(list)
for row in validator_exact_source_rows:
    validator_exact_entries[validator_exact_sheet_map[row["candidate_id"]]].append(
        {
            "key": row["candidate_id"],
            "left_path": row["external_path"],
            "right_path": row["source_path"],
            "left_label": "L EXT rec: " + short_class(row["external_class"]),
            "right_label": "R SRC " + row["source_dataset"][:12] + ": " + short_class(row["source_class"]),
            "header": f"{items[row['external_path']]['review_id']} | {row['candidate_id']} | d={row['phash_distance']} | exact SHA group",
            "footer1": "SHA256 group=" + row["sha256"][:16] + "...",
            "footer2": "Raw-byte exact=" + str(row["raw_byte_exact"]) + " | visual: Not reviewed",
        }
    )
for name in validator_exact_sheet_names:
    sheet_paths.append(
        draw_pair_sheet(
            name,
            validator_exact_entries[name],
            name.replace("_", " ") + " - visual aid only",
        )
    )

# CSV output.
similarity_fields = [
    "review_id",
    "pair_id",
    "test_image_path",
    "recorded_class",
    "predicted_class",
    "confidence",
    "test_prediction_correct",
    "train_image_path",
    "train_recorded_class",
    "phash_distance",
    "thumbnail_mae_32",
    "classes_agree",
    "exact_byte_duplicate",
    "same_nearest_source",
    "review_reason",
    "review_priority",
    "computational_similarity_class",
    "contact_sheets",
    "visual_assessment",
]
well_fields = [
    "review_id",
    "image_path",
    "recorded_class",
    "predicted_class",
    "confidence",
    "error_direction",
    "neighboring_fermentation_class",
    "validator_class",
    "validator_confidence",
    "image_lightness",
    "image_redness",
    "nearest_source_label",
    "source_label_agreement",
    "review_reason",
    "review_priority",
    "contact_sheet",
    "visual_assessment",
]
high_fields = [
    "review_id",
    "image_path",
    "recorded_class",
    "predicted_class",
    "confidence",
    "confidence_api_rounded",
    "threshold_group",
    "validator_class",
    "validator_confidence",
    "validator_accepted",
    "image_format",
    "dimensions",
    "image_lightness",
    "image_redness",
    "source_label_agreement",
    "review_reason",
    "review_priority",
    "contact_sheet",
    "visual_assessment",
]
validator_fields = [
    "review_id",
    "candidate_id",
    "external_image_path",
    "external_recorded_class",
    "validator_split",
    "related_validator_image_path",
    "validator_recorded_class",
    "predicted_class",
    "confidence",
    "phash_distance",
    "evidence_exact_raw_byte_external_validator",
    "evidence_exact_raw_byte_source_overlap",
    "exact_source_group_sha256s",
    "evidence_previously_known_overlap",
    "evidence_unverified_visual_similarity",
    "review_reason",
    "review_priority",
    "contact_sheet",
    "visual_assessment",
]
inventory_fields = [
    "review_id",
    "primary_image_path",
    "primary_filename",
    "source_dataset_or_split",
    "recorded_class",
    "predicted_class",
    "confidence",
    "related_images",
    "phash_distances",
    "review_reasons",
    "review_categories",
    "review_priority",
    "contact_sheets",
    "visual_review_status",
    "visual_conclusion",
    "reviewer_notes",
]

write_csv(TARGET / "review_inventory.csv", inventory_fields, inventory_rows)
write_csv(TARGET / "similarity_pair_review.csv", similarity_fields, similarity_rows)
write_csv(TARGET / "well_fermented_review.csv", well_fields, well_rows)
write_csv(TARGET / "high_confidence_error_review.csv", high_fields, high_rows)
write_csv(TARGET / "validator_overlap_review.csv", validator_fields, validator_rows)

# Narrative output.
plan = f"""# Human Visual Evidence Review Plan

Generated: `{now()}`  
Scope: strictly read-only preparation of human-review artifacts for the existing CacaoGradeAI CNN evaluation.  
Output folder: `cnn_service\\evaluation\\human_visual_review\\`.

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
| Closest similarity pairs | All train-test pairs at pHash distance `<=3` | {len(closest_pairs)} pairs |
| Class-mismatch similarity candidates | All train-test pairs at recorded-class mismatch and distance `<=5` | {len(mismatch_pairs)} pairs |
| Same-class d4-d5 similarity candidates | All agreeing-class train-test pairs at distance 4-5 | {len(same_class_45)} pairs |
| Well-fermented errors | True well-fermented misclassified images plus other-class images predicted well-fermented | {len(well_rows)} images |
| High-confidence errors | Incorrect predictions with confidence `>=0.80`, including the `>=0.90` subset | {len(high_rows)} images |
| Validator overlap candidates | External-vs-validator pHash pairs at distance `<=10` plus external-vs-source exact SHA groups | {len(validator_rows)} candidate rows |

The full pHash screen produced 2,086 ordered train-test pairs at distance `<=10`. This package prepares the `<=5` subset ({len(pairs_le5)} pairs) for human review because it is the closest and highest-information portion. The remaining pairs at distance 6-10 are summarized in the prior near-duplicate report but are not individually imaged here.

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

No model, ONNX/PTH file, dataset image, split, label, production code, database record, prior evaluation artifact, or metric was modified by this preparation step. Only files inside `cnn_service\\evaluation\\human_visual_review\\` were created.
"""

checklist = """# Human Visual Review Checklist

This checklist is intentionally neutral. Do not assume that computational similarity, confidence, or a folder label is correct. Fill the fields while inspecting the actual image evidence.

## Shared record fields

- `Review ID`: from `review_inventory.csv` or a category CSV.
- `Pair/Candidate ID`: pair or candidate identifier, when applicable.
- `Image path(s)`: safe relative paths from the CSV.
- `Reviewer`: name or initials.
- `Review date`: free text.

## Pair-level questions

For each pair item, answer every question:

| Field | Allowed / suggested entries | Your entry |
|---|---|---|
| Review ID | `RV-xxxx`; pair ID also recorded | |
| Same original photograph? | Confirmed same photo / Likely same source / Similar appearance only / Different images / Uncertain / Not reviewed | |
| Different photos of same cacao sample or batch? | Confirmed same source / Likely same source / Similar appearance only / Different images / Uncertain / Not reviewed | |
| Merely visually similar? | Yes / No / Uncertain / Not reviewed | |
| Recorded class plausible for left image? | Plausible / Questionable / Uncertain / Requires expert review | |
| Recorded class plausible for right image? | Plausible / Questionable / Uncertain / Requires expert review | |
| Fermentation stage visually ambiguous? | Yes / No / Uncertain / Requires expert review | |
| Suitable for evaluation? | Yes / No / Uncertain / Requires expert review | |
| Reviewer notes | Free text; describe observable factors only | |
| Reviewer confidence | High / Moderate / Low / Not reviewed | |

## Single-image questions

For well-fermented errors, high-confidence errors, and validator overlap images without a pair question:

| Field | Allowed / suggested entries | Your entry |
|---|---|---|
| Review ID | `RV-xxxx` | |
| Recorded class plausible? | Plausible / Questionable / Uncertain / Requires expert review | |
| Predicted class plausible visually? | Plausible / Questionable / Uncertain / Requires expert review / Not applicable | |
| Fermentation stage visually ambiguous? | Yes / No / Uncertain / Requires expert review | |
| Visible image-quality concern? | Yes / No / Uncertain / Not reviewed | |
| Suitable for evaluation? | Yes / No / Uncertain / Requires expert review | |
| Reviewer notes | Free text; describe observable factors only | |
| Reviewer confidence | High / Moderate / Low / Not reviewed | |

## Validator-specific questions

Use these in addition to the pair-level questions for `validator_overlap_review.csv`:

| Field | Allowed / suggested entries | Your entry |
|---|---|---|
| Exact duplicate evidence reviewed? | Yes / Not reviewed | |
| pHash similarity evidence reviewed? | Yes / Not reviewed | |
| Previously known overlap appears consistent with image evidence? | Yes / No / Uncertain / Not reviewed | |
| Visual similarity independently confirmed? | Confirmed same photo / Likely same source / Similar appearance only / Different images / Uncertain / Not reviewed | |
| Independence concern? | Yes / No / Uncertain / Requires expert review | |

## Interpretation reminders

- "Confirmed same photo" requires visual evidence, not only pHash distance.
- pHash distance alone cannot prove shared origin, leakage, or label correctness.
- Confidence alone cannot prove that a prediction is reliable or unreliable.
- Folder-derived labels are recorded labels, not expert-verified ground truth.
- Leave `Not reviewed` wherever inspection was not performed.

## Blank review log template

| Review ID | Pair/candidate ID | Same photo? | Same source? | Similar only? | Recorded class plausible? | Ambiguous stage? | Suitable? | Notes | Confidence |
|---|---|---|---|---|---|---|---|---|---|
| | | | | | | | | | |
| | | | | | | | | | |
| | | | | | | | | | |
| | | | | | | | | | |
| | | | | | | | | | |
"""

limitations = f"""# Evaluation Reliability and Limitations for Human Review Preparation

Generated: `{now()}`

## Computationally verified

- `evaluation_results.csv` contains 267 rows; 237 are correct and 30 incorrect.
- Accuracy recomputes to `0.8876404494382022`; macro F1 recomputes to `0.8521651112218641`.
- The stored confusion matrix and per-class precision/recall/F1/support values match independent recomputation.
- Incorrect predictions with confidence `>=0.80`: 13. With confidence `>=0.90`: 5.
- The active classifier SHA-256 in `model_identification.json` matches the file currently present: `{verification['active_classifier_sha256_actual']}`.
- The active validator SHA-256 in `model_identification.json` matches the file currently present: `{verification['active_validator_sha256_actual']}`.
- The prior pHash screen reproduced 2,086 ordered train-test pairs at distance `<=10`; none is a raw-byte exact duplicate and none shares a nearest source image in the prior content-mapping evidence.
- The `<=5` similarity subset prepared here contains {len(pairs_le5)} pairs.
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
"""

write_text(TARGET / "human_visual_review_plan.md", plan)
write_text(TARGET / "human_review_checklist.md", checklist)
write_text(TARGET / "evaluation_reliability_and_limitations.md", limitations)

# Verify pre-existing files and model files were untouched before writing the manifest.
post_existing = snapshot([p for p in EVAL.rglob("*") if p.is_file() and TARGET not in p.parents])
post_model_snapshot = snapshot(model_files)
preexisting_unchanged = pre_snapshot == post_existing
models_unchanged = pre_model_snapshot == post_model_snapshot
if not preexisting_unchanged or not models_unchanged:
    raise RuntimeError("Read-only verification failed")

# Manifest.
source_paths = [
    EVAL / "cnn_evaluation_report.md",
    EVAL / "evaluation_results.csv",
    EVAL / "confusion_matrix.json",
    EVAL / "per_class_metrics.json",
    EVAL / "confidence_analysis.json",
    EVAL / "evaluation_summary.json",
    EVAL / "model_identification.json",
    EVAL / "duplicate_audit.json",
    NEAR / "near_duplicate_review.md",
    NEAR / "train_test_pair_summary.json",
    NEAR / "well_fermented_error_analysis.json",
    NEAR / "high_confidence_error_analysis.json",
    NEAR / "validator_independence_review.md",
    NEAR / "evaluation_reliability_assessment.md",
    NEAR / "_validator_overlap_data.json",
]
output_files = [
    {
        "path": rel(path),
        "sha256": sha256_file(path),
        "size_bytes": path.stat().st_size,
    }
    for path in sorted(TARGET.rglob("*"))
    if path.is_file() and path.name != "review_manifest.json"
]
reason_counts = Counter(reason for item in items.values() for reason in item["reasons"])
priority_counts = Counter(row["review_priority"] for row in inventory_rows)

manifest = {
    "generated_at_utc": now(),
    "purpose": "Read-only preparation of human visual review artifacts for the existing CacaoGradeAI CNN evaluation.",
    "read_only_statement": "No model, dataset image, split, label, production code, database record, prior evaluation artifact, or metric was modified. Only files inside cnn_service/evaluation/human_visual_review were created.",
    "visual_inspection_status": "Not performed during preparation; human visual review is pending. No visual conclusion is prefilled.",
    "active_model_hashes": {
        "classifier_path": rel(model_files[0]),
        "classifier_sha256": verification["active_classifier_sha256_actual"],
        "validator_path": rel(model_files[1]),
        "validator_sha256": verification["active_validator_sha256_actual"],
        "match_prior_artifact": verification["active_classifier_hash_match"]
        and verification["active_validator_hash_match"],
    },
    "verification": verification,
    "prior_artifacts_unchanged": {
        "checked_file_count": len(pre_snapshot),
        "unchanged": preexisting_unchanged,
        "models_unchanged": models_unchanged,
    },
    "discrepancies": [],
    "source_artifacts": [
        {
            "path": rel(path),
            "sha256": sha256_file(path),
            "size_bytes": path.stat().st_size,
        }
        for path in source_paths
        if path.exists()
    ],
    "counts": {
        "review_inventory_unique_images": len(inventory_rows),
        "similarity_pair_rows": len(similarity_rows),
        "similarity_pairs_all_le_5": len(pairs_le5),
        "closest_pairs_d_le_3": len(closest_pairs),
        "class_mismatch_pairs_d_le_5": len(mismatch_pairs),
        "same_class_pairs_d4_d5": len(same_class_45),
        "well_fermented_error_rows": len(well_rows),
        "high_confidence_error_rows": len(high_rows),
        "high_confidence_ge_090_rows": len(high90),
        "validator_overlap_rows": len(validator_rows),
        "validator_phash_pair_rows": len(validator_phash_pairs),
        "validator_exact_source_rows": len(validator_exact_source_rows),
        "contact_sheets": len(sheet_paths),
    },
    "review_priority_counts": dict(sorted(priority_counts.items())),
    "reason_counts": dict(sorted(reason_counts.items())),
    "priority_definitions": {
        "P1": "closest pair d<=3; error confidence >=0.90; validator pHash d0; exact raw-byte source overlap",
        "P2": "class-mismatch pair d<=5; well-fermented error; error confidence >=0.80 and <0.90",
        "P3": "same-class pair d4-d5; validator pHash d1-d10",
    },
    "output_files": output_files,
    "contact_sheets": [
        {"path": path, "sha256": sha256_file(ROOT / path)} for path in sheet_paths
    ],
    "category_files": {
        "review_inventory.csv": "Deduplicated image-level inventory with all reasons.",
        "similarity_pair_review.csv": "All train-test pHash pairs at distance <=5 with pair IDs and evidence.",
        "well_fermented_review.csv": "Well-fermented false negatives and false positives.",
        "high_confidence_error_review.csv": "Incorrect predictions at confidence >=0.80, with >=0.90 marked.",
        "validator_overlap_review.csv": "Validator pHash candidates and exact raw-byte source overlap evidence.",
    },
    "limitations": [
        "Visual inspection unavailable during preparation.",
        "pHash distance alone cannot establish leakage, shared origin, or label correctness.",
        "Confidence is uncalibrated softmax output, not a calibrated probability.",
        "Folder-derived labels are not independently expert-verified.",
        "No samples were excluded and no headline metric was recalculated.",
    ],
}
write_json(TARGET / "review_manifest.json", manifest)

print("generated_at", manifest["generated_at_utc"])
print("inventory unique images", len(inventory_rows))
print("similarity rows", len(similarity_rows), "closest", len(closest_pairs), "mismatch", len(mismatch_pairs), "same45", len(same_class_45))
print("well rows", len(well_rows), "high rows", len(high_rows), "high90", len(high90))
print("validator rows", len(validator_rows), "phash", len(validator_phash_pairs), "exact source", len(validator_exact_source_rows))
print("contact sheets", len(sheet_paths))
print("preexisting unchanged", preexisting_unchanged, "models unchanged", models_unchanged)
print("verification", verification)
