"""Unit checks for envfile.load_env() - the `.env` reader Part F asks for.

Run:  .venv\\Scripts\\python.exe test_envfile.py
"""
import os
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from envfile import ENV_FILE, load_env  # noqa: E402

PASSED = 0
FAILED = 0


def check(label, ok, detail=""):
    global PASSED, FAILED
    PASSED += ok
    FAILED += not ok
    print(f"  [{'OK' if ok else 'FAIL'}] {label}{(' - ' + detail) if detail else ''}")


def main():
    tmp = Path(tempfile.mkdtemp())
    env = tmp / "sample.env"

    env.write_text(
        "\ufeff# BOM comment with = sign\n"
        "\ufeffBOM_KEY=bom-value\n"
        "# a comment with an = sign\n"
        "\n"
        "   \n"
        "export EXPORTED=yes\n"
        "PLAIN=value\n"
        "QUOTED=\"has # inside\"\n"
        "SINGLE='also ok'\n"
        "EQUALS=left=middle=right\n"
        "SPACED =   padded value   \n"
        "NO_EQUALS\n"
        "=missing-key\n"
        "EMPTY=\n",
        encoding="utf-8",
    )

    saved = dict(os.environ)
    for key in (
        "BOM_KEY",
        "EXPORTED",
        "PLAIN",
        "QUOTED",
        "SINGLE",
        "EQUALS",
        "SPACED",
        "NO_EQUALS",
        "EMPTY",
    ):
        os.environ.pop(key, None)

    try:
        applied = load_env(env, reload=True)

        check(
            "a BOM before the first key is ignored, not the line",
            applied.get("BOM_KEY") == "bom-value",
            str(applied.get("BOM_KEY")),
        )
        check(
            "export prefix stripped",
            applied.get("EXPORTED") == "yes",
            str(applied.get("EXPORTED")),
        )
        check(
            "plain assignment read",
            applied.get("PLAIN") == "value",
            str(applied.get("PLAIN")),
        )
        check(
            "double-quoted value unquoted and keeps '#'",
            applied.get("QUOTED") == "has # inside",
            str(applied.get("QUOTED")),
        )
        check(
            "single-quoted value unquoted",
            applied.get("SINGLE") == "also ok",
            str(applied.get("SINGLE")),
        )
        check(
            "only the first '=' splits key from value",
            applied.get("EQUALS") == "left=middle=right",
            str(applied.get("EQUALS")),
        )
        check(
            "surrounding whitespace is trimmed",
            applied.get("SPACED") == "padded value",
            str(applied.get("SPACED")),
        )
        check("an empty value is honoured", "EMPTY" in applied, str(sorted(applied)))
        check("a line without '=' is skipped", "NO_EQUALS" not in applied)
        check(
            "nothing leaks into os.environ for the skipped line",
            "NO_EQUALS" not in os.environ,
        )
        check("an empty key is skipped", os.environ.get("") is None)
        check(
            "comment and blank lines produce no keys",
            not any(k.startswith("#") for k in applied),
        )

        # An already-set variable must win over the file.
        os.environ["PLAIN"] = "from-shell"
        reload = load_env(env, reload=True)
        check(
            "an existing environment variable is not overwritten",
            os.environ["PLAIN"] == "from-shell" and "PLAIN" not in reload,
            str(reload.get("PLAIN")),
        )

        # Missing file is not an error.
        gone = load_env(tmp / "absent.env", reload=True)
        check("a missing .env is not an error", gone == {}, str(gone))

        root = Path(__file__).resolve().parent.parent / ".env"
        check(
            "the default env file is the repository-root .env",
            ENV_FILE == root,
            str(ENV_FILE),
        )

        # The backend's Google setting is read from KEY=VALUE like any other.
        google_env = tmp / "google.env"
        google_env.write_text("GOOGLE_CLIENT_ID=test-client-id\n", encoding="utf-8")
        os.environ.pop("GOOGLE_CLIENT_ID", None)
        google = load_env(google_env, reload=True)
        check(
            "GOOGLE_CLIENT_ID is loaded from .env",
            google.get("GOOGLE_CLIENT_ID") == "test-client-id"
            and os.environ.get("GOOGLE_CLIENT_ID") == "test-client-id",
            str(google.get("GOOGLE_CLIENT_ID")),
        )
        os.environ.pop("GOOGLE_CLIENT_ID", None)

        # The repository's own .env (if present) parses.
        if root.exists():
            parsed = load_env(root, reload=True)
            check(
                "the repository .env parses",
                isinstance(parsed, dict),
                f"{root.name} read",
            )
        else:
            print("  [skip] no .env at the repository root")

    finally:
        os.environ.clear()
        os.environ.update(saved)

    print(f"\n{'=' * 46}\n{PASSED} passed, {FAILED} failed")
    sys.exit(1 if FAILED else 0)


if __name__ == "__main__":
    main()
