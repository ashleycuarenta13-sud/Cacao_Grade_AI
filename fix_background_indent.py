from pathlib import Path
import re

p = Path("backend/main.py")
s = p.read_text(encoding="utf-8")

pattern = r"(?m)^[ \t]*background_tasks\.add_task\(\n.*?^[ \t]*float\(confidence\),\n[ \t]*\)"

replacement = '''    background_tasks.add_task(
        generate_draft_ai_notes,
        draft_id,
        user["id"],
        image_bytes,
        file.content_type,
        predicted_class,
        float(confidence),
    )'''

s, count = re.subn(pattern, replacement, s, count=1, flags=re.DOTALL)

if count != 1:
    raise SystemExit(f"STOP: Expected one scheduling block, found {count}.")

p.write_text(s, encoding="utf-8")
print("Scheduling block indentation fixed.")
