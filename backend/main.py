import io
import os
import re
import uuid
from datetime import datetime, timezone
import logging
import threading
import time
from collections import deque
from urllib.parse import quote
from fastapi import Depends
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from datetime import datetime
from pathlib import Path
from envfile import load_env

import ai_service



load_env()

GOOGLE_CLIENT_ID = os.getenv("GOOGLE_CLIENT_ID", "")

logger = logging.getLogger(__name__)

# Public frontend origin used to build password-reset links.
FRONTEND_BASE_URL = os.getenv("FRONTEND_BASE_URL", "http://localhost:3000").rstrip("/")



from fastapi import BackgroundTasks, FastAPI, File, Form, Header, HTTPException, Query, Request, UploadFile

from fastapi.middleware.cors import CORSMiddleware

from fastapi.responses import FileResponse, JSONResponse

from pydantic import BaseModel, Field

# EmailStr needs the optional email-validator package. The fallback keeps the
# reset endpoints usable with basic validation when it is not installed.
try:
    from pydantic import EmailStr
    import email_validator  # noqa: F401
    ResetEmail = EmailStr
except ImportError:
    ResetEmail = str

import httpx
from PIL import Image, UnidentifiedImageError



from google.oauth2 import id_token as google_id_token

from google.auth.transport import requests as google_requests

from google.auth.exceptions import GoogleAuthError



from database import (

    init_db,

    init_roles,

    save_classification,

    save_batch_with_record,

    get_all_classifications,

    row_to_record,

    create_batch,

    list_batches,

    get_batch_detail,

    get_batch_owner,

    delete_batch,

    fermentation_trends,

    get_roles,

    save_analysis_draft,

    get_analysis_draft,

    update_analysis_draft_ai_result,
    submit_analysis_draft,

    save_activity_log,

    get_all_activity_logs,

    create_issue_report,
    list_issue_reports_for_user,
    list_all_issue_reports,
    update_issue_report_status,
    get_connection,

)

from auth import (

    AuthError,

    PasswordResetError,

    init_auth_db,

    create_password_reset_token,

    consume_password_reset_token,

    purge_expired_password_reset_tokens,

    _hash_reset_token,

    get_user_by_email,

    create_user,

    authenticate,

    create_session,

    get_user_by_token,

    delete_session,

    extract_bearer_token,

    purge_expired_sessions,

    get_profile,

    update_user_profile,

    change_user_email,

    change_user_password,

    list_users,

    update_user_role,
    set_user_active,
    delete_user_account,

    get_or_create_google_user,

)

from email_service import send_password_reset_email




UPLOAD_DIR = Path(__file__).resolve().parent / "uploads"

UPLOAD_DIR.mkdir(parents=True, exist_ok=True)



PROFILE_PICTURE_DIR = UPLOAD_DIR / "profile_pictures"

MAX_PROFILE_PICTURE_BYTES = 5 * 1024 * 1024



ALLOWED_PROFILE_PICTURE_TYPES = {

    "image/jpeg",

    "image/jpg",

    "image/png"

}



bearer_scheme = HTTPBearer(auto_error=False)



def get_auth_header(

    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),

) -> str:

    return f"Bearer {credentials.credentials}" if credentials else ""



app = FastAPI(

    title="Cacao Grade AI Backend API",

    description="Backend API for Cacao Grade AI",

    version="1.0.0"

)



def _cors_config() -> dict:
    """Trusted browser origins for CORS.

    Configure CACAO_CORS_ORIGINS as comma-separated origins, for example:
    CACAO_CORS_ORIGINS=https://app.example.com,https://admin.example.com
    Optional CACAO_CORS_ORIGIN_REGEX can allow a trusted origin pattern.
    When unset, local development localhost/127.0.0.1 origins are allowed.
    """
    raw = os.getenv("CACAO_CORS_ORIGINS", "").strip()
    origin_regex = os.getenv("CACAO_CORS_ORIGIN_REGEX", "").strip() or None
    if raw:
        origins = [o.strip() for o in raw.split(",") if o.strip()]
        allow_credentials = "*" not in origins and bool(origins)
        return {
            "allow_origins": origins,
            "allow_origin_regex": origin_regex,
            "allow_credentials": allow_credentials,
        }
    # Default: allow local dev origins only. Mobile/native clients are not
    # subject to browser CORS; this protects browser-based access.
    return {
        "allow_origins": [],
        "allow_origin_regex": origin_regex
        or r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
        "allow_credentials": True,
    }


_CORS_CONFIG = _cors_config()

app.add_middleware(
    CORSMiddleware,
    allow_origins=_CORS_CONFIG["allow_origins"],
    allow_origin_regex=_CORS_CONFIG["allow_origin_regex"],
    allow_credentials=_CORS_CONFIG["allow_credentials"],
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "Accept", "Origin", "X-Requested-With"],
)



 # Activity 2, Part A - "HTTPS for all client-server and server-service*

 # communication". Both hops are configurable, so the same code serves the*

 # plaintext coursework setup and the TLS one:*

 #*

 #   set CACAO_CNN_URL=https://127.0.0.1:8001/predict*

 #*

 # and the self-signed certificate from make_cert.py is trusted automatically.*

CERT_DIR = Path(__file__).resolve().parent.parent / "certs"



 # Part F's `CNN_SERVICE_URL` is the document's spelling of the same setting;*

 # `CACAO_CNN_URL` is kept as well because `run.py --ssl` sets it.*

CNN_SERVICE_URL = (

    os.getenv("CACAO_CNN_URL")

    or os.getenv("CNN_SERVICE_URL")

    or "http://127.0.0.1:8001/predict"

)





def _cnn_verify():

    """Trust the certificate that make_cert.py wrote, for the HTTPS hop.



    A plaintext hop needs no CA, so it stays on httpx's default. Returning a

    path rather than False keeps the certificate actually checked - disabling

    verification would give the encryption but none of the authentication.

    """

    if not CNN_SERVICE_URL.startswith("https://"):

        return True



    override = os.getenv("CACAO_CNN_CA")



    if override:

        return override



    local = CERT_DIR / "cert.pem"

    return str(local) if local.exists() else True



# Profile picture constraints are defined once near upload constants above.



 # The roles currently supported by this application. They are rows in the `roles`*

 # table (seeded by database.init_roles()); this set is only the guard used at*

 # the API boundary.*

KNOWN_ROLES = {"farmer", "admin"}

CLASSIFY_ROLES = {"farmer", "admin"}

SHARED_HISTORY_ROLES = {"admin"}

DELETE_BATCH_ROLES = {"admin"}

READ_ONLY_BATCH_ROLES = set()

ASSIGN_ROLE_ROLES = {"admin"}

ROLE_ALIASES = {
    "farmer": "farmer",
    "admin": "admin",
    "administrator": "admin",
}


def _normalise_role(raw: str) -> str | None:

    """Normalize supported roles; return None for unsupported roles."""

    key = re.sub(r"[^a-z0-9]+", "_", raw.strip().lower()).strip("_")

    return ROLE_ALIASES.get(key)



ALLOWED_IMAGE_TYPES = {"image/jpeg", "image/jpg", "image/png"}

MAX_IMAGE_BYTES = 10 * 1024 * 1024



 # Clients (dili giserve niining backend; API ra ang giserve):*

 #   frontend/ -> FLUTTER APP (aka ang web/mobile client)*

 #   RUN: cd frontend && flutter run -d chrome*





class RegisterRequest(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)
    email: str = Field(min_length=5, max_length=254)
    password: str = Field(min_length=8, max_length=128)
    contact: str = Field(default="", max_length=60)
    address: str = Field(default="", max_length=500)
    farm_name: str = Field(default="", max_length=150)
    farm_location: str = Field(default="", max_length=500)
    years_experience: int | None = Field(default=None, ge=0, le=100)




class LoginRequest(BaseModel):

    email: str = Field(min_length=5, max_length=254)

    password: str = Field(min_length=1, max_length=128)



class GoogleLoginRequest(BaseModel):

    id_token: str = Field(min_length=1)



class ForgotPasswordRequest(BaseModel):

    # EmailStr is used when email-validator is installed; otherwise basic
    # length validation plus the "@" check in the endpoint is enough.
    email: ResetEmail = Field(min_length=3, max_length=254)



class ResetPasswordRequest(BaseModel):

    token: str = Field(min_length=1, max_length=512)

    new_password: str = Field(max_length=128)

    confirm_password: str = Field(max_length=128)



ISSUE_REPORT_CATEGORIES = {

    "Wrong Grade Result",
    "Image Upload Problem",
    "Batch Record Issue",
    "Other",

}

ISSUE_REPORT_STATUSES = {"Open", "In Progress", "Resolved"}



class IssueReportRequest(BaseModel):

    title: str = Field(min_length=1, max_length=120)

    category: str = Field(min_length=1, max_length=60)

    location: str = Field(min_length=1, max_length=200)

    description: str = Field(min_length=1, max_length=3000)

    client_request_id: str | None = Field(default=None, max_length=80)



class IssueReportStatusRequest(BaseModel):

    status: str = Field(min_length=1, max_length=40)



 # Business logic layer (Activity 2, Part A): the quality note and the*

 # actionable recommendation are generated on the server from the predicted*

 # class, so both clients get identical wording.*

QUALITY_NOTES = {

    "unfermented": (

        "Cut surface is pale, whitish or violet-grey. The beans still smell "

        "acidic and astringent."

    ),

    "partially_fermented": (

        "Cut surface is tan to light brown with an uneven brown centre. "

        "Fermentation is not yet uniform through the bean."

    ),

    "well_fermented": (

        "Cut surface is an even rich brown with no white streaks. Beans smell "

        "chocolatey and the nibs snap cleanly."

    ),

    "over_fermented": (

        "Cut surface is very dark brown to black, sometimes cracked or "

        "mouldy, with a sour or alcoholic odour."

    ),

}



RECOMMENDATIONS = {

    "unfermented": "Not yet fermented. The beans need to be fermented again.",

    "partially_fermented": "Fermentation is still incomplete and has not reached the desired quality.",

    "well_fermented": "Well-fermented cacao beans. Suitable for premium chocolate production.",

    "over_fermented": "Over-fermented. This may negatively affect flavor quality."

}



 # Below this confidence the result is treated as unreliable and the*

 # recommendation tells the user to retake the photo.*

LOW_CONFIDENCE_THRESHOLD = 0.60



LOW_CONFIDENCE_NOTE = (

    " Confidence is low, so retake the photo in even lighting with the "

    "beans cut open and in focus, then submit it again."

)



def _normalise_class(label) -> str:

    """Maps any stage spelling ('well-fermented', 'Well Fermented') onto the

    underscore keys used by the business-logic tables."""

    key = str(label or "").strip().lower().replace("-", "_").replace(" ", "_")

    return key if key in RECOMMENDATIONS else str(label or "")





def _safe_suffix(filename: str, content_type: str = "") -> str:
    """Extension for the stored photo, decided by what the file actually is."""
    by_type = {
        "image/png": ".png",
        "image/jpeg": ".jpg",
        "image/jpg": ".jpg",
    }
    suffix = by_type.get(content_type, "")
    if suffix:
        return suffix
    suffix = Path(filename or "").suffix.lower()
    return suffix if suffix in {".jpg", ".jpeg", ".png"} else ".jpg"


def _detect_image_type(image_bytes: bytes) -> str | None:
    """Return canonical image type from magic bytes, or None if unsupported."""
    if image_bytes.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if image_bytes.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    return None


def _validate_uploaded_image(image_bytes: bytes, content_type: str | None) -> str:
    """Validate actual upload content and return a safe file suffix.

    Validation is based on file content (magic bytes), not filename alone.
    The declared content type, when present, must match the detected type.
    """
    detected = _detect_image_type(image_bytes)
    if detected not in ALLOWED_IMAGE_TYPES:
        raise HTTPException(
            status_code=422,
            detail="Only valid JPG and PNG images are allowed.",
        )

    declared = (content_type or "").split(";")[0].strip().lower()
    if declared and declared not in ALLOWED_IMAGE_TYPES:
        raise HTTPException(
            status_code=422,
            detail="Only JPG and PNG images are allowed.",
        )
    if declared and declared not in {detected, "image/jpg" if detected == "image/jpeg" else detected}:
        raise HTTPException(
            status_code=422,
            detail="Uploaded file content does not match the declared image type.",
        )

    try:
        with Image.open(io.BytesIO(image_bytes)) as img:
            img.verify()
    except Exception:
        raise HTTPException(
            status_code=422,
            detail="The uploaded image is malformed or unreadable.",
        ) from None

    return ".png" if detected == "image/png" else ".jpg"


def _cleanup_upload(path: Path) -> None:
    """Best-effort cleanup for files written inside UPLOAD_DIR."""
    try:
        resolved = path.resolve()
        upload_root = UPLOAD_DIR.resolve()
        if upload_root not in resolved.parents and resolved != upload_root:
            return
        if resolved.is_file():
            resolved.unlink()
    except Exception:
        logger.warning("Failed to clean up upload: %s", path, exc_info=True)





def _require_user(authorization: str) -> dict:

    """Verifies the session token (Activity 2, Part D, step 4)."""

    user = get_user_by_token(extract_bearer_token(authorization))



    if user is None:

        raise HTTPException(

            status_code=401,

            detail="Session expired or not logged in."

        )



    return user


def _record_activity(user: dict, action: str, details: str = "") -> None:
    """Persist a server-observed action without making the primary action fail."""
    try:
        save_activity_log(
            user_id=user["id"],
            user_name=user.get("full_name") or "Unknown user",
            user_role=user.get("role") or "unknown",
            action=action,
            details=details,
        )
    except Exception:
        logger.exception("Could not record activity action %r", action)


@app.on_event("startup")
def startup_event():

     # `roles` has to exist before `users` can declare `role_id` onto it, and*

     # `users` before `batches` / `classification_records` can reference it.*

    init_roles()

    init_auth_db()

    init_db()

    purge_expired_sessions()

    purge_expired_password_reset_tokens()





@app.get("/api/health")
def health_check():
    db_ok = False
    try:
        conn = get_connection()
        conn.close()
        db_ok = True
    except Exception:
        logger.exception("Health check database probe failed")

    payload = {
        "status": "success" if db_ok else "error",
        "backend": "running",
        "database": "connected" if db_ok else "disconnected",
    }
    return JSONResponse(status_code=200 if db_ok else 503, content=payload)


@app.get("/health")
def simple_health_check():
    return {"status": "ok"}


@app.get("/api/database-test")
def database_test():
    """Basic DB connectivity check. Does not expose credentials."""
    try:
        conn = get_connection()
        cur = conn.cursor()
        cur.execute("SELECT 1")
        cur.fetchone()
        cur.close()
        conn.close()
        return {"status": "success", "database": "connected"}
    except Exception:
        logger.exception("Database test failed")
        return JSONResponse(
            status_code=503,
            content={"status": "error", "database": "disconnected"},
        )



# Groq is used only for text guidance. The CNN remains the authoritative
# fermentation classifier.
GROQ_MODEL = ai_service.MODEL

# AI draft lifecycle states exposed to Flutter. A newly created draft still
# carries the CNN engine ("cnn"/"heuristic"), so it remains pending until the
# background task atomically writes final notes, recommendation, and engine.
DRAFT_AI_PENDING = "pending"
DRAFT_AI_SUCCESS = "success"
DRAFT_AI_FALLBACK = "fallback"


def draft_ai_status(draft: dict) -> str:
    """Return the terminal AI state for a draft, or pending if unfinished."""
    notes = str(draft.get("quality_notes") or "").strip()
    recommendation = str(draft.get("recommendation") or "").strip()
    if not notes or not recommendation:
        return DRAFT_AI_PENDING

    engine = draft.get("engine")
    if engine == ai_service.MODEL:
        return DRAFT_AI_SUCCESS
    if engine == ai_service.FALLBACK_ENGINE:
        return DRAFT_AI_FALLBACK
    return DRAFT_AI_PENDING


async def ai_cacao_analysis(
    image_bytes: bytes,
    content_type: str,
    stage: str,
    confidence: float,
    batch_name: str = "",
) -> dict:
    """Generate structured farmer-facing guidance from CNN metadata.

    image_bytes and content_type are kept for signature compatibility; Groq
    receives only the CNN classification and validated reference guidance.
    """

    normalized_stage = _normalise_class(stage)
    try:
        confidence_value = float(confidence)
    except (TypeError, ValueError):
        confidence_value = 0.0

    return await ai_service.generate_quality_analysis(
        stage=normalized_stage,
        confidence=confidence_value,
        reference_quality_notes=QUALITY_NOTES.get(
            normalized_stage,
            "Visual quality observations are unavailable.",
        ),
        reference_recommendation=RECOMMENDATIONS.get(
            normalized_stage,
            "Please review the cacao fermentation result.",
        ),
        low_confidence_threshold=LOW_CONFIDENCE_THRESHOLD,
        low_confidence_note=LOW_CONFIDENCE_NOTE,
        batch_name=batch_name,
    )


async def ai_recommendation(

    image_bytes: bytes,

    content_type: str,

    stage: str,

    confidence: float,

    fallback: str,

) -> str:

    """Backward-compatible wrapper for the legacy classify endpoint."""



    result = await ai_cacao_analysis(

        image_bytes=image_bytes,

        content_type=content_type,

        stage=stage,

        confidence=confidence,

    )



    return result["recommendation"]

async def generate_draft_ai_notes(
    draft_id: str,
    user_id: int,
    image_bytes: bytes,
    content_type: str,
    stage: str,
    confidence: float,
    batch_name: str = "",
):
    """Generate Groq notes asynchronously and update an active draft."""

    logger.info("Background AI started for draft %s", draft_id)

    try:
        result = await ai_cacao_analysis(
            image_bytes=image_bytes,
            content_type=content_type,
            stage=stage,
            confidence=confidence,
            batch_name=batch_name,
        )

        logger.info("Groq generation completed for draft %s", draft_id)

        updated = update_analysis_draft_ai_result(
            draft_id=draft_id,
            user_id=user_id,
            quality_notes=result["quality_notes"],
            recommendation=result["recommendation"],
            engine=result.get("ai_engine", GROQ_MODEL),
        )

        if updated:
            logger.info("AI draft update successful: %s", draft_id)
        else:
            logger.warning(
                "AI draft update skipped or draft no longer active: %s",
                draft_id,
            )

    except Exception:
        logger.exception("Background AI failed for draft %s", draft_id)

@app.post("/api/analyze")

async def analyze_cacao(

        background_tasks: BackgroundTasks,

file: UploadFile = File(...),

    batch_name: str = Form(default=""),

    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),

):

     # Authentication*

    token = credentials.credentials if credentials else ""

    user = get_user_by_token(token)



    if user is None:

        raise HTTPException(

            status_code=401,

            detail="Session expired or not logged in."

        )



    if user["role"] not in CLASSIFY_ROLES:

        raise HTTPException(

            status_code=403,

            detail="You are not allowed to analyze cacao photos."

        )



    # Validate uploaded image (content-based, not filename-only)
    declared_content_type = (file.content_type or "").split(";")[0].strip().lower()
    if declared_content_type and declared_content_type not in ALLOWED_IMAGE_TYPES:
        raise HTTPException(
            status_code=422,
            detail="Only JPG and PNG images are allowed.",
        )

    image_bytes = await file.read()

    if not image_bytes:
        raise HTTPException(
            status_code=422,
            detail="The uploaded image is empty.",
        )

    if len(image_bytes) > MAX_IMAGE_BYTES:
        raise HTTPException(
            status_code=422,
            detail="Image size must not exceed 10MB.",
        )

    safe_suffix = _validate_uploaded_image(image_bytes, file.content_type)

    # Store image only after validation. Clean up if downstream processing fails
    # before a draft/record is persisted.
    UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
    filename = f"{uuid.uuid4().hex}{safe_suffix}"
    stored_path = UPLOAD_DIR / filename
    stored_path.write_bytes(image_bytes)
    image_url = f"/uploads/{filename}"



    # CNN inference
    draft_saved = False
    try:
        try:
            async with httpx.AsyncClient(
                timeout=30.0,
                verify=_cnn_verify(),
            ) as client:
                response = await client.post(
                    CNN_SERVICE_URL,
                    files={
                        "file": (
                            file.filename or filename,
                            image_bytes,
                            "image/png" if safe_suffix == ".png" else "image/jpeg",
                        )
                    },
                )
        except httpx.RequestError as exc:
            raise HTTPException(
                status_code=503,
                detail="CNN service is unavailable. Please try again later.",
            ) from exc

        if response.status_code != 200:
            if 400 <= response.status_code < 500:
                try:
                    detail = response.json().get(
                        "detail",
                        "The uploaded image could not be validated.",
                    )
                except Exception:
                    detail = "The uploaded image could not be validated."
                raise HTTPException(status_code=422, detail=detail)
            raise HTTPException(
                status_code=502,
                detail="CNN service returned an error.",
            )

        cnn_result = response.json()

        if cnn_result.get("status") == "waiting":
            raise HTTPException(
                status_code=503,
                detail="CNN model is not ready. Please try again later.",
            )

        predicted_class = _normalise_class(cnn_result.get("predicted_class"))
        confidence = cnn_result.get("confidence")
        try:
            confidence_value = float(confidence)
        except (TypeError, ValueError):
            confidence_value = None

        if (
            predicted_class not in RECOMMENDATIONS
            or confidence_value is None
            or not (0.0 <= confidence_value <= 1.0)
        ):
            raise HTTPException(
                status_code=502,
                detail="Invalid response from CNN service.",
            )

        ai_result = {
            "quality_notes": QUALITY_NOTES.get(
                predicted_class,
                "Visual quality observations are unavailable.",
            ),
            "recommendation": RECOMMENDATIONS.get(
                predicted_class,
                "Please review the cacao fermentation result.",
            ),
            "ai_engine": "rule_based_fallback",
        }

        if confidence_value < LOW_CONFIDENCE_THRESHOLD:
            ai_result["recommendation"] += LOW_CONFIDENCE_NOTE

        clean_name = batch_name.strip()[:80]

        draft_id = save_analysis_draft(
            user_id=user["id"],
            filename=file.filename,
            predicted_class=predicted_class,
            confidence=confidence_value,
            recommendation=ai_result["recommendation"],
            quality_notes=ai_result["quality_notes"],
            image_url=image_url,
            engine=cnn_result.get("engine"),
            batch_name=clean_name,
        )
        draft_saved = True

        background_tasks.add_task(
            generate_draft_ai_notes,
            draft_id,
            user["id"],
            image_bytes,
            "image/png" if safe_suffix == ".png" else "image/jpeg",
            predicted_class,
            confidence_value,
            batch_name=clean_name,
        )

        return {
            "status": "success",
            "draft_id": draft_id,
            "filename": file.filename,
            "validation": cnn_result.get("validation"),
            "predicted_class": predicted_class,
            "confidence": confidence_value,
            "quality_notes": ai_result["quality_notes"],
            "recommendation": ai_result["recommendation"],
            "ai_engine": ai_result["ai_engine"],
            "image_url": image_url,
            "engine": cnn_result.get("engine"),
            "saved": False,
        }
    finally:
        if not draft_saved:
            _cleanup_upload(stored_path)

@app.get("/api/analysis-draft/{draft_id}")
def check_analysis_draft(
    draft_id: str,
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
):
    token = credentials.credentials if credentials else ""
    user = get_user_by_token(token)

    if user is None:
        raise HTTPException(
            status_code=401,
            detail="Session expired or not logged in.",
        )

    if user["role"] not in CLASSIFY_ROLES:
        raise HTTPException(
            status_code=403,
            detail="You are not allowed to access analysis drafts.",
        )

    try:
        uuid.UUID(draft_id)
    except ValueError:
        raise HTTPException(
            status_code=400,
            detail="Invalid draft ID.",
        )

    draft = get_analysis_draft(
        draft_id=draft_id,
        user_id=user["id"],
    )

    if draft is None:
        raise HTTPException(
            status_code=404,
            detail="Draft not found or expired.",
        )

    ai_status = draft_ai_status(draft)
    ai_ready = ai_status != DRAFT_AI_PENDING

    return {
        "status": "success",
        "draft_id": draft["draft_id"],
        "ai_ready": ai_ready,
        "ai_status": ai_status,
        "quality_notes": draft["quality_notes"],
        "recommendation": draft["recommendation"],
        "predicted_class": draft["predicted_class"],
        "confidence": draft["confidence"],
        "engine": draft["engine"],
    }

@app.post("/api/submit-analysis")

def submit_analyzed_cacao(

    draft_id: str = Form(...),

    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),

):

    token = credentials.credentials if credentials else ""

    user = get_user_by_token(token)



    if user is None:

        raise HTTPException(

            status_code=401,

            detail="Session expired or not logged in."

        )



    if user["role"] not in CLASSIFY_ROLES:

        raise HTTPException(

            status_code=403,

            detail="You are not allowed to submit batches."

        )



    try:

        uuid.UUID(draft_id)

    except ValueError:

        raise HTTPException(

            status_code=422,

            detail="Invalid analysis draft ID."

        )



     # This saves the existing analysis.*

     # It does NOT run CNN or AI again.*

    saved = submit_analysis_draft(

        draft_id=draft_id,

        user_id=user["id"],

    )



    if saved is None:
        raise HTTPException(
            status_code=404,
            detail="Analysis draft not found or expired. Please analyze again."
        )

    _record_activity(
        user,
        "Classification completed",
        f"Batch ID: {saved.get('batch_id') or 'unassigned'}",
    )

    return {
        "status": "success",

        "message": "Cacao batch submitted successfully.",

        "saved": True,

        **saved,

    }



@app.post("/api/classify")

async def classify_image(

    file: UploadFile = File(...),

    batch_name: str = Form(default=""),

    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),

):



     # Step 4 - authentication + role check.*

    token = credentials.credentials if credentials else ""

    user = get_user_by_token(token)



    if user is None:

        raise HTTPException(

            status_code=401,

            detail="Session expired or not logged in."

        )



    if user["role"] not in CLASSIFY_ROLES:

        raise HTTPException(

            status_code=403,

            detail="Only farmers and administrators can submit cut-test photos."

        )



    # Step 5 - server-side validation, then keep the photo.
    # 4xx validation failures are permanent (non-retryable by offline queue).
    declared_content_type = (file.content_type or "").split(";")[0].strip().lower()
    if declared_content_type and declared_content_type not in ALLOWED_IMAGE_TYPES:
        raise HTTPException(
            status_code=422,
            detail="Only JPG and PNG images are allowed.",
        )

    image_bytes = await file.read()

    if not image_bytes:
        raise HTTPException(
            status_code=422,
            detail="The uploaded image is empty.",
        )

    if len(image_bytes) > MAX_IMAGE_BYTES:
        raise HTTPException(
            status_code=422,
            detail="Image size must not exceed 10MB.",
        )

    safe_suffix = _validate_uploaded_image(image_bytes, file.content_type)

    UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
    stored_name = f"{uuid.uuid4().hex}{safe_suffix}"
    stored_path = UPLOAD_DIR / stored_name
    stored_path.write_bytes(image_bytes)
    image_url = f"/uploads/{stored_name}"



    # Steps 6-9 - inference, business logic, persistence. Cleanup file on failure.
    saved_record = False
    try:
        try:
            async with httpx.AsyncClient(
                timeout=30.0, verify=_cnn_verify()
            ) as client:
                response = await client.post(
                    CNN_SERVICE_URL,
                    files={
                        "file": (
                            file.filename or stored_name,
                            image_bytes,
                            "image/png" if safe_suffix == ".png" else "image/jpeg",
                        )
                    },
                )
        except httpx.RequestError:
            raise HTTPException(
                status_code=503,
                detail="CNN service is unavailable. Please try again later.",
            )

        if response.status_code != 200:
            if 400 <= response.status_code < 500:
                detail = "CNN service could not read the image."
                try:
                    detail = response.json().get("detail", detail)
                except Exception:
                    pass
                raise HTTPException(status_code=422, detail=detail)
            raise HTTPException(status_code=502, detail="CNN service returned an error.")

        cnn_result = response.json()

        if cnn_result.get("status") == "waiting":
            raise HTTPException(
                status_code=503,
                detail="CNN model is not ready. Please try again later.",
            )

        predicted_class = _normalise_class(cnn_result.get("predicted_class"))
        confidence = cnn_result.get("confidence")
        try:
            confidence_value = float(confidence)
        except (TypeError, ValueError):
            confidence_value = None

        if (
            predicted_class not in RECOMMENDATIONS
            or confidence_value is None
            or not (0.0 <= confidence_value <= 1.0)
        ):
            raise HTTPException(status_code=502, detail="Invalid response from CNN service.")

        ai_result = await ai_cacao_analysis(
            image_bytes=image_bytes,
            content_type="image/png" if safe_suffix == ".png" else "image/jpeg",
            stage=predicted_class,
            confidence=confidence_value,
            batch_name=batch_name,
        )

        ai_quality_notes = ai_result["quality_notes"]
        recommendation = ai_result["recommendation"]
        clean_name = batch_name.strip()[:80]

        record_id = None
        batch_id = None
        if clean_name:
            saved = save_batch_with_record(
                farmer_id=user["id"],
                batch_name=clean_name,
                filename=file.filename,
                label=predicted_class,
                confidence=confidence_value,
                recommendation=recommendation,
                quality_notes=ai_quality_notes,
                image_url=image_url,
                engine=cnn_result.get("engine"),
            )
            record_id = saved["id"]
            batch_id = saved["batch_id"]
        else:
            record_id = save_classification(
                filename=file.filename,
                label=predicted_class,
                confidence=confidence_value,
                recommendation=recommendation,
                user_id=user["id"],
                batch_name=None,
                quality_notes=ai_quality_notes,
                image_url=image_url,
                engine=cnn_result.get("engine"),
            )
        saved_record = True

        subject = (
            f"Batch ID: {batch_id}"
            if batch_id is not None
            else f"Classification record ID: {record_id}"
        )
        _record_activity(user, "Classification completed", subject)

        return {
            "status": "success",
            "id": record_id,
            "batch_id": batch_id,
            "filename": file.filename,
            "validation": cnn_result.get("validation"),
            "detection": cnn_result.get("detection"),
            "predicted_class": predicted_class,
            "confidence": confidence_value,
            "quality_notes": ai_quality_notes,
            "recommendation": recommendation,
            "ai_engine": ai_result["ai_engine"],
            "image_url": image_url,
            "engine": cnn_result.get("engine"),
        }
    finally:
        if not saved_record:
            _cleanup_upload(stored_path)





@app.get("/uploads/{name}")

def stored_image(name: str):

    """Serves a stored cut-test photo (stand-in for a storage-bucket URL)."""

    target = UPLOAD_DIR / name



    if not name or target.parent != UPLOAD_DIR or not target.is_file():

        raise HTTPException(status_code=404, detail="Image not found.")



    return FileResponse(target)



@app.get("/uploads/profile_pictures/{name}")

def stored_profile_picture(name: str):

    if not name or Path(name).name != name:

        raise HTTPException(status_code=404, detail="Image not found.")



    target = PROFILE_PICTURE_DIR / name



    if not target.is_file():

        raise HTTPException(status_code=404, detail="Image not found.")



    return FileResponse(target)



@app.get("/api/history")

def classification_history(authorization: str = Depends(get_auth_header)):

    """Farmers read their own batch history; admins read every record."""

    user = _require_user(authorization)



    shared = user["role"] in SHARED_HISTORY_ROLES

    rows = get_all_classifications(None if shared else user["id"])



    return {

        "status": "success",

        "count": len(rows),

        "scope": "all" if shared else "own",

        "data": [row_to_record(row) for row in rows]

    }





 # --------------------------------------------------------------- /api/batches*



class BatchRequest(BaseModel):

    name: str = Field(default="", max_length=80)





@app.get("/api/batches")

def batches(

    authorization: str = Header(default=""),

    farmer_id: int | None = Query(

        default=None,

        description="Only this farmer's batches. A caller outside SHARED_HISTORY_ROLES may not use it."

    ),

    start_date: str | None = Query(

        default=None,

        description="Inclusive lower bound, YYYY-MM-DD."

    ),

    end_date: str | None = Query(

        default=None,

        description="Inclusive upper bound, YYYY-MM-DD."

    ),

):

    """Activity 3, Part D - `GET /api/batches`.



    The worksheet's contract is *"`farmer_id` and date range as query

    parameters"*, so the two optional filters are accepted here. Which of them

    a caller may actually use is decided by role before the query runs:



      * farmers may only ever see their own rows, whatever they ask for

      * admins share the history and may narrow it to a farmer or to a date
        window

    """

    user = _require_user(authorization)



    shared = user["role"] in SHARED_HISTORY_ROLES



    if farmer_id is not None and not shared and farmer_id != user["id"]:

        raise HTTPException(

            status_code=403,

            detail="You may only filter by your own batches."

        )



     # An unshared role is pinned to its own id no matter what it passed in,*

     # except that naming its own id is harmless and simply matches anyway.*

    effective_farmer = (

        farmer_id if shared or farmer_id == user["id"] else user["id"]

    )



    for label, value in (("start_date", start_date), ("end_date", end_date)):

        if value:

            try:

                datetime.strptime(value, "%Y-%m-%d")

            except ValueError:

                raise HTTPException(

                    status_code=400,

                    detail=f"{label} must be formatted YYYY-MM-DD."

                )



    if start_date and end_date and start_date > end_date:

        raise HTTPException(

            status_code=400,

            detail="start_date must not be after end_date."

        )



    items = list_batches(

        farmer_id=effective_farmer,

        start_date=start_date,

        end_date=end_date

    )



    return {

        "status": "success",

        "count": len(items),

        "scope": "all" if shared else "own",

        "filters": {

            "farmer_id": effective_farmer,

            "start_date": start_date,

            "end_date": end_date

        },

        "data": items

    }





@app.get("/api/batches/{batch_id}")

def batch_detail(batch_id: int, authorization: str = Header(default="")):

    """Activity 3, Part D - `GET /api/batches/{id}`.



    Returns *one batch with its classification records*, so the client can open

    a detail view without issuing a second request per photo.

    """

    user = _require_user(authorization)



    batch = get_batch_detail(batch_id)



    if batch is None:

        raise HTTPException(status_code=404, detail="Batch not found.")



    shared = user["role"] in SHARED_HISTORY_ROLES



    if not shared and batch.get("farmer_id") != user["id"]:

        raise HTTPException(

            status_code=403,

            detail="You may only open your own batches."

        )



    return {"status": "success", "batch": batch}





@app.post("/api/batches")

def create_batch_endpoint(

    payload: BatchRequest,

    authorization: str = Header(default="")

):

    """Registers an empty batch before any photo is attached to it."""

    user = _require_user(authorization)



    if user["role"] not in CLASSIFY_ROLES:

        raise HTTPException(

            status_code=403,

            detail="Only farmers and administrators can create batches."

        )



    name = payload.name.strip()



    if not name:

        raise HTTPException(

            status_code=400,

            detail="Please enter a batch name."

        )



    batch = create_batch(
        farmer_id=user["id"],
        name=name,
        status="Pending",
    )

    _record_activity(
        user,
        "Batch submitted",
        f"Batch ID: {batch.get('id', 'unknown')}",
    )


    return {"status": "success", "batch": batch}





@app.delete("/api/batches/{batch_id}")

def remove_batch(batch_id: int, authorization: str = Header(default="")):

    """Admins may delete any batch; farmers may delete only their own."""

    user = _require_user(authorization)



     # Refused on the actor, not on the row: a read-only role gets a 403 even*

     # when the batch id does not exist.*

    if user["role"] in READ_ONLY_BATCH_ROLES:

        raise HTTPException(

            status_code=403,

            detail="This account role is no longer supported."

        )



    if user["role"] not in DELETE_BATCH_ROLES:

        owner = get_batch_owner(batch_id)



        if owner is None:

            raise HTTPException(status_code=404, detail="Batch not found.")



        if owner != user["id"]:

            raise HTTPException(

                status_code=403,

                detail="This batch belongs to another farmer."

            )



    if not delete_batch(batch_id):

        raise HTTPException(status_code=404, detail="Batch not found.")

    _record_activity(user, "Batch deleted", f"Batch ID: {batch_id}")


    return {"status": "success", "message": "Batch deleted."}





@app.get("/api/trends")

def trends(authorization: str = Header(default="")):

    """Activity 2, Part A - business logic: aggregation of batch and

    fermentation trend data for the dashboard."""

    user = _require_user(authorization)



    shared = user["role"] in SHARED_HISTORY_ROLES

    data = fermentation_trends(None if shared else user["id"])



    return {

        "status": "success",

        "scope": "all" if shared else "own",

        **data

    }





def _public_user(user: dict) -> dict:

    return {

        "id": user["id"],

        "full_name": user["full_name"],

        "email": user["email"],

        "role": user["role"],

    }





@app.post("/api/auth/register")

def register(payload: RegisterRequest):

    try:

        user = create_user(
            full_name=payload.full_name,
            email=payload.email,
            password=payload.password,
            contact=payload.contact,
            address=payload.address,
            farm_name=payload.farm_name,
            farm_location=payload.farm_location,
            years_experience=payload.years_experience,
        )

    except AuthError as exc:

        raise HTTPException(status_code=400, detail=str(exc))

    _record_activity(user, "Account registered")


    return {

        "status": "success",

        "message": "Account created successfully. Please log in.",

        "user": _public_user(user)

    }









@app.post("/api/auth/login")
def login(payload: LoginRequest):
    try:
        user = authenticate(payload.email, payload.password)
        if user["role"] not in KNOWN_ROLES:
            raise AuthError("This account role is no longer supported. Please contact the administrator.")
        token = create_session(user["id"], user["role"])
    except AuthError as exc:
        raise HTTPException(status_code=401, detail=str(exc))

    _record_activity(user, "User login")

    return {
        "status": "success",
        "message": "Logged in successfully.",
        "token": token,
        "user": _public_user(user)
    }




@app.post("/api/auth/google")
def google_login(payload: GoogleLoginRequest):

    if not GOOGLE_CLIENT_ID:
        raise HTTPException(
            status_code=500,
            detail="Google sign-in is not configured on the server."
        )

    try:
        google_info = google_id_token.verify_oauth2_token(
            payload.id_token,
            google_requests.Request(),
            GOOGLE_CLIENT_ID
        )
    except (ValueError, GoogleAuthError):
        raise HTTPException(
            status_code=401,
            detail="Invalid or expired Google ID token."
        )

    google_sub = google_info.get("sub")
    email = google_info.get("email")
    full_name = google_info.get("name")
    email_verified = google_info.get("email_verified")

    if not google_sub or not email or not full_name or email_verified is not True:
        raise HTTPException(
            status_code=401,
            detail="Google account information is incomplete or unverified."
        )

    try:
        user = get_or_create_google_user(
            google_sub=google_sub,
            email=email,
            full_name=full_name
        )

        if user["role"] not in KNOWN_ROLES:
            raise AuthError(
                "This account role is no longer supported. Please contact the administrator."
            )
        if not user.get("is_active", True):
            raise HTTPException(
                status_code=403,
                detail="This account is inactive. Please contact the administrator.",
            )

        token = create_session(user["id"], user["role"])

    except AuthError as exc:
        raise HTTPException(status_code=409, detail=str(exc))

    _record_activity(user, "User login")

    return {
        "status": "success",
        "message": "Logged in successfully with Google.",
        "token": token,
        "user": _public_user(user)
    }


@app.get("/api/auth/me")

def me(

    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme)

):

    token = credentials.credentials if credentials else ""

    user = get_user_by_token(token)



    if user is None:

        raise HTTPException(

            status_code=401,

            detail="Session expired or not logged in."

        )



    return {

        "status": "success",

        "user": _public_user(user)

    }













class ProfileUpdate(BaseModel):

     # Personal information*

    full_name: str | None = Field(default=None, max_length=120)

    contact: str | None = Field(default=None, max_length=60)

    date_of_birth: str | None = None

    gender: str | None = Field(default=None, max_length=30)



     # Address information*

    address: str | None = None

    barangay: str | None = Field(default=None, max_length=100)

    municipality: str | None = Field(default=None, max_length=100)

    province: str | None = Field(default=None, max_length=100)



     # Farm information*

    farm_name: str | None = Field(default=None, max_length=150)

    farm_location: str | None = None

    farm_size: float | None = None

    cacao_variety: str | None = Field(default=None, max_length=100)

    tree_count: int | None = None

    years_experience: int | None = None

    farming_method: str | None = Field(default=None, max_length=100)





class EmailChangeRequest(BaseModel):

    current_password: str = Field(min_length=1)

    new_email: str = Field(min_length=5, max_length=254)





class PasswordChangeRequest(BaseModel):

    current_password: str = Field(min_length=1)

    new_password: str = Field(min_length=8, max_length=128)

    confirm_password: str = Field(min_length=8, max_length=128)





@app.get("/api/auth/profile")

def read_profile(authorization: str = Header(default="")):

    """Activity 3, Part D - *Get current profile*.



    Contract: `200 + user JSON / 401`. Available to any authenticated role.

    """

    user = _require_user(authorization)

    profile = get_profile(user["id"])



    if profile is None:

        raise HTTPException(status_code=401, detail="Session expired or not logged in.")



    return {"status": "success", "user": profile}







@app.put("/api/auth/profile")

def write_profile(

    payload: ProfileUpdate,

    authorization: str = Header(default="")

):

    user = _require_user(authorization)



    if payload.full_name is not None and not payload.full_name.strip():

        raise HTTPException(

            status_code=400,

            detail="The name cannot be empty."

        )



    if payload.farm_size is not None and payload.farm_size < 0:

        raise HTTPException(

            status_code=400,

            detail="Farm size cannot be negative."

        )



    if payload.tree_count is not None and payload.tree_count < 0:

        raise HTTPException(

            status_code=400,

            detail="Tree count cannot be negative."

        )



    if payload.years_experience is not None and payload.years_experience < 0:

        raise HTTPException(

            status_code=400,

            detail="Years of experience cannot be negative."

        )



    try:

        updated = update_user_profile(

            user["id"],

            **payload.model_dump(exclude_unset=True)

        )



    except AuthError as exc:

        raise HTTPException(status_code=400, detail=str(exc))



    if updated is None:
        raise HTTPException(
            status_code=401,
            detail="Session expired or not logged in."
        )

    _record_activity(user, "Profile updated")


    return {

        "status": "success",

        "message": "Profile updated successfully.",

        "user": updated

    }





@app.post("/api/auth/change-email")

def change_email(

    payload: EmailChangeRequest,

    authorization: str = Header(default="")

):

    user = _require_user(authorization)



    try:

        updated = change_user_email(

            user["id"],

            payload.current_password,

            payload.new_email

        )



    except AuthError as exc:

        raise HTTPException(status_code=400, detail=str(exc))

    _record_activity(user, "Email address changed")


    return {

        "status": "success",

        "message": "Email changed successfully.",

        "user": updated

    }





@app.post("/api/auth/change-password")

def change_password(

    payload: PasswordChangeRequest,

    authorization: str = Header(default="")

):

    user = _require_user(authorization)



    if payload.new_password != payload.confirm_password:

        raise HTTPException(

            status_code=400,

            detail="New password and confirmation do not match."

        )



    try:

        change_user_password(

            user["id"],

            payload.current_password,

            payload.new_password

        )



    except AuthError as exc:

        raise HTTPException(status_code=400, detail=str(exc))

    _record_activity(user, "Password changed")


    return {

        "status": "success",

        "message": "Password changed successfully."

    }





@app.post("/api/auth/profile-picture")

async def upload_profile_picture(

    file: UploadFile = File(...),

    authorization: str = Header(default="")

):

    user = _require_user(authorization)



    declared_content_type = (file.content_type or "").split(";")[0].strip().lower()
    if declared_content_type and declared_content_type not in ALLOWED_PROFILE_PICTURE_TYPES:
        raise HTTPException(status_code=422, detail="Only JPG and PNG images are allowed.")

    image_bytes = await file.read()
    if not image_bytes:
        raise HTTPException(status_code=422, detail="The uploaded image is empty.")
    if len(image_bytes) > MAX_PROFILE_PICTURE_BYTES:
        raise HTTPException(status_code=422, detail="Profile picture must not exceed 5MB.")

    detected = _detect_image_type(image_bytes)
    if detected not in ALLOWED_PROFILE_PICTURE_TYPES:
        raise HTTPException(status_code=422, detail="Uploaded file is not a valid image.")
    if declared_content_type and declared_content_type not in {
        detected,
        "image/jpg" if detected == "image/jpeg" else detected,
    }:
        raise HTTPException(
            status_code=422,
            detail="Uploaded file content does not match the declared image type.",
        )
    try:
        with Image.open(io.BytesIO(image_bytes)) as img:
            img.verify()
    except Exception:
        raise HTTPException(
            status_code=422,
            detail="The uploaded image is malformed or unreadable.",
        ) from None

    extension = ".png" if detected == "image/png" else ".jpg"
    filename = f"{uuid.uuid4().hex}{extension}"



    PROFILE_PICTURE_DIR.mkdir(

        parents=True,

        exist_ok=True

    )



    file_path = PROFILE_PICTURE_DIR / filename



    try:

        file_path.write_bytes(image_bytes)



        relative_path = f"/uploads/profile_pictures/{filename}"



        updated = update_user_profile(

            user["id"],

            profile_picture=relative_path

        )



        if updated is None:

            file_path.unlink(missing_ok=True)

            raise HTTPException(

                status_code=404,

                detail="User profile not found."
            )

        _record_activity(user, "Profile picture updated")


    except HTTPException:

        raise



    except Exception:

        file_path.unlink(missing_ok=True)

        raise HTTPException(

            status_code=500,

            detail="Could not save profile picture."

        )



    return {

        "status": "success",

        "message": "Profile picture updated successfully.",

        "profile_picture": relative_path,

        "user": updated

    }



@app.post("/api/auth/logout")

def logout(authorization: str = Header(default="")):

    token = extract_bearer_token(authorization)
    user = get_user_by_token(token)
    if user is not None:
        _record_activity(user, "User logout")
    delete_session(token)



    return {

        "status": "success",

        "message": "Logged out."

    }


# ------------------------------------------------ password reset (unauthenticated)

GENERIC_FORGOT_PASSWORD_RESPONSE = {

    "status": "success",

    "message": "If an account exists for that email, a reset link has been sent."

}

GENERIC_RESET_SUCCESS_RESPONSE = {

    "status": "success",

    "message": "Password updated successfully."

}

INVALID_RESET_LINK_DETAIL = "This reset link is invalid or has expired."

RESET_RATE_LIMIT_DETAIL = "Too many reset requests. Please try again later."

RESET_RATE_LIMIT_MAX = 5

RESET_RATE_LIMIT_WINDOW_SECONDS = 15 * 60


class _RateLimiter:

    """Small in-memory sliding-window limiter shared by the reset endpoints."""

    def __init__(self, max_requests: int, window_seconds: int):
        self.max_requests = max_requests
        self.window_seconds = window_seconds
        self._events: dict[str, deque] = {}
        self._lock = threading.Lock()

    def allow(self, *keys: str) -> bool:
        now = time.monotonic()
        with self._lock:
            # Drop stale buckets so abandoned random keys cannot grow forever.
            for key, events in list(self._events.items()):
                while events and now - events[0] >= self.window_seconds:
                    events.popleft()
                if not events:
                    del self._events[key]

            for key in keys:
                if len(self._events.get(key, ())) >= self.max_requests:
                    return False

            for key in keys:
                self._events.setdefault(key, deque()).append(now)
            return True


reset_request_limiter = _RateLimiter(
    RESET_RATE_LIMIT_MAX, RESET_RATE_LIMIT_WINDOW_SECONDS
)


def _client_ip(request: Request) -> str:
    # X-Forwarded-For is client controlled; the socket peer cannot be rotated
    # by simply changing a header.
    return request.client.host if request.client else "unknown"


def _reset_link_ttl_minutes() -> int:
    raw = os.getenv("CACAO_RESET_TOKEN_TTL_SECONDS", "900")
    try:
        seconds = int(raw)
    except (TypeError, ValueError):
        seconds = 900
    return max(1, (seconds + 59) // 60)


def _password_reset_url(raw_token: str) -> str:
    return f"{FRONTEND_BASE_URL}/reset-password?token={quote(raw_token)}"


@app.post("/api/auth/forgot-password")
def forgot_password(payload: ForgotPasswordRequest, request: Request):

    """Always answer the same way; only an active account receives an email."""
    email = str(payload.email).strip().lower()

    if not reset_request_limiter.allow(
        f"forgot-email:{email}", f"forgot-ip:{_client_ip(request)}"
    ):
        raise HTTPException(status_code=429, detail=RESET_RATE_LIMIT_DETAIL)

    if "@" in email:
        try:
            user = get_user_by_email(email)
        except Exception:
            # Same generic answer as a missing account, with no database detail.
            logger.warning("Password reset account lookup failed.")
            user = None

        if user and user.get("is_active", True):
            try:
                fresh_token = create_password_reset_token(user["id"])
                send_password_reset_email(
                    user["email"],
                    _password_reset_url(fresh_token),
                    _reset_link_ttl_minutes(),
                )
            except Exception:
                # Never log the token, address, SMTP reply or credentials.
                logger.warning("Password reset email could not be delivered.")

    return dict(GENERIC_FORGOT_PASSWORD_RESPONSE)


@app.post("/api/auth/reset-password")
def reset_password(payload: ResetPasswordRequest, request: Request):

    """Redeem a one-time link without requiring an Authorization header."""
    token_key = _hash_reset_token(payload.token)[:16]
    if not reset_request_limiter.allow(
        f"reset-ip:{_client_ip(request)}", f"reset-token:{token_key}"
    ):
        raise HTTPException(status_code=429, detail=RESET_RATE_LIMIT_DETAIL)

    if (
        payload.new_password != payload.confirm_password
        or len(payload.new_password) < 8
    ):
        raise HTTPException(status_code=400, detail=INVALID_RESET_LINK_DETAIL)

    try:
        consume_password_reset_token(payload.token, payload.new_password)
    except PasswordResetError:
        raise HTTPException(status_code=400, detail=INVALID_RESET_LINK_DETAIL)

    return dict(GENERIC_RESET_SUCCESS_RESPONSE)





def _require_admin(authorization: str) -> dict:

    user = _require_user(authorization)



    if user["role"] != "admin":

        raise HTTPException(status_code=403, detail="Admins only.")



    return user



def _require_farmer(authorization: str) -> dict:

    """Only a Farmer may create or read issue reports through the Farmer API."""

    user = _require_user(authorization)

    if user.get("role") != "farmer":

        raise HTTPException(status_code=403, detail="Farmers only.")

    return user





 # ------------------------------------------------------- Account request review















# --------------------------------------------------------------------- /roles*



@app.get("/api/roles")

def list_roles(authorization: str = Header(default="")):

    """The supported Farmer and Admin roles for the application.



    Authenticated only so the admin console can build its role dropdown from

    the same rows that guard the API, instead of a hard-coded copy. Migration

    0005 removes retired rows when no account uses them; any row deliberately

    retained for a legacy account is filtered out so it cannot be reassigned.

    """

    _require_user(authorization)



    rows = [row for row in get_roles() if row["name"] in KNOWN_ROLES]



    return {

        "status": "success",

        "count": len(rows),

        "data": [

            {"name": row["name"], "description": row["description"]}

            for row in rows

        ],

    }



class AdminCreateFarmerRequest(BaseModel):
    full_name: str = Field(min_length=1, max_length=200)
    email: str = Field(min_length=5, max_length=255)
    password: str = Field(min_length=8, max_length=128)
    contact: str = ""
    address: str = ""
    farm_name: str = ""
    farm_location: str = ""
    years_experience: int | None = Field(default=None, ge=0)


class AdminEditFarmerRequest(BaseModel):
    full_name: str | None = Field(default=None, min_length=1, max_length=200)
    email: str | None = Field(default=None, min_length=5, max_length=255)
    contact: str | None = None
    address: str | None = None
    farm_name: str | None = None
    farm_location: str | None = None
    years_experience: int | None = Field(default=None, ge=0)


class RoleRequest(BaseModel):

    role: str = Field(min_length=1, max_length=40)





@app.post("/api/admin/users")
def admin_create_farmer(
    payload: AdminCreateFarmerRequest,
    authorization: str = Header(default="")
):
    actor = _require_admin(authorization)
    try:
        user = create_user(
            full_name=payload.full_name,
            email=payload.email,
            password=payload.password,
            role="farmer",
            contact=payload.contact,
            address=payload.address,
            farm_name=payload.farm_name,
            farm_location=payload.farm_location,
            years_experience=payload.years_experience,
        )
        _record_activity(
            actor,
            "Account created",
            f"Account ID: {user.get('id', 'unknown')}; role: farmer",
        )
        return {"status": "success", "user": user}
    except AuthError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@app.get("/api/admin/users/{user_id}")
def admin_get_user(
    user_id: int,
    authorization: str = Header(default="")
):
    _require_admin(authorization)
    user = get_profile(user_id)
    if user is None:
        raise HTTPException(status_code=404, detail="User account not found.")
    return {"status": "success", "user": user}


@app.patch("/api/admin/users/{user_id}/profile")
def admin_edit_farmer(
    user_id: int,
    payload: AdminEditFarmerRequest,
    authorization: str = Header(default="")
):
    actor = _require_admin(authorization)

    existing = get_profile(user_id)
    if existing is None:
        raise HTTPException(status_code=404, detail="User account not found.")
    if existing.get("role") != "farmer":
        raise HTTPException(status_code=403, detail="Only Farmer accounts can be edited here.")

    fields = payload.model_dump(exclude_unset=True)
    try:
        updated = update_user_profile(user_id, **fields)
    except AuthError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    if updated is None:
        raise HTTPException(status_code=404, detail="User account not found.")
    _record_activity(actor, "Account profile updated", f"Account ID: {user_id}")
    return {"status": "success", "user": updated}


@app.patch("/api/admin/users/{user_id}/status")
def admin_set_farmer_status(
    user_id: int,
    payload: dict,
    authorization: str = Header(default="")
):
    actor = _require_admin(authorization)
    if user_id == actor["id"]:
        raise HTTPException(status_code=400, detail="You cannot deactivate your own account.")
    is_active = payload.get("is_active")
    if not isinstance(is_active, bool):
        raise HTTPException(status_code=400, detail="is_active must be true or false.")
    updated = set_user_active(user_id, is_active)
    if updated is None:
        raise HTTPException(status_code=404, detail="Farmer account not found.")
    state = "active" if is_active else "inactive"
    _record_activity(
        actor,
        "Account status changed",
        f"Account ID: {user_id}; status: {state}",
    )
    return {"status": "success", "user": updated}


@app.delete("/api/admin/users/{user_id}")
def admin_delete_user(
    user_id: int,
    authorization: str = Header(default="")
):
    actor = _require_admin(authorization)
    if user_id == actor["id"]:
        raise HTTPException(
            status_code=400,
            detail="You cannot delete your own account.",
        )
    if not delete_user_account(user_id):
        raise HTTPException(status_code=404, detail="User account not found.")
    _record_activity(actor, "Account deleted", f"Account ID: {user_id}")
    return {
        "status": "success",
        "message": "User account deleted. Historical batch records were retained.",
    }


@app.patch("/api/admin/users/{user_id}")

def admin_update_user_role(

    user_id: int,

    payload: RoleRequest,

    authorization: str = Header(default="")

):

    """Assigns one of the supported Farmer and Admin roles.



    Self-assignment is refused: an administrator who demotes their own

    account locks everybody out of the admin console.

    """

    actor = _require_admin(authorization)



    role = _normalise_role(payload.role)



    if role is None or role not in KNOWN_ROLES:

        raise HTTPException(

            status_code=400,

            detail=(

                "Unknown role. Pick one of: "

                + ", ".join(sorted(KNOWN_ROLES)) + "."

            )

        )



    if user_id == actor["id"]:

        raise HTTPException(

            status_code=400,

            detail="You cannot change your own role."

        )



    try:

        updated = update_user_role(user_id, role)

    except AuthError as exc:

        raise HTTPException(status_code=400, detail=str(exc)) from exc



    if updated is None:

        raise HTTPException(status_code=404, detail="No account with that id.")

    _record_activity(
        actor,
        "Account role changed",
        f"Account ID: {user_id}; role: {updated.get('role', role)}",
    )

    return {"status": "success", "user": updated}





@app.get("/api/admin/users")

def admin_list_users(authorization: str = Header(default="")):

    _require_admin(authorization)



    rows = list_users()



    users = []

    for row in rows:

        users.append({

            "id": row[0],

            "full_name": row[1],

            "email": row[2],

            "role": row[3],

            "created_at": row[4],
            "is_active": row[5] if len(row) > 5 else True,

        })



    return {

        "status": "success",

        "count": len(users),

        "data": users

    }



@app.get("/api/admin/activity")

def admin_list_activity_logs(

    authorization: str = Header(default=""),

    limit: int = Query(default=200, ge=1, le=500)

):

    _require_admin(authorization)



    activities = get_all_activity_logs(limit)



    return {

        "status": "success",

        "count": len(activities),

        "data": activities

    }



def _clean_issue_report_payload(payload: IssueReportRequest) -> dict:

    """Second validation pass after trimming whitespace on the server."""

    title = payload.title.strip()

    category = payload.category.strip()

    location = payload.location.strip()

    description = payload.description.strip()

    client_request_id = (payload.client_request_id or "").strip() or None

    if len(title) < 5:
        raise HTTPException(
            status_code=400, detail="Report title must be at least 5 characters."
        )

    if category not in ISSUE_REPORT_CATEGORIES:
        raise HTTPException(status_code=400, detail="Unknown report category.")

    if not location:
        raise HTTPException(
            status_code=400, detail="Please enter the location or batch name."
        )

    if len(description) < 15:
        raise HTTPException(
            status_code=400, detail="Please describe the problem in at least 15 characters."
        )

    return {
        "title": title,
        "category": category,
        "location": location,
        "description": description,
        "client_request_id": client_request_id,
    }



@app.post("/api/reports/issues")
def submit_issue_report(
    payload: IssueReportRequest,
    authorization: str = Header(default=""),
):
    """Saves an issue report for the authenticated Farmer only."""

    farmer = _require_farmer(authorization)

    values = _clean_issue_report_payload(payload)

    try:
        report, duplicate = create_issue_report(
            farmer_id=int(farmer["id"]),
            **values,
        )
    except Exception:
        logger.exception("Could not save an issue report.")
        raise HTTPException(
            status_code=500, detail="Could not save your report. Please try again."
        )

    return {
        "status": "success",
        "data": report,
        "duplicate": duplicate,
    }



@app.get("/api/reports/issues")
def list_my_issue_reports(authorization: str = Header(default="")):
    """Returns only the authenticated Farmer's saved reports."""

    farmer = _require_farmer(authorization)

    try:
        reports = list_issue_reports_for_user(int(farmer["id"]))
    except Exception:
        logger.exception("Could not list issue reports for a Farmer.")
        raise HTTPException(
            status_code=500, detail="Could not load your reports. Please try again."
        )

    return {
        "status": "success",
        "count": len(reports),
        "data": reports,
    }



@app.get("/api/admin/reports/issues")
def admin_list_issue_reports(
    authorization: str = Header(default=""),
    limit: int = Query(default=200, ge=1, le=500),
):
    """Admin review queue for every Farmer-submitted report."""

    _require_admin(authorization)

    try:
        reports = list_all_issue_reports(limit)
    except Exception:
        logger.exception("Could not list issue reports for an Admin.")
        raise HTTPException(
            status_code=500, detail="Could not load issue reports. Please try again."
        )

    return {
        "status": "success",
        "count": len(reports),
        "data": reports,
    }



@app.patch("/api/admin/reports/issues/{report_id}/status")
def admin_update_issue_report_status(
    report_id: int,
    payload: IssueReportStatusRequest,
    authorization: str = Header(default=""),
):
    """Moves one report through the small review workflow the UI already uses."""

    _require_admin(authorization)

    status = payload.status.strip()

    if status not in ISSUE_REPORT_STATUSES:
        raise HTTPException(status_code=400, detail="Unknown report status.")

    try:
        report = update_issue_report_status(report_id, status)
    except Exception:
        logger.exception("Could not update an issue report status.")
        raise HTTPException(
            status_code=500, detail="Could not update the report. Please try again."
        )

    if report is None:
        raise HTTPException(status_code=404, detail="Issue report not found.")

    return {
        "status": "success",
        "data": report,
    }



@app.get("/")

def root():

    """Ang web frontend naa na sa frontend/ (Flutter app). API ra ang giserve niini."""

    return {

        "service": "CacaoGrade AI",

        "docs": "/docs",

        "health": "/health",

        "auth": "/api/auth/login",

        "endpoints": {

            "classify": "/api/classify",

            "history": "/api/history",

            "batches": "/api/batches",

            "trends": "/api/trends",

            "roles": "/api/roles",

            "admin_users": "/api/admin/users",

            "admin_set_role": "PATCH /api/admin/users/{id}",

        },

    }