# AGENTS.md

Guidelines for contributors and coding agents working in `ZHT0711/zamo`.

## Repository Overview

- Root `*.schema.yaml`, `*.dict.yaml`, `*.yaml`: Rime schemas, dictionaries, and configuration files.
- `dicts/`: Wanxiang and auxiliary Rime dictionary files (nightly synced via `.github/workflows/update-dicts.yml`).
- `lua/`: Lua translators, filters, processors, and helpers for Rime (`librime-lua`).
- `opencc/`: OpenCC conversion configs and data tables.
- `recipe.yaml`, `update.recipe.yaml`, `dicts.recipe.yaml`: Rime Plum recipes for first-time install, safe update, and dictionary-only update.
- `.github/`: CI workflows, validation scripts, and offline tests.

## Pre-commit Setup

Install and run the unified `pre-commit` hooks locally so formatting, YAML, Lua, recipe, and sync checks stay aligned with CI:

```bash
pre-commit install
pre-commit run --all-files
```

Validate hook configuration changes with:

```bash
pre-commit validate-config
```

## Local Verification Commands (CI Parity)

Run these commands directly from the repository root before pushing:

```bash
# Lua syntax check (all lua/*.lua files)
find lua -name '*.lua' -print0 | xargs -0 -n1 luac -p

# Translator GC policy & candidate stream test
lua5.4 .github/tests/translator_gc.lua

# pseudo_moran translator behavior test
lua5.4 .github/tests/pseudo_moran.lua

# YAML & .dict.yaml header validation
python3 .github/scripts/validate-yaml.py

# Plum recipes & grammar naming validation
python3 .github/scripts/validate-recipes.py

# Schema switches, bindings, and simplifiers validation
python3 .github/scripts/validate-schema.py
python3 .github/tests/validate-schema.py

# Offline dictionary sync fixture test
python3 .github/tests/dict-sync.py
```

## Guardrails

- Keep `zamo_pro.schema.yaml` aligned with upstream grammar naming (`grammar.language: wanxiang-lts-zh-hans`).
- When adding, removing, or renaming managed files (root schemas/dicts/configs, `dicts/`, `lua/`, `opencc/`), update `recipe.yaml`, `update.recipe.yaml`, and (for dictionaries) `dicts.recipe.yaml` accordingly.
- Never include user-owned files (`user.yaml`, `installation.yaml`, `*.userdb/`, `*.custom.yaml`, `custom_phrase.txt`, `lua/data/tips_user.txt`) in `update.recipe.yaml` or `dicts.recipe.yaml`, and never include repository-only directories (`.github/`, `profiling/`) in any Plum recipe.
