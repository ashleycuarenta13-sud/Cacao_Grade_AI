"""Read-only connectivity check for the configured PostgreSQL database.

Credentials are never stored here. This uses the project's existing
configuration path: backend/database.py loads .env through envfile.load_env()
and accepts environment variables without overwriting platform secrets.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import database  # noqa: E402


try:
    conn = database.get_connection()
except Exception as exc:
    # Print only the exception type; connection errors can contain hosts/users.
    print("ERROR: Could not connect to PostgreSQL.")
    print(type(exc).__name__)
else:
    print("SUCCESS: Connected to PostgreSQL!")
    conn.close()
