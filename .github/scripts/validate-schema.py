#!/usr/bin/env python3
"""Validate Rime schema consistency: switches, key_binder toggles, and simplifiers."""
from pathlib import Path
import sys
import yaml


def collect_switches(schema: dict, path: Path) -> tuple[set[str], list[str]]:
    errors: list[str] = []
    switches: set[str] = set()
    raw_switches = schema.get("switches")
    if not raw_switches:
        return switches, errors

    if not isinstance(raw_switches, list):
        return switches, [f"{path}: 'switches' must be a list"]

    for idx, entry in enumerate(raw_switches):
        if not isinstance(entry, dict):
            errors.append(f"{path}: switches[{idx}] must be a mapping")
            continue
        name = entry.get("name")
        options = entry.get("options")
        states = entry.get("states")
        if name:
            switches.add(str(name))
        elif isinstance(options, list) and options:
            for opt in options:
                switches.add(str(opt))
            if isinstance(states, list) and len(states) != len(options):
                errors.append(
                    f"{path}: switches[{idx}] has {len(options)} options but {len(states)} states"
                )
        else:
            errors.append(f"{path}: switches[{idx}] must define 'name' or non-empty 'options'")

    return switches, errors


def validate_schema(path: Path) -> list[str]:
    try:
        with path.open("r", encoding="utf-8") as fh:
            doc = yaml.safe_load(fh)
    except Exception as exc:
        return [f"{path}: failed to parse YAML: {exc}"]

    if not isinstance(doc, dict):
        return [f"{path}: schema document must be a mapping"]

    switches, errors = collect_switches(doc, path)

    # Check key_binder/bindings toggle targets and duplicate bindings.
    key_binder = doc.get("key_binder")
    if isinstance(key_binder, dict):
        bindings = key_binder.get("bindings")
        if isinstance(bindings, list):
            seen: dict[tuple, int] = {}
            for idx, binding in enumerate(bindings):
                if not isinstance(binding, dict):
                    continue
                key = (binding.get("when"), binding.get("match"), binding.get("accept"))
                if key in seen:
                    errors.append(
                        f"{path}: duplicate key_binder/bindings entry at index {idx} "
                        f"(first seen at {seen[key]}): accept={binding.get('accept')!r}, "
                        f"when={binding.get('when')!r}, match={binding.get('match')!r}"
                    )
                else:
                    seen[key] = idx

                target = binding.get("toggle")
                if target is not None and str(target) not in switches:
                    errors.append(
                        f"{path}: key_binder/bindings[{idx}] toggles undefined switch {target!r}"
                    )

    # Check active simplifier filters in engine/filters match a switch.
    engine = doc.get("engine")
    if isinstance(engine, dict):
        filters = engine.get("filters")
        if isinstance(filters, list):
            for flt in filters:
                if not isinstance(flt, str):
                    continue
                if flt == "simplifier":
                    comp_name = "simplifier"
                    default_opt = "simplification"
                elif flt.startswith("simplifier@"):
                    comp_name = flt.split("@", 1)[1]
                    default_opt = comp_name
                else:
                    continue

                comp_cfg = doc.get(comp_name)
                if not isinstance(comp_cfg, dict):
                    errors.append(
                        f"{path}: active filter {flt!r} is missing top-level config block {comp_name!r}"
                    )
                    continue
                opt_name = str(comp_cfg.get("option_name") or default_opt)
                if opt_name not in switches:
                    errors.append(
                        f"{path}: active filter {flt!r} uses option_name {opt_name!r} "
                        f"which is not defined in switches"
                    )

    return errors


def main() -> int:
    args = sys.argv[1:]
    if args:
        targets = [Path(a) for a in args]
    else:
        root = Path(".")
        targets = sorted(
            p
            for p in root.rglob("*.schema.yaml")
            if p.is_file() and ".git" not in p.parts
        )

    all_errors: list[str] = []
    for path in targets:
        all_errors.extend(validate_schema(path))

    print(f"Validated {len(targets)} schema file(s) for switch, binding, and simplifier consistency.")
    if all_errors:
        for err in all_errors:
            print(f"::error::{err}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
