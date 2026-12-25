# packages/services/ai/tests/macos/unit/python/owners/mounted_tree.py

"""Show the macOS adapters their shared policies by the mounted driver layout."""

import contextlib
import importlib.util
import os
from pathlib import Path
import sys
from types import SimpleNamespace
from unittest.mock import patch

SOURCE_ROOT = Path(
    os.environ.get("ERGOPTI_AI_SOURCE_ROOT") or Path(__file__).resolve().parents[5] / "src"
)
STAT_FIELDS = (
    "st_dev",
    "st_ino",
    "st_uid",
    "st_mode",
    "st_nlink",
    "st_size",
    "st_mtime_ns",
    "st_ctime_ns",
)


@contextlib.contextmanager
def shared_tree():
    """The adapter names its shared policies by the mounted driver layout."""
    actual = importlib.util.spec_from_file_location
    mounted = SOURCE_ROOT.resolve().parent / "_shared/ai/adapters/python"

    def locate(name, location, *arguments, **options):
        location = Path(location)
        if location.parent == mounted:
            location = SOURCE_ROOT / "common/adapters/python" / location.name
        return actual(name, location, *arguments, **options)

    previous = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        with patch.object(importlib.util, "spec_from_file_location", locate):
            yield
    finally:
        sys.dont_write_bytecode = previous


def load(name, path):
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(module)
    return module


def load_subject(adapter):
    """Load one macOS adapter as its mutation subject."""
    with shared_tree():
        return load(
            adapter + "_mutation_subject", SOURCE_ROOT / "macos/adapters" / (adapter + ".py")
        )


def altered(value, **changes):
    fields = {name: getattr(value, name) for name in STAT_FIELDS}
    fields.update(changes)
    return SimpleNamespace(**fields)
