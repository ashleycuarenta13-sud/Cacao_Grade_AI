import hashlib

import hmac

import json

import os

import re

import secrets

import time

from base64 import urlsafe_b64decode, urlsafe_b64encode

from pathlib import Path



from database import get_connection



PBKDF2_ITERATIONS = 260_000

JWT_ALGORITHM = "HS256"

JWT_ISSUER = "cacao-grade-ai"

JWT_TTL_SECONDS = int(os.getenv("CACAO_JWT_TTL", str(60 * 60 * 12)))

_SECRET_FILE = Path(__file__).resolve().parent / ".jwt_secret"





class AuthError(Exception):

    """Raised for registration, login, and account-update problems."""





class TokenError(Exception):

    """Raised when a bearer token cannot be trusted."""



class PasswordResetError(Exception):

    """Raised when a password-reset link is invalid, expired or already used."""





def _secret() -> bytes:

    env = os.getenv("CACAO_JWT_SECRET") or os.getenv("JWT_SECRET")

    if env:

        return env.encode("utf-8")

    if _SECRET_FILE.exists():

        return _SECRET_FILE.read_bytes().strip()

    key = secrets.token_hex(32).encode("utf-8")

    _SECRET_FILE.write_bytes(key)

    return key





def _b64url(data: bytes) -> str:

    return urlsafe_b64encode(data).decode("ascii").rstrip("=")





def _b64url_decode(value: str) -> bytes:

    return urlsafe_b64decode(value + "=" * (-len(value) % 4))





def hmac_digest(signing_input: str) -> bytes:

    return hmac.new(

        _secret(), signing_input.encode("ascii"), hashlib.sha256

    ).digest()





def issue_jwt(user_id: int, role: str, jti: str) -> str:

    now = int(time.time())

    header = {"alg": JWT_ALGORITHM, "typ": "JWT"}

    claims = {

        "sub": user_id,

        "role": role,

        "jti": jti,

        "iat": now,

        "exp": now + JWT_TTL_SECONDS,

        "iss": JWT_ISSUER,

    }

    signing_input = (

        f"{_b64url(json.dumps(header, separators=(',', ':')).encode())}."

        f"{_b64url(json.dumps(claims, separators=(',', ':')).encode())}"

    )

    return f"{signing_input}.{_b64url(hmac_digest(signing_input))}"





def decode_jwt(token: str) -> dict:

    parts = token.split(".")

    if len(parts) != 3:

        raise TokenError("Malformed token.")

    signing_input = f"{parts[0]}.{parts[1]}"

    try:

        actual = _b64url_decode(parts[2])

        claims = json.loads(_b64url_decode(parts[1]))

    except Exception as exc:

        raise TokenError("Malformed token.") from exc

    if not secrets.compare_digest(hmac_digest(signing_input), actual):

        raise TokenError("Bad signature.")

    if claims.get("iss") != JWT_ISSUER:

        raise TokenError("Unexpected token issuer.")

    try:

        exp = int(claims["exp"])

    except (KeyError, TypeError, ValueError) as exc:

        raise TokenError("Token has no expiry.") from exc

    if exp < int(time.time()):

        raise TokenError("Session expired.")

    return claims





def init_auth_db():

    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute("""

            CREATE TABLE IF NOT EXISTS users (

                id SERIAL PRIMARY KEY,

                full_name TEXT NOT NULL,

                email TEXT NOT NULL UNIQUE,

                password_hash TEXT NOT NULL,

                role TEXT NOT NULL DEFAULT 'farmer',

                contact TEXT DEFAULT '',

                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP

            )

        """)



        profile_columns = {

            "contact": "TEXT DEFAULT ''",

            "profile_picture": "TEXT DEFAULT ''",

            "date_of_birth": "DATE",

            "gender": "TEXT DEFAULT ''",

            "address": "TEXT DEFAULT ''",

            "barangay": "TEXT DEFAULT ''",

            "municipality": "TEXT DEFAULT ''",

            "province": "TEXT DEFAULT ''",

            "farm_name": "TEXT DEFAULT ''",

            "farm_location": "TEXT DEFAULT ''",

            "farm_size": "NUMERIC(12,2)",

            "cacao_variety": "TEXT DEFAULT ''",

            "tree_count": "INTEGER",

            "years_experience": "INTEGER",

            "farming_method": "TEXT DEFAULT ''",

            "google_sub": "TEXT",

            # Existing get_user_by_email()/login queries and the admin deactivate
            # action already depend on this column; keep fresh databases in sync.
            "is_active": "BOOLEAN NOT NULL DEFAULT TRUE",

        }

        for column, definition in profile_columns.items():

            cursor.execute(

                f"ALTER TABLE users ADD COLUMN IF NOT EXISTS {column} {definition}"

            )

        cursor.execute("""

            CREATE UNIQUE INDEX IF NOT EXISTS users_google_sub_unique

            ON users (google_sub)

            WHERE google_sub IS NOT NULL

        """)



        cursor.execute("""

            ALTER TABLE users

            ADD COLUMN IF NOT EXISTS role_id INTEGER REFERENCES roles(id)

        """)

        cursor.execute("""

            UPDATE users

            SET role_id = roles.id

            FROM roles

            WHERE roles.name = users.role AND users.role_id IS NULL

        """)

        cursor.execute("""

            CREATE TABLE IF NOT EXISTS sessions (

                id SERIAL PRIMARY KEY,

                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,

                token TEXT NOT NULL UNIQUE,

                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP

            )

        """)

        # Password-reset links are single-use. Only the SHA-256 digest of the
        # raw token is stored, so a database leak cannot reveal a live link.
        cursor.execute("""

            CREATE TABLE IF NOT EXISTS password_reset_tokens (

                id SERIAL PRIMARY KEY,

                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,

                token_hash TEXT NOT NULL UNIQUE,

                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,

                expires_at TIMESTAMP NOT NULL,

                used_at TIMESTAMP

            )

        """)

        # token_hash already has a UNIQUE constraint/index; these cover the
        # per-user cleanup and the startup expiry purge.
        cursor.execute("""

            CREATE INDEX IF NOT EXISTS idx_password_reset_tokens_user_created

            ON password_reset_tokens (user_id, created_at)

        """)

        cursor.execute("""

            CREATE INDEX IF NOT EXISTS idx_password_reset_tokens_expires

            ON password_reset_tokens (expires_at)

        """)

        conn.commit()

    except Exception:

        conn.rollback()

        raise

    finally:

        cursor.close()

        conn.close()

    print("Auth tables are ready!")





def hash_password(password: str) -> str:

    salt = secrets.token_hex(16)

    digest = hashlib.pbkdf2_hmac(

        "sha256", password.encode("utf-8"),

        bytes.fromhex(salt), PBKDF2_ITERATIONS

    )

    return f"pbkdf2_sha256${PBKDF2_ITERATIONS}${salt}${digest.hex()}"





def verify_password(password: str, stored: str) -> bool:

    try:

        algorithm, iterations, salt, expected = stored.split("$")

        if algorithm != "pbkdf2_sha256":

            return False

        digest = hashlib.pbkdf2_hmac(

            "sha256", password.encode("utf-8"),

            bytes.fromhex(salt), int(iterations)

        )

        return secrets.compare_digest(digest.hex(), expected)

    except (ValueError, TypeError, AttributeError):

        return False





def _normalise_email(email: str) -> str:

    return email.strip().lower()





def _user_dict(row) -> dict:

    return {

        "id": row[0],

        "full_name": row[1],

        "email": row[2],

        "role": row[3],

        "created_at": row[4],
        "is_active": row[5] if len(row) > 5 else True,

    }





def create_user(
    full_name: str,
    email: str,
    password: str,
    role: str = "farmer",
    contact: str = "",
    address: str = "",
    farm_name: str = "",
    farm_location: str = "",
    years_experience: int | None = None,
) -> dict:
    """Create a password account and save optional farmer profile details.

    The optional fields keep existing callers (including admin-created users)
    backward compatible while allowing farmer registration to save its
    additional information in the same transaction.
    """
    email = _normalise_email(email)
    full_name = full_name.strip()
    contact = contact.strip()
    address = address.strip()
    farm_name = farm_name.strip()
    farm_location = farm_location.strip()

    if not full_name:
        raise AuthError("Please enter your full name.")
    if years_experience is not None and years_experience < 0:
        raise AuthError("Years of farming experience cannot be negative.")

    password_hash = hash_password(password)
    conn = get_connection()
    cursor = conn.cursor()
    try:
        cursor.execute("""
            INSERT INTO users (
                full_name,
                email,
                password_hash,
                role,
                role_id,
                contact,
                address,
                farm_name,
                farm_location,
                years_experience
            )
            VALUES (
                %s, %s, %s, %s,
                (SELECT id FROM roles WHERE name = %s),
                %s, %s, %s, %s, %s
            )
            RETURNING id, full_name, email, role, created_at
        """, (
            full_name,
            email,
            password_hash,
            role,
            role,
            contact,
            address,
            farm_name,
            farm_location,
            years_experience,
        ))
        row = cursor.fetchone()
        if row is None:
            raise AuthError("Could not create the account.")
        conn.commit()
        return _user_dict(row)
    except AuthError:
        conn.rollback()
        raise
    except Exception as exc:
        conn.rollback()
        if "duplicate key" in str(exc).lower():
            raise AuthError("An account with this email already exists.") from exc
        raise AuthError("Could not create the account.") from exc
    finally:
        cursor.close()
        conn.close()


def get_user_by_email(email: str):

    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute("""

            SELECT id, full_name, email, password_hash, role, created_at, is_active

            FROM users WHERE email = %s

        """, (_normalise_email(email),))

        row = cursor.fetchone()

        if row is None:

            return None

        return {

            "id": row[0],

            "full_name": row[1],

            "email": row[2],

            "password_hash": row[3],

            "role": row[4],

            "created_at": row[5],
            "is_active": row[6],

        }

    finally:

        cursor.close()

        conn.close()



def get_or_create_google_user(google_sub: str, email: str, full_name: str) -> dict:

    google_sub = google_sub.strip()

    email = _normalise_email(email)

    full_name = full_name.strip()



    if not google_sub or not email or not full_name:

        raise AuthError("Google account information is incomplete.")



    conn = get_connection()

    cursor = conn.cursor()



    try:

        # Find an existing Google-linked account.*

        cursor.execute("""

            SELECT id, full_name, email, role, created_at

            FROM users

            WHERE google_sub = %s

        """, (google_sub,))



        row = cursor.fetchone()



        if row:

            return _user_dict(row)



        # Do not automatically link an existing password account.*

        cursor.execute(

            "SELECT id FROM users WHERE email = %s",

            (email,)

        )



        if cursor.fetchone():

            raise AuthError(

                "An account with this email already exists. "

                "Please log in using your password first."

            )



        # New Google accounts receive the default farmer role.*

        temporary_password = secrets.token_urlsafe(32)

        password_hash = hash_password(temporary_password)



        cursor.execute("""

            INSERT INTO users (

                full_name, email, password_hash, role, role_id, google_sub

            )

            VALUES (

                %s, %s, %s, 'farmer',

                (SELECT id FROM roles WHERE name = 'farmer'),

                %s

            )

            RETURNING id, full_name, email, role, created_at

        """, (full_name, email, password_hash, google_sub))



        row = cursor.fetchone()

        conn.commit()



        return _user_dict(row)



    except AuthError:

        conn.rollback()

        raise

    except Exception as exc:

        conn.rollback()

        raise AuthError("Could not sign in with this Google account.") from exc

    finally:

        cursor.close()

        conn.close()



def authenticate(email: str, password: str) -> dict:

    user = get_user_by_email(email)

    if user is None or not verify_password(password, user["password_hash"]):

        raise AuthError("Incorrect email or password.")

    if not user.get("is_active", True):
        raise AuthError("This account is deactivated. Please contact the administrator.")

    return _user_dict((
        user["id"], user["full_name"], user["email"],
        user["role"], user["created_at"], user["is_active"]
    ))





def create_session(user_id: int, role: str = "farmer") -> str:

    jti = secrets.token_hex(32)

    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute(

            "INSERT INTO sessions (user_id, token) VALUES (%s, %s)",

            (user_id, jti)

        )

        conn.commit()

    except Exception:

        conn.rollback()

        raise

    finally:

        cursor.close()

        conn.close()

    return issue_jwt(user_id, role, jti)





def get_user_by_token(token: str):

    if not token:

        return None

    try:

        claims = decode_jwt(token)

    except TokenError:

        return None

    jti = claims.get("jti")

    if not isinstance(jti, str) or not jti:

        return None



    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute("""

            SELECT u.id, u.full_name, u.email, u.role, u.created_at, u.is_active

            FROM sessions s

            JOIN users u ON u.id = s.user_id

            WHERE s.token = %s AND u.is_active = TRUE

        """, (jti,))

        row = cursor.fetchone()

        return _user_dict(row) if row else None

    finally:

        cursor.close()

        conn.close()





def delete_session(token: str) -> bool:

    if not token:

        return False

    try:

        claims = decode_jwt(token)

    except TokenError:

        return False

    jti = claims.get("jti")

    if not isinstance(jti, str) or not jti:

        return False



    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute("DELETE FROM sessions WHERE token = %s", (jti,))

        deleted = cursor.rowcount

        conn.commit()

        return deleted > 0

    except Exception:

        conn.rollback()

        raise

    finally:

        cursor.close()

        conn.close()





def purge_expired_sessions() -> int:

    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute(

            "DELETE FROM sessions WHERE created_at < NOW() - (%s || ' seconds')::interval",

            (str(JWT_TTL_SECONDS),)

        )

        removed = cursor.rowcount

        conn.commit()

        if removed:

            print(f"Purged {removed} expired session(s).")

        return removed

    except Exception:

        conn.rollback()

        raise

    finally:

        cursor.close()

        conn.close()





DEFAULT_RESET_TOKEN_TTL_SECONDS = 900

MIN_RESET_PASSWORD_LENGTH = 8



def _reset_token_ttl_seconds() -> int:
    """Reset-link lifetime from the environment, with a safe 15-minute default."""
    raw = os.getenv("CACAO_RESET_TOKEN_TTL_SECONDS", str(DEFAULT_RESET_TOKEN_TTL_SECONDS))
    try:
        ttl = int(raw)
    except (TypeError, ValueError):
        ttl = DEFAULT_RESET_TOKEN_TTL_SECONDS
    return ttl if ttl > 0 else DEFAULT_RESET_TOKEN_TTL_SECONDS



def _hash_reset_token(token: str) -> str:
    """Digest stored for a reset link; the raw token is never persisted."""
    return hashlib.sha256(token.encode("utf-8")).hexdigest()



def create_password_reset_token(user_id, ttl_seconds=None) -> str:
    """Creates a single-use reset token and returns its raw value exactly once.

    Only the SHA-256 hex digest is written to the database. The expiry is
    computed by PostgreSQL from CACAO_RESET_TOKEN_TTL_SECONDS (default 900s).
    """
    ttl = _reset_token_ttl_seconds() if ttl_seconds is None else int(ttl_seconds)
    if ttl <= 0:
        raise PasswordResetError("Invalid reset token lifetime.")

    raw_token = secrets.token_urlsafe(32)
    token_hash = _hash_reset_token(raw_token)

    conn = get_connection()
    cursor = conn.cursor()
    try:
        cursor.execute("""
            INSERT INTO password_reset_tokens (user_id, token_hash, expires_at)
            VALUES (
                %s, %s,
                CURRENT_TIMESTAMP + (%s || ' seconds')::interval
            )
        """, (user_id, token_hash, str(ttl)))
        conn.commit()
        return raw_token
    except Exception:
        conn.rollback()
        raise
    finally:
        cursor.close()
        conn.close()



def consume_password_reset_token(token: str, new_password: str):
    """Atomically redeems a reset link and returns the affected user's id.

    The token row is locked with SELECT ... FOR UPDATE inside one transaction,
    so two concurrent redemptions cannot both succeed. On success all sessions
    for that user and every other outstanding reset token are invalidated.
    Neither the raw token nor the password is ever logged.
    """
    if not token or not isinstance(token, str):
        raise PasswordResetError("This reset link is invalid or has expired.")
    if not isinstance(new_password, str) or len(new_password) < MIN_RESET_PASSWORD_LENGTH:
        raise PasswordResetError("New password must contain at least 8 characters.")

    token_hash = _hash_reset_token(token)

    conn = get_connection()
    cursor = conn.cursor()
    try:
        cursor.execute("""
            SELECT id, user_id
            FROM password_reset_tokens
            WHERE token_hash = %s
              AND used_at IS NULL
              AND expires_at > NOW()
            FOR UPDATE
        """, (token_hash,))
        row = cursor.fetchone()

        if row is None:
            conn.rollback()
            raise PasswordResetError("This reset link is invalid or has expired.")

        token_id, user_id = row

        cursor.execute("""
            UPDATE users SET password_hash = %s WHERE id = %s RETURNING id
        """, (hash_password(new_password), user_id))
        if cursor.fetchone() is None:
            conn.rollback()
            raise PasswordResetError("This reset link is invalid or has expired.")

        cursor.execute(
            "UPDATE password_reset_tokens SET used_at = NOW() WHERE id = %s",
            (token_id,),
        )
        # A password change logs every existing session out and burns every
        # other link that had been issued for this account.
        cursor.execute("DELETE FROM sessions WHERE user_id = %s", (user_id,))
        cursor.execute("""
            UPDATE password_reset_tokens SET used_at = NOW()
            WHERE user_id = %s AND used_at IS NULL
        """, (user_id,))

        conn.commit()
        return user_id
    except PasswordResetError:
        conn.rollback()
        raise
    except Exception:
        conn.rollback()
        raise
    finally:
        cursor.close()
        conn.close()



def purge_expired_password_reset_tokens() -> int:
    """Deletes expired and already-consumed reset tokens."""
    conn = get_connection()
    cursor = conn.cursor()
    try:
        cursor.execute("""
            DELETE FROM password_reset_tokens
            WHERE used_at IS NOT NULL OR expires_at <= NOW()
        """)
        removed = cursor.rowcount
        conn.commit()
        if removed:
            print(f"Purged {removed} expired password-reset token(s).")
        return removed
    except Exception:
        conn.rollback()
        raise
    finally:
        cursor.close()
        conn.close()



def extract_bearer_token(authorization: str) -> str:

    if not authorization:

        return ""

    parts = authorization.split(" ", 1)

    if len(parts) != 2 or parts[0].lower() != "bearer":

        return ""

    return parts[1].strip()





def list_users():

    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute("""

            SELECT id, full_name, email, role, created_at, is_active

            FROM users ORDER BY created_at DESC

        """)

        return cursor.fetchall()

    finally:

        cursor.close()

        conn.close()



def delete_user_account(user_id: int) -> bool:
    """Delete an account while retaining its historical batch records."""
    conn = get_connection()
    cursor = conn.cursor()
    try:
        cursor.execute("SELECT id FROM users WHERE id = %s FOR UPDATE", (user_id,))
        if cursor.fetchone() is None:
            return False

        # batches.farmer_id is CASCADE-linked to users; detach it first so
        # deleting an account does not erase its submitted batch history.
        cursor.execute(
            "UPDATE batches SET farmer_id = NULL WHERE farmer_id = %s",
            (user_id,),
        )
        cursor.execute("DELETE FROM users WHERE id = %s", (user_id,))
        deleted = cursor.rowcount == 1
        conn.commit()
        return deleted
    except Exception:
        conn.rollback()
        raise
    finally:
        cursor.close()
        conn.close()



def update_user_role(user_id: int, role: str) -> dict | None:

    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute("SELECT id FROM roles WHERE name = %s", (role,))

        row = cursor.fetchone()

        if row is None:

            raise AuthError("That role is not registered in the roles table.")

        cursor.execute("""

            UPDATE users SET role = %s, role_id = %s

            WHERE id = %s

            RETURNING id, full_name, email, role, created_at

        """, (role, row[0], user_id))

        updated = cursor.fetchone()

        if updated is None:

            conn.rollback()

            return None

        conn.commit()

        return _user_dict(updated)

    except AuthError:

        conn.rollback()

        raise

    except Exception as exc:

        conn.rollback()

        raise AuthError("Could not change the account role.") from exc

    finally:

        cursor.close()

        conn.close()





_PROFILE_COLUMNS = """

    id, full_name, email, role, contact, created_at,

    profile_picture, date_of_birth, gender, address,

    barangay, municipality, province, farm_name,

    farm_location, farm_size, cacao_variety,

    tree_count, years_experience, farming_method

"""





def _normalize_profile_picture(value) -> str:
    """Normalize legacy profile picture references to canonical upload paths.

    Canonical stored form: /uploads/profile_pictures/<filename>
    Legacy bare filenames are resolved to that path for backward compatibility.
    Empty/URLs/absolute upload paths are preserved.
    """
    raw = str(value or "").strip()
    if not raw:
        return ""
    if raw.startswith("http://") or raw.startswith("https://"):
        return raw
    if raw.startswith("/uploads/profile_pictures/"):
        return raw
    if raw.startswith("/uploads/"):
        return raw
    # Legacy bare filename or Windows-style name - keep only basename.
    name = raw.replace("\\", "/").split("/")[-1].strip()
    if not name:
        return ""
    if re.fullmatch(r"[A-Za-z0-9._-]+\.(?:jpg|jpeg|png)", name, re.IGNORECASE):
        return f"/uploads/profile_pictures/{name}"
    return raw


def _profile_dict(row) -> dict:

    return {

        "id": row[0],

        "full_name": row[1],

        "email": row[2],

        "role": row[3],

        "contact": row[4] or "",

        "created_at": row[5],

        "profile_picture": _normalize_profile_picture(row[6]),

        "date_of_birth": row[7].isoformat() if row[7] else None,

        "gender": row[8] or "",

        "address": row[9] or "",

        "barangay": row[10] or "",

        "municipality": row[11] or "",

        "province": row[12] or "",

        "farm_name": row[13] or "",

        "farm_location": row[14] or "",

        "farm_size": float(row[15]) if row[15] is not None else None,

        "cacao_variety": row[16] or "",

        "tree_count": row[17],

        "years_experience": row[18],

        "farming_method": row[19] or "",

    }





def get_profile(user_id: int) -> dict | None:

    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute(

            f"SELECT {_PROFILE_COLUMNS} FROM users WHERE id = %s",

            (user_id,)

        )

        row = cursor.fetchone()

        return _profile_dict(row) if row else None

    finally:

        cursor.close()

        conn.close()





def update_user_profile(user_id: int, full_name=None, contact=None,

                        email=None, **fields) -> dict | None:

    # One unified updater handles both normal profile fields and profile_picture.*

    allowed = {

        "profile_picture", "date_of_birth", "gender", "address",

        "barangay", "municipality", "province", "farm_name",

        "farm_location", "farm_size", "cacao_variety", "tree_count",

        "years_experience", "farming_method",

    }

    unknown = set(fields) - allowed

    if unknown:

        raise AuthError(f"Invalid profile fields: {', '.join(sorted(unknown))}")



    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute(

            "SELECT full_name, email, contact FROM users WHERE id = %s",

            (user_id,)

        )

        current = cursor.fetchone()

        if current is None:

            return None



        new_name = full_name.strip() if full_name is not None else current[0]

        new_contact = contact.strip() if contact is not None else (current[2] or "")

        new_email = _normalise_email(email) if email is not None else current[1]



        if not new_name:

            raise AuthError("The name cannot be empty.")

        if email is not None and (

            "@" not in new_email or "." not in new_email.split("@")[-1]

        ):

            raise AuthError("Enter a valid email address.")

        if fields.get("farm_size") is not None and float(fields["farm_size"]) < 0:

            raise AuthError("Farm size cannot be negative.")

        for key in ("tree_count", "years_experience"):

            if fields.get(key) is not None and int(fields[key]) < 0:

                raise AuthError(f"{key.replace('_', ' ').title()} cannot be negative.")



        normalized_fields = dict(fields)
        if "profile_picture" in normalized_fields and normalized_fields["profile_picture"] is not None:
            normalized_fields["profile_picture"] = _normalize_profile_picture(
                normalized_fields["profile_picture"]
            )

        assignments = ["full_name = %s", "contact = %s", "email = %s"]

        values = [new_name, new_contact, new_email]

        for column, value in normalized_fields.items():

            assignments.append(f"{column} = %s")

            values.append(value)

        values.append(user_id)



        cursor.execute(

            f"""

            UPDATE users

            SET {", ".join(assignments)}

            WHERE id = %s

            RETURNING {_PROFILE_COLUMNS}

            """,

            tuple(values)

        )

        row = cursor.fetchone()

        conn.commit()

        return _profile_dict(row) if row else None

    except AuthError:

        conn.rollback()

        raise

    except Exception as exc:

        conn.rollback()

        if "duplicate key" in str(exc).lower():

            raise AuthError("Another account already uses this email.") from exc

        raise AuthError("Could not update the profile.") from exc

    finally:

        cursor.close()

        conn.close()





def change_user_email(user_id: int, current_password: str,

                      new_email: str) -> dict:

    new_email = _normalise_email(new_email)

    if "@" not in new_email or "." not in new_email.split("@")[-1]:

        raise AuthError("Please enter a valid email address.")



    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute("SELECT password_hash FROM users WHERE id = %s", (user_id,))

        row = cursor.fetchone()

        if row is None:

            raise AuthError("Account not found.")

        if not verify_password(current_password, row[0]):

            raise AuthError("Current password is incorrect.")



        cursor.execute(

            f"""

            UPDATE users SET email = %s

            WHERE id = %s

            RETURNING {_PROFILE_COLUMNS}

            """,

            (new_email, user_id)

        )

        updated = cursor.fetchone()

        if updated is None:

            raise AuthError("Account not found.")

        conn.commit()

        return _profile_dict(updated)

    except AuthError:

        conn.rollback()

        raise

    except Exception as exc:

        conn.rollback()

        if "duplicate key" in str(exc).lower():

            raise AuthError("Another account already uses this email.") from exc

        raise AuthError("Could not change email.") from exc

    finally:

        cursor.close()

        conn.close()





def change_user_password(user_id: int, current_password: str,

                         new_password: str) -> None:

    if len(new_password) < 8:

        raise AuthError("New password must contain at least 8 characters.")



    conn = get_connection()

    cursor = conn.cursor()

    try:

        cursor.execute("SELECT password_hash FROM users WHERE id = %s", (user_id,))

        row = cursor.fetchone()

        if row is None:

            raise AuthError("Account not found.")

        if not verify_password(current_password, row[0]):

            raise AuthError("Current password is incorrect.")



        cursor.execute(

            "UPDATE users SET password_hash = %s WHERE id = %s",

            (hash_password(new_password), user_id)

        )
        # Revoke all existing sessions so a stolen session cannot survive a
        # password change. This matches the password reset flow.
        cursor.execute("DELETE FROM sessions WHERE user_id = %s", (user_id,))

        conn.commit()

    except AuthError:

        conn.rollback()

        raise

    except Exception as exc:

        conn.rollback()

        raise AuthError("Could not change password.") from exc

    finally:

        cursor.close()

        conn.close()



def set_user_active(user_id: int, is_active: bool) -> dict | None:
    conn = get_connection()
    cursor = conn.cursor()
    try:
        cursor.execute("""
            UPDATE users
            SET is_active = %s
            WHERE id = %s AND role = 'farmer'
            RETURNING id, full_name, email, role, created_at, is_active
        """, (is_active, user_id))
        row = cursor.fetchone()
        conn.commit()
        return _user_dict(row) if row else None
    except Exception:
        conn.rollback()
        raise
    finally:
        cursor.close()
        conn.close()
