"""Audit unreferenced upload files.

Safe by default: generates a report and performs a dry-run unless explicitly
confirmed. No files are deleted automatically.

Usage:
  python backend/tools/audit_unreferenced_uploads.py --report out.json
  python backend/tools/audit_unreferenced_uploads.py --report out.json --delete --confirm DELETE_UNREFERENCED_UPLOADS

Safety rules:
- Never deletes outside backend/uploads.
- Never deletes files referenced by DB image/profile fields.
- Skips recent files (default 24h grace period).
- Dry-run is default; deletion requires --delete and exact --confirm token.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from database import get_connection  # noqa: E402

UPLOAD_ROOT = ROOT / "uploads"
PROFILE_DIR = UPLOAD_ROOT / "profile_pictures"
ALLOWED_ROOTS = [UPLOAD_ROOT.resolve(), PROFILE_DIR.resolve()]
CONFIRM_TOKEN = "DELETE_UNREFERENCED_UPLOADS"


def _normalize_ref(value: str | None) -> str | None:
    raw = str(value or "").strip()
    if not raw:
        return None
    raw = raw.replace("\\", "/")
    # Keep only local upload paths.
    if raw.startswith("http://") or raw.startswith("https://"):
        # Allow local absolute URLs that point at /uploads/...
        idx = raw.find("/uploads/")
        if idx == -1:
            return None
        raw = raw[idx:]
    if not raw.startswith("/uploads/"):
        # legacy bare filename -> assume profile picture upload path only when caller says so;
        # here we treat bare filename as ambiguous and do not map it to cut-test uploads.
        return None
    # normalize path
    path = Path(raw)
    parts = [p for p in path.parts if p not in ("\\", "/")]
    # expect ('/','uploads',...) or ('uploads',...)
    try:
        if parts[0] == "/":
            parts = parts[1:]
        if not parts or parts[0] != "uploads":
            return None
        normalized = "/" + "/".join(parts)
        return normalized
    except Exception:
        return None


def _collect_db_refs() -> set[str]:
    refs: set[str] = set()
    conn = get_connection()
    cur = conn.cursor()
    try:
        queries = [
            "SELECT image_url FROM classification_records WHERE image_url IS NOT NULL AND image_url <> ''",
            "SELECT image_url FROM analysis_drafts WHERE image_url IS NOT NULL AND image_url <> ''",
            "SELECT profile_picture FROM users WHERE profile_picture IS NOT NULL AND profile_picture <> ''",
        ]
        for q in queries:
            cur.execute(q)
            for (value,) in cur.fetchall():
                raw = str(value or "").strip().replace("\\", "/")
                norm = _normalize_ref(raw)
                if norm:
                    refs.add(norm)
                else:
                    # Handle bare profile filenames safely by mapping to profile dir.
                    name = Path(raw).name
                    if raw and "/" not in raw and "\\" not in raw and name:
                        refs.add(f"/uploads/profile_pictures/{name}")
    finally:
        cur.close()
        conn.close()
    return refs


EXCLUDED_DIR_NAMES = {"account_requests"}


def _is_under_allowed_root(path: Path) -> bool:
    resolved = path.resolve()
    return any(root == resolved or root in resolved.parents for root in ALLOWED_ROOTS)


def _is_excluded(path: Path) -> bool:
    try:
        rel = path.resolve().relative_to(UPLOAD_ROOT.resolve())
    except Exception:
        return True
    return any(part in EXCLUDED_DIR_NAMES for part in rel.parts)


def _iter_upload_files() -> list[Path]:
    files = []
    if not UPLOAD_ROOT.exists():
        return files
    for p in UPLOAD_ROOT.rglob("*"):
        if p.is_file():
            files.append(p)
    return files


def main() -> int:
    parser = argparse.ArgumentParser(description="Audit unreferenced uploads (dry-run by default).")
    parser.add_argument("--report", default="", help="Write JSON report to this path.")
    parser.add_argument("--delete", action="store_true", help="Actually delete candidate files. Requires --confirm.")
    parser.add_argument("--confirm", default="", help=f"Must equal {CONFIRM_TOKEN} to allow deletion.")
    parser.add_argument("--grace-hours", type=int, default=24, help="Protect files newer than this many hours.")
    args = parser.parse_args()

    if args.grace_hours < 0:
        print("grace-hours must be >= 0", file=sys.stderr)
        return 2

    refs = _collect_db_refs()
    now = time.time()
    grace_seconds = args.grace_hours * 3600

    report = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "upload_root": str(UPLOAD_ROOT),
        "profile_dir": str(PROFILE_DIR),
        "dry_run": not args.delete,
        "grace_hours": args.grace_hours,
        "referenced_count": len(refs),
        "files": [],
        "summary": {},
    }

    candidates = []
    protected_recent = []
    referenced = []
    outside = []

    for path in sorted(_iter_upload_files()):
        resolved = path.resolve()
        if not _is_under_allowed_root(resolved):
            outside.append(str(resolved))
            report["files"].append({"path": str(resolved), "status": "outside_allowed_root"})
            continue
        if _is_excluded(resolved):
            report["files"].append({
                "path": str(resolved),
                "url": "/uploads/" + resolved.relative_to(UPLOAD_ROOT.resolve()).as_posix(),
                "status": "excluded_protected",
            })
            continue
        rel_url = "/uploads/" + resolved.relative_to(UPLOAD_ROOT.resolve()).as_posix()
        age_seconds = max(0, now - resolved.stat().st_mtime)
        is_recent = age_seconds < grace_seconds
        is_referenced = rel_url in refs
        entry = {
            "path": str(resolved),
            "url": rel_url,
            "bytes": resolved.stat().st_size,
            "mtime": datetime.fromtimestamp(resolved.stat().st_mtime, tz=timezone.utc).isoformat(),
            "referenced": is_referenced,
            "recent": is_recent,
        }
        if is_referenced:
            entry["status"] = "referenced_protected"
            referenced.append(entry)
        elif is_recent:
            entry["status"] = "recent_protected"
            protected_recent.append(entry)
        else:
            entry["status"] = "candidate_unreferenced"
            candidates.append(entry)
        report["files"].append(entry)

    deleted = []
    delete_errors = []
    if args.delete:
        if args.confirm != CONFIRM_TOKEN:
            print(f"Refusing delete: --confirm must equal {CONFIRM_TOKEN}", file=sys.stderr)
            return 3
        for entry in candidates:
            p = Path(entry["path"])
            try:
                resolved = p.resolve()
                if not _is_under_allowed_root(resolved):
                    raise RuntimeError("outside allowed root")
                # Re-check DB refs before deletion
                current_refs = _collect_db_refs()
                if entry["url"] in current_refs:
                    entry["status"] = "referenced_protected_race"
                    continue
                if not resolved.exists() or not resolved.is_file():
                    entry["status"] = "missing"
                    continue
                resolved.unlink()
                entry["status"] = "deleted"
                deleted.append(entry["path"])
            except Exception as exc:
                entry["status"] = "delete_error"
                entry["error"] = str(exc)
                delete_errors.append({"path": entry["path"], "error": str(exc)})

    report["summary"] = {
        "total_files": len(report["files"]),
        "referenced_protected": len(referenced),
        "recent_protected": len(protected_recent),
        "candidates_unreferenced": len(candidates),
        "deleted": len(deleted),
        "delete_errors": len(delete_errors),
        "outside_allowed_root": len(outside),
    }

    output = json.dumps(report, indent=2)
    if args.report:
        report_path = Path(args.report)
        report_path.parent.mkdir(parents=True, exist_ok=True)
        report_path.write_text(output, encoding="utf-8")
        print(f"REPORT_WRITTEN:{report_path}")
    else:
        print(output)
    print(json.dumps(report["summary"]))
    return 0 if not delete_errors else 4


if __name__ == "__main__":
    raise SystemExit(main())