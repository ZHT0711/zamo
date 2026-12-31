#!/usr/bin/env python3
"""Tests for .github/scripts/validate-schema.py."""
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / ".github" / "scripts" / "validate-schema.py"


def run_validator(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, str(SCRIPT), *args],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )


def main() -> None:
    # 1. Repository schemas must pass cleanly.
    res = run_validator()
    assert res.returncode == 0, f"Repo schema validation failed:\n{res.stdout}\n{res.stderr}"

    with TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)

        # 2. Dead toggle target must fail.
        dead_toggle = tmp_dir / "dead_toggle.schema.yaml"
        dead_toggle.write_text(
            "switches:\n"
            "  - name: traditionalization\n"
            "    states: [ 简体, 繁體 ]\n"
            "key_binder:\n"
            "  bindings:\n"
            "    - { when: always, accept: Control+Shift+dollar, toggle: std_opencc }\n",
            encoding="utf-8",
        )
        res = run_validator(str(dead_toggle))
        assert res.returncode != 0 and "std_opencc" in res.stderr, (
            f"Expected dead toggle failure, got rc={res.returncode}, stderr={res.stderr!r}"
        )

        # 3. Active simplifier without matching switch must fail.
        dead_simplifier = tmp_dir / "dead_simplifier.schema.yaml"
        dead_simplifier.write_text(
            "switches:\n"
            "  - name: emoji\n"
            "    states: [ off, on ]\n"
            "engine:\n"
            "  filters:\n"
            "    - simplifier@std_t2jp\n"
            "std_t2jp:\n"
            "  option_name: std_t2jp\n"
            "  opencc_config: t2jp.json\n",
            encoding="utf-8",
        )
        res = run_validator(str(dead_simplifier))
        assert res.returncode != 0 and "std_t2jp" in res.stderr, (
            f"Expected dead simplifier failure, got rc={res.returncode}, stderr={res.stderr!r}"
        )

        # 4. Duplicate key_binder binding must fail.
        dup_binding = tmp_dir / "dup_binding.schema.yaml"
        dup_binding.write_text(
            "switches:\n"
            "  - name: emoji\n"
            "    states: [ off, on ]\n"
            "key_binder:\n"
            "  bindings:\n"
            "    - { when: composing, accept: Tab, send: Control+Right }\n"
            "    - { when: composing, accept: Tab, send: Control+Right }\n",
            encoding="utf-8",
        )
        res = run_validator(str(dup_binding))
        assert res.returncode != 0 and "duplicate" in res.stderr.lower(), (
            f"Expected duplicate binding failure, got rc={res.returncode}, stderr={res.stderr!r}"
        )

    print("ok: schema validation passed on repo and rejected dead toggle, simplifier, and duplicate binding")


if __name__ == "__main__":
    main()
