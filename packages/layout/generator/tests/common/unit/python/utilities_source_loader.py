"""Import one generator utility together with the siblings it imports by absolute name.

ERGOPTI_GENERATOR_SRC points the tests at another copy of the sources (used to
check that a mutated source turns them red).
"""

from __future__ import annotations

import importlib
import logging
import os
import sys
from pathlib import Path
from unittest import mock

from utilities_mutation_support import fake_colorama

SOURCE_ROOT = Path(
    os.environ.get("ERGOPTI_GENERATOR_SRC") or Path(__file__).resolve().parents[4] / "src"
)
_PACKAGES = ("utilities", "data")


def load_utility(name: str):
    """Import a utility afresh, leaving sys.path and sys.modules as they were."""
    roots = [SOURCE_ROOT / "common", SOURCE_ROOT / "macos" / "keylayout_generation"]
    with (
        mock.patch.dict(sys.modules, {"colorama": fake_colorama()}),
        mock.patch.object(sys, "path", [str(root) for root in roots] + sys.path),
    ):
        for key in [k for k in sys.modules if k.split(".")[0] in _PACKAGES]:
            del sys.modules[key]
        return importlib.import_module(f"utilities.{name}")


def logged(case, call, *args) -> list[tuple[str, str]]:
    """Run a call and return what it wrote to the generator log, as (level, message)."""
    with case.assertLogs(logging.getLogger("ergopti"), "DEBUG") as logs:
        call(*args)
    return [(record.levelname, record.getMessage()) for record in logs.records]
