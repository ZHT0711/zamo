#!/usr/bin/env python3
"""Validate Rime YAML schemas/configs, workflow YAML files, and .dict.yaml headers."""
from pathlib import Path
import sys
import yaml


def validate_dict_header(path: Path) -> str | None:
    lines: list[str] = []
    found_end = False
    try:
        with path.open("r", encoding="utf-8") as fh:
            for line in fh:
                if line.strip() == "...":
                    found_end = True
                    break
                # Strip trailing horizontal whitespace so TSV-exported headers (e.g. '---\t')
                # parse cleanly while preserving leading indentation and YAML structure.
                lines.append(line.rstrip(" \t\r\n") + "\n")
    except Exception as exc:
        return f"{path}: failed to read file: {exc}"

    if not found_end:
        return f"{path}: missing '...' header terminator"

    try:
        doc = yaml.safe_load("".join(lines))
    except Exception as exc:
        return f"{path}: invalid YAML header: {exc}"

    if not isinstance(doc, dict):
        return f"{path}: YAML header must be a mapping"

    return None


def validate_yaml_file(path: Path) -> str | None:
    try:
        with path.open("r", encoding="utf-8") as fh:
            yaml.safe_load(fh)
    except Exception as exc:
        return f"{path}: invalid YAML: {exc}"
    return None


def main() -> int:
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(".")
    errors: list[str] = []
    yaml_count = 0
    dict_count = 0

    candidates = sorted(
        p
        for p in root.rglob("*")
        if p.is_file()
        and ".git" not in p.parts
        and (p.suffix == ".yaml" or (p.suffix == ".yml" and ".github" in p.parts))
    )

    for path in candidates:
        if path.name.endswith(".dict.yaml"):
            dict_count += 1
            err = validate_dict_header(path)
        else:
            yaml_count += 1
            err = validate_yaml_file(path)
        if err:
            errors.append(err)

    print(f"Validated {yaml_count} YAML files and {dict_count} dict.yaml headers.")
    if errors:
        for err in errors:
            print(f"::error::{err}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
