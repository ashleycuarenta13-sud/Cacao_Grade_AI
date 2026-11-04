import hashlib
import hmac
import json
import os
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
        }
        for column, definition in profile_columns.items():
            cursor.execute(
                f"ALTER TABLE users ADD COLUMN IF NOT EXISTS {column} {definition}"
            )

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
    }


def create_user(full_name: str, email: str, password: str,
                role: str = "farmer") -> dict:
    email = _normalise_email(email)
    password_hash = hash_password(password)
    conn = get_connection()
    cursor = conn.cursor()
    try:
        cursor.execute("""
            INSERT INTO users (full_name, email, password_hash, role, role_id)
            VALUES (%s, %s, %s, %s, (SELECT id FROM roles WHERE name = %s))
            RETURNING id, full_name, email, role, created_at
        """, (full_name.strip(), email, password_hash, role, role))
        row = cursor.fetchone()
        conn.commit()
        return _user_dict(row)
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
            SELECT id, full_name, email, password_hash, role, created_at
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
        }
    finally:
        cursor.close()
        conn.close()


def authenticate(email: str, password: str) -> dict:
    user = get_user_by_email(email)
    if user is None or not verify_password(password, user["password_hash"]):
        raise AuthError("Incorrect email or password.")
    return _user_dict((
        user["id"], user["full_name"], user["email"],
        user["role"], user["created_at"]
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
            SELECT u.id, u.full_name, u.email, u.role, u.created_at
            FROM sessions s
            JOIN users u ON u.id = s.user_id
            WHERE s.token = %s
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
            SELECT id, full_name, email, role, created_at
            FROM users ORDER BY created_at DESC
        """)
        return cursor.fetchall()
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


def _profile_dict(row) -> dict:
    return {
        "id": row[0],
        "full_name": row[1],
        "email": row[2],
        "role": row[3],
        "contact": row[4] or "",
        "created_at": row[5],
        "profile_picture": row[6] or "",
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
    # One unified updater handles both normal profile fields and profile_picture.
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

        assignments = ["full_name = %s", "contact = %s", "email = %s"]
        values = [new_name, new_contact, new_email]
        for column, value in fields.items():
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
