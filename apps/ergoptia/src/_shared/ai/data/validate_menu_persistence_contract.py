#!/usr/bin/env python3
# _shared/ai/data/validate_menu_persistence_contract.py
"""Validate menu_persistence_contract.json (CI-friendly, no AHK/Lua required)."""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

CONTRACT = Path(__file__).with_name("menu_persistence_contract.json")

REQUIRED_ENTRY = {"id", "ahk"}
AHK_REQUIRED = {"tray_key", "section", "key", "sample"}
HS_OPTIONAL_NULL = True


def _repository():
    """Returns the repository root and its generated path lookup."""
    here = Path(__file__).resolve()
    for root in here.parents:
        manifest = root / "manifest" / "paths.json"
        if manifest.is_file():
            tools = json.loads(manifest.read_text(encoding="utf-8"))["roots"]["tools"]
            sys.path.insert(0, str(root / tools / "lib" / "_generated"))
            from repo_paths import rel

            return root, rel
    raise FileNotFoundError(f"No manifest/paths.json above {here}")


def _check_hs(hs: dict | None, entry_id: str, errors: list[str]) -> None:
    if hs is None:
        return
    if not isinstance(hs, dict):
        errors.append(f"{entry_id}: hs must be object or null")
        return
    if "flat_key" not in hs:
        errors.append(f"{entry_id}: hs.flat_key required when hs is set")
    if hs.get("persist") == "nested":
        if not hs.get("nested_key"):
            errors.append(f"{entry_id}: hs.nested_key required for persist=nested")
    elif not hs.get("section") or not hs.get("key"):
        if not (hs.get("section") and hs.get("path") and hs.get("key")):
            errors.append(f"{entry_id}: hs needs section+key or section+path+key")
    if hs.get("toml_array") and "sample" not in hs:
        errors.append(f"{entry_id}: hs.sample required for toml_array")


def _check_ahk(ahk: dict, entry_id: str, errors: list[str]) -> None:
    if not isinstance(ahk, dict):
        errors.append(f"{entry_id}: ahk must be object")
        return
    if "persisted_sample" in ahk:
        if entry_id != "streaming_multi" or ahk.get("tray_key") != "show_all_at_once":
            errors.append(f"{entry_id}: inverse wire sample belongs only to native show-all")
        elif type(ahk.get("sample")) is not bool or type(ahk["persisted_sample"]) is not bool:
            errors.append(f"{entry_id}: inverse native and wire samples must both be boolean")
        elif ahk["persisted_sample"] == ahk["sample"]:
            errors.append(f"{entry_id}: progressive and show-all samples must be opposite")
    persist = ahk.get("persist")
    if persist == "extra":
        for k in ("tray_key", "section", "key", "sample"):
            if k not in ahk:
                errors.append(f"{entry_id}: ahk.{k} required for persist=extra")
        return
    missing = AHK_REQUIRED - set(ahk)
    if missing:
        errors.append(f"{entry_id}: ahk missing {sorted(missing)}")
    if "features" not in ahk and persist != "extra":
        errors.append(f"{entry_id}: ahk.features required unless persist=extra")


def _with_leaf_names(body: str, root: Path, rel, errors: list[str]) -> str:
    """Spells every generated ConfigLeaf constant as the string it holds."""
    keys = root / rel("ergoptia.windows", "_generated", "config_keys.ahk")
    if not keys.is_file():
        errors.append(f"AHK driver file missing: {keys}")
        return body
    leaves = dict(re.findall(r'static (\w+) := "(\w+)"', keys.read_text(encoding="utf-8")))
    return re.sub(
        r"ConfigLeaf\.(\w+)",
        lambda found: f'"{leaves[found[1]]}"' if found[1] in leaves else found[0],
        body,
    )


def _check_ahk_persist_source(entries: list[dict], errors: list[str]) -> None:
    root, rel = _repository()
    persist = root / rel("ergoptia.windows", "ai", "ui", "menu", "persist.ahk")
    if not persist.is_file():
        errors.append(f"AHK driver file missing: {persist}")
        return
    body = _with_leaf_names(persist.read_text(encoding="utf-8"), root, rel, errors)
    anchors = (
        "_LLM_Menu_SyncToFeatures(",
        "_LLM_Menu_AppendOwnedPersistedUpdates(",
        "LLM_Menu_BuildSavedOpts(",
    )
    starts = [body.find(f"\n{anchor}") for anchor in anchors]
    if -1 in starts or starts != sorted(starts):
        errors.append(f"persist.ahk no longer defines, in order: {', '.join(anchors)}")
        return
    saved = body[starts[0] : starts[2]]
    restored = body[starts[2] :]
    for entry in entries:
        ahk = entry.get("ahk")
        if not isinstance(ahk, dict):
            continue
        tk = ahk.get("tray_key")
        if tk is None:
            continue  # reported as a missing key
        if f'"{tk}"' not in saved:
            errors.append(f"{entry['id']}: tray_key {tk} missing from persist sync/append")
        if ahk.get("persist") != "extra" and f'"{tk}"' not in restored:
            errors.append(f'{entry["id"]}: BuildSavedOpts missing opts["{tk}"]')


def _check_hs_preferences(entries: list[dict], errors: list[str]) -> None:
    root, rel = _repository()
    prefs = root / rel("ergoptia.macos", "settings", "engine", "preferences", "preferences.lua")
    if not prefs.is_file():
        errors.append(f"HS driver file missing: {prefs}")
        return
    body = prefs.read_text(encoding="utf-8")
    for entry in entries:
        hs = entry.get("hs")
        if not isinstance(hs, dict) or not hs.get("flat_key"):
            continue
        fk = hs["flat_key"]
        if fk not in body:
            errors.append(f"{entry['id']}: preferences.lua missing flat_key {fk}")


def main() -> int:
    raw = CONTRACT.read_text(encoding="utf-8")
    data = json.loads(raw)
    errors: list[str] = []
    if not isinstance(data.get("entries"), list):
        print("contract must have entries[]", file=sys.stderr)
        return 1
    ids: list[str] = []
    for entry in data["entries"]:
        if not isinstance(entry, dict):
            errors.append("entry must be object")
            continue
        missing = REQUIRED_ENTRY - set(entry)
        if missing:
            errors.append(f"entry missing {sorted(missing)}: {entry!r}")
            continue
        eid = entry["id"]
        if eid in ids:
            errors.append(f"duplicate id: {eid}")
        ids.append(eid)
        _check_ahk(entry.get("ahk"), eid, errors)
        _check_hs(entry.get("hs"), eid, errors)
    # A row already refused has no name to report a source mismatch under.
    named = [e for e in data["entries"] if isinstance(e, dict) and REQUIRED_ENTRY <= set(e)]
    _check_ahk_persist_source(named, errors)
    _check_hs_preferences(named, errors)
    if errors:
        for e in errors:
            print(e, file=sys.stderr)
        return 1
    print(f"ok: {len(ids)} contract entries validated")
    return 0


if __name__ == "__main__":
    sys.exit(main())
