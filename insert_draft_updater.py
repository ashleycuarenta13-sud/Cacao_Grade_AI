from pathlib import Path

p = Path("backend/database.py")
source = p.read_text(encoding="utf-8")

marker = "def submit_analysis_draft("
if "def update_analysis_draft_ai_result(" in source:
    print("Updater already exists. No changes made.")
elif marker not in source:
    print("ERROR: submit_analysis_draft marker not found.")
else:
    new_function = '''def update_analysis_draft_ai_result(
    draft_id: str,
    user_id: int,
    quality_notes: str,
    recommendation: str,
    engine: str,
) -> bool:
    """Update AI notes only if the draft is still active and owned by the user."""

    conn = get_connection()
    cursor = conn.cursor()

    try:
        cursor.execute("""
            SELECT draft_id
            FROM analysis_drafts
            WHERE draft_id = %s
              AND user_id = %s
              AND expires_at > CURRENT_TIMESTAMP
            FOR UPDATE
        """, (draft_id, user_id))

        row = cursor.fetchone()

        if not row:
            conn.rollback()
            return False

        cursor.execute("""
            UPDATE analysis_drafts
            SET quality_notes = %s,
                recommendation = %s,
                engine = %s
            WHERE draft_id = %s
              AND user_id = %s
              AND expires_at > CURRENT_TIMESTAMP
        """, (quality_notes, recommendation, engine, draft_id, user_id))

        conn.commit()
        return cursor.rowcount > 0

    except Exception:
        conn.rollback()
        raise

    finally:
        cursor.close()
        conn.close()


'''
    p.write_text(source.replace(marker, new_function + marker, 1), encoding="utf-8")
    print("AI draft updater inserted successfully.")
