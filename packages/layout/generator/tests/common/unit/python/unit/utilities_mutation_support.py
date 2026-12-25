"""Isolated loader for the generator utilities under test.

The utilities package logs through colorama, which the test host need not have,
and its logger patches the global logging module at import. This loader imports
a private copy of the package with a recording colorama stand-in and restores
every global it touched. ERGOPTI_UTILITIES_DIR points the tests at another copy
of the sources (used to check that a mutated source turns them red).
"""

from __future__ import annotations

import importlib
import logging
import os
import sys
import types
from pathlib import Path
from unittest import mock

GENERATOR_SRC = Path(__file__).resolve().parents[4] / "src"
UTILITIES_DIR = Path(
    os.environ.get("ERGOPTI_UTILITIES_DIR", GENERATOR_SRC / "common" / "utilities")
)
SYMBOL_DATA_ROOT = GENERATOR_SRC / "macos" / "keylayout_generation"
PACKAGE = "_ergopti_utilities_under_test"


def fake_colorama() -> types.ModuleType:
    """Build a colorama stand-in whose colour codes are recognisable."""
    module = types.ModuleType("colorama")
    module.Fore = types.SimpleNamespace(RED="<red>", GREEN="<green>", BLUE="<blue>")
    module.Style = types.SimpleNamespace(RESET_ALL="<reset>")
    module.init = mock.Mock()
    return module


def load(name: str, root_handlers: list | None = None):
    """Import one utility module afresh, leaving global state as it was.

    Args:
        name: Module name inside the utilities package.
        root_handlers: Handlers the root logger holds during the import.

    Returns:
        A namespace with the module, the colorama stand-in and the root logger
        level and handlers observed right after the import.
    """
    root = logging.getLogger()
    named = logging.getLogger("ergopti")
    saved_root = (root.handlers, root.level)
    saved_named = list(named.handlers)
    saved_methods = {
        method: logging.Logger.__dict__.get(method) for method in ("success", "launch")
    }
    saved_levels = (dict(logging._levelToName), dict(logging._nameToLevel))
    saved_path = list(sys.path)
    colorama = fake_colorama()
    stale = [key for key in sys.modules if key.split(".")[0] in (PACKAGE, "data")]
    with mock.patch.dict(sys.modules, {"colorama": colorama}):
        for key in stale:
            del sys.modules[key]
        package = types.ModuleType(PACKAGE)
        package.__path__ = [str(UTILITIES_DIR)]
        sys.modules[PACKAGE] = package
        sys.path.insert(0, str(SYMBOL_DATA_ROOT))
        root.handlers = list(root_handlers or [])
        root.setLevel(logging.WARNING)
        try:
            module = importlib.import_module(f"{PACKAGE}.{name}")
            result = types.SimpleNamespace(
                module=module,
                colorama=colorama,
                root_level=root.level,
                root_handlers=list(root.handlers),
                named_handlers=[h for h in named.handlers if h not in saved_named],
                success=logging.Logger.__dict__.get("success"),
                launch=logging.Logger.__dict__.get("launch"),
                level_names={level: logging.getLevelName(level) for level in (24, 25)},
            )
        finally:
            sys.path[:] = saved_path
            root.handlers = saved_root[0]
            root.setLevel(saved_root[1])
            named.handlers = saved_named
            for method, value in saved_methods.items():
                if value is not None:
                    setattr(logging.Logger, method, value)
                elif method in logging.Logger.__dict__:
                    delattr(logging.Logger, method)
            logging._levelToName.clear()
            logging._levelToName.update(saved_levels[0])
            logging._nameToLevel.clear()
            logging._nameToLevel.update(saved_levels[1])
    return result
