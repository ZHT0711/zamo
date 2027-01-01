#!/usr/bin/env python3
"""Validate Rime Plum recipes and Wanxiang grammar naming in ZHT0711/zamo."""
from pathlib import Path
import sys
import yaml

EXPECTED_RECIPES = ("recipe.yaml", "update.recipe.yaml", "dicts.recipe.yaml")

USER_OWNED_FILES = {
    "default.custom.yaml",
    "moran_fixed.custom.yaml",
    "weasel.custom.yaml",
    "zamo_pro.custom.yaml",
    "custom_phrase.txt",
    "lua/data/tips_user.txt",
}

FORBIDDEN_TOP_LEVEL = {
    ".git",
    ".github",
    "profiling",
    ".gitignore",
    ".gitattributes",
    ".ignore",
    ".pre-commit-config.yaml",
    "AGENTS.md",
    "CLAUDE.md",
    "LICENSE",
    "README.md",
}


def parse_install_files(recipe_path: Path) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    try:
        data = yaml.safe_load(recipe_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [], [f"{recipe_path.name}: invalid YAML: {exc}"]

    if not isinstance(data, dict):
        return [], [f"{recipe_path.name}: recipe must be a YAML mapping"]

    recipe_meta = data.get("recipe")
    if not isinstance(recipe_meta, dict) or not recipe_meta.get("Rx"):
        errors.append(f"{recipe_path.name}: missing recipe.Rx metadata")

    raw_files = data.get("install_files")
    if isinstance(raw_files, str):
        files = raw_files.split()
    elif isinstance(raw_files, list) and all(isinstance(x, str) for x in raw_files):
        files = list(raw_files)
    else:
        return [], errors + [f"{recipe_path.name}: install_files must be a string or list of strings"]

    if not files:
        errors.append(f"{recipe_path.name}: install_files is empty")

    return files, errors


def is_user_owned(rel_path: str) -> bool:
    if rel_path in USER_OWNED_FILES:
        return True
    name = Path(rel_path).name
    if name in ("user.yaml", "installation.yaml"):
        return True
    if name.endswith(".custom.yaml"):
        return True
    if any(part.endswith(".userdb") for part in Path(rel_path).parts):
        return True
    return False


def is_repo_only(rel_path: str) -> bool:
    parts = Path(rel_path).parts
    if not parts:
        return True
    if parts[0] in FORBIDDEN_TOP_LEVEL:
        return True
    if parts[0] == "recipe.yaml" or parts[0].endswith(".recipe.yaml"):
        return True
    return False


def collect_expected_sets(root: Path) -> tuple[set[str], set[str], set[str]]:
    managed_root = {
        p.name
        for p in root.iterdir()
        if p.is_file()
        and p.suffix == ".yaml"
        and not p.name.startswith(".")
        and not p.name.endswith(".custom.yaml")
        and not is_repo_only(p.name)
    }
    managed_dicts = {
        p.relative_to(root).as_posix()
        for p in (root / "dicts").glob("*.dict.yaml")
        if p.is_file()
    }
    managed_opencc = {
        p.relative_to(root).as_posix()
        for p in (root / "opencc").rglob("*")
        if p.is_file()
    }
    managed_lua = {
        p.relative_to(root).as_posix()
        for p in (root / "lua").rglob("*")
        if p.is_file() and p.relative_to(root).as_posix() != "lua/data/tips_user.txt"
    }

    managed_all = managed_root | managed_dicts | managed_opencc | managed_lua
    dict_recipe_required = {"zamo_pro.dict.yaml"} | managed_dicts
    starter_user = {f for f in USER_OWNED_FILES if (root / f).is_file()}
    return managed_all, dict_recipe_required, starter_user


def validate_grammar(root: Path) -> list[str]:
    errors: list[str] = []
    schema_path = root / "zamo_pro.schema.yaml"
    try:
        schema = yaml.safe_load(schema_path.read_text(encoding="utf-8"))
    except Exception as exc:
        return [f"zamo_pro.schema.yaml: failed to parse YAML: {exc}"]

    lang = (schema or {}).get("grammar", {}).get("language")
    if lang != "wanxiang-lts-zh-hans":
        errors.append(
            f"zamo_pro.schema.yaml: grammar.language must be 'wanxiang-lts-zh-hans', got {lang!r}"
        )

    for path in sorted(root.glob("*.yaml")):
        if path.name.endswith(".dict.yaml"):
            continue
        text = path.read_text(encoding="utf-8")
        if "zamo-lts-zh-hans" in text:
            errors.append(f"{path.name}: unexpected reference to legacy 'zamo-lts-zh-hans'")

    return errors


def main() -> int:
    root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(".").resolve()
    errors: list[str] = []
    parsed: dict[str, set[str]] = {}

    for recipe_name in EXPECTED_RECIPES:
        recipe_path = root / recipe_name
        if not recipe_path.is_file():
            errors.append(f"Missing Plum recipe: {recipe_name}")
            continue

        files, parse_errors = parse_install_files(recipe_path)
        errors.extend(parse_errors)
        seen: set[str] = set()

        for rel in files:
            if rel.startswith("/") or "\\" in rel or ".." in Path(rel).parts:
                errors.append(f"{recipe_name}: invalid relative path {rel!r}")
                continue
            if rel in seen:
                errors.append(f"{recipe_name}: duplicate entry {rel!r}")
                continue
            seen.add(rel)

            if is_repo_only(rel):
                errors.append(f"{recipe_name}: repository-only file must not be installed: {rel}")

            target = root / rel
            if not target.is_file() or target.is_symlink():
                errors.append(f"{recipe_name}: listed file does not exist: {rel}")

        parsed[recipe_name] = seen

    managed_all, dict_recipe_required, starter_user = collect_expected_sets(root)

    if "recipe.yaml" in parsed:
        missing = sorted((managed_all | starter_user) - parsed["recipe.yaml"])
        for rel in missing:
            errors.append(f"recipe.yaml: missing required file: {rel}")

    if "update.recipe.yaml" in parsed:
        missing = sorted(managed_all - parsed["update.recipe.yaml"])
        for rel in missing:
            errors.append(f"update.recipe.yaml: missing required managed file: {rel}")
        leaked = sorted(rel for rel in parsed["update.recipe.yaml"] if is_user_owned(rel))
        for rel in leaked:
            errors.append(f"update.recipe.yaml: must not include user-owned file: {rel}")

    if "dicts.recipe.yaml" in parsed:
        missing = sorted(dict_recipe_required - parsed["dicts.recipe.yaml"])
        for rel in missing:
            errors.append(f"dicts.recipe.yaml: missing required dictionary file: {rel}")
        leaked = sorted(rel for rel in parsed["dicts.recipe.yaml"] if is_user_owned(rel))
        for rel in leaked:
            errors.append(f"dicts.recipe.yaml: must not include user-owned file: {rel}")

    errors.extend(validate_grammar(root))

    if errors:
        for err in errors:
            print(f"::error::{err}", file=sys.stderr)
        return 1

    print(
        f"Validated {len(parsed)} Plum recipes "
        f"(install={len(parsed.get('recipe.yaml', ()))}, "
        f"update={len(parsed.get('update.recipe.yaml', ()))}, "
        f"dicts={len(parsed.get('dicts.recipe.yaml', ()))}) and grammar naming."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
