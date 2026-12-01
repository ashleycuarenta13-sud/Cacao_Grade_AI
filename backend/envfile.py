
"""Reads the repository's .env into this process's environment.

An already-set environment variable always wins.
A missing .env file is not an error.
Only the Python standard library is required.
"""

from pathlib import Path
import os

ROOT = Path(__file__).resolve().parent.parent
ENV_FILE = ROOT / ".env"

_loaded = False


def load_env(path: Path = ENV_FILE, *, reload: bool = False) -> dict:
    """Load KEY=VALUE lines from .env into os.environ.

    Existing environment variables are never overwritten.

    Args:
        path: Location of the .env file.
        reload: Allow reading another file after the first load.

    Returns:
        Dictionary containing variables newly loaded.
    """
    global _loaded

    if _loaded and not reload:
        return {}

    _loaded = True

    if not path.exists():
        return {}

    applied = {}

    for raw in path.read_text(encoding="utf-8").splitlines():
        # Strip a BOM some Windows editors leave in front of the first line
        # instead of dropping that line, so a first-line KEY=VALUE still loads.
        line = raw.strip().lstrip("\ufeff").strip()

        # Skip blank lines and comments.
        if not line or line.startswith("#"):
            continue

        if line.startswith("export "):
            line = line[len("export "):].strip()

        key, separator, value = line.partition("=")

        if not separator:
            continue

        key = key.strip()
        value = value.strip()

        # Support quoted values.
        if (
            len(value) >= 2
            and value[0] == value[-1]
            and value[0] in ("'", '"')
        ):
            value = value[1:-1]

        if not key or key in os.environ:
            continue

        os.environ[key] = value
        applied[key] = value

    return applied
