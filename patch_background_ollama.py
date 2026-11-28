from pathlib import Path
import re

p = Path("backend/main.py")
s = p.read_text(encoding="utf-8")

# 1. FastAPI import
s, n = re.subn(
    r"from fastapi import FastAPI, File, Form, Header, HTTPException, Query, Request, UploadFile",
    "from fastapi import BackgroundTasks, FastAPI, File, Form, Header, HTTPException, Query, Request, UploadFile",
    s,
    count=1,
)
if n == 0 and "BackgroundTasks" not in s:
    raise SystemExit("STOP: FastAPI import not matched.")

# 2. Database import
if "update_analysis_draft_ai_result" not in s:
    s, n = re.subn(
        r"(\s+get_analysis_draft,\s*\n)",
        r"\1    update_analysis_draft_ai_result,\n",
        s,
        count=1,
    )
    if n == 0:
        raise SystemExit("STOP: get_analysis_draft import not matched.")

# 3. Background helper
helper = '''async def generate_draft_ai_notes(
    draft_id: str,
    user_id: int,
    image_bytes: bytes,
    content_type: str,
    stage: str,
    confidence: float,
):
    """Generate Ollama notes asynchronously and update only an active draft."""

    try:
        result = await ai_cacao_analysis(
            image_bytes,
            content_type,
            stage,
            confidence,
        )

        update_analysis_draft_ai_result(
            draft_id=draft_id,
            user_id=user_id,
            quality_notes=result["quality_notes"],
            recommendation=result["recommendation"],
            engine=result.get("ai_engine", AI_MODEL),
        )

    except Exception as exc:
        logger.exception("Background draft AI update failed: %s", exc)


'''

marker = '@app.post("/api/analyze")'
if "async def generate_draft_ai_notes(" not in s:
    if marker not in s:
        raise SystemExit("STOP: analyze decorator not found.")
    s = s.replace(marker, helper + marker, 1)

# 4. Endpoint signature
if "background_tasks: BackgroundTasks" not in s:
    s, n = re.subn(
        r"(async def analyze_cacao\(\s*)",
        r"\1    background_tasks: BackgroundTasks,\n\n",
        s,
        count=1,
    )
    if n == 0:
        raise SystemExit("STOP: analyze endpoint signature not matched.")

# 5. Schedule after draft save
if "background_tasks.add_task(" not in s:
    pattern = r"(batch_name=clean_name,\s*\n\s*\)\s*\n\s*)(return\s*\{\s*\n\s*\"status\": \"success\")"
    replacement = r''' \1    background_tasks.add_task(
        generate_draft_ai_notes,
        draft_id,
        user["id"],
        image_bytes,
        file.content_type,
        predicted_class,
        float(confidence),
    )

    \2'''
    s, n = re.subn(pattern, replacement, s, count=1)
    if n == 0:
        raise SystemExit("STOP: draft-save/return pattern not matched.")

p.write_text(s, encoding="utf-8")
print("Background Ollama patch applied successfully.")
