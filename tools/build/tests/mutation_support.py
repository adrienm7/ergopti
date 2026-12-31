"""Shared scaffolding of the mutation tests of the build tools.

Names come from their single sources (the path and product manifests), so a
move or a rename does not leave a stale literal in a test.
"""

import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE.parent / "lib" / "_generated"))
from repo_paths import rel, repo_root

ROOT = repo_root(HERE)
BUILD = rel("tools.build")
CORE_SDK = rel("tools.build", "core_sdk")
DIAGNOSTICS = rel("tools", "diagnostics")
SHARED = rel("ergoptia.shared")

_APP = json.loads((ROOT / "manifest" / "products.json").read_text(encoding="utf-8"))["products"][
    "app"
]
APP_STEM = _APP["current"]["file_stem"]
APP_SLUG = _APP["current"]["slug"]
# The builds that some tools still name after the application's first name.
FORMER_STEM = _APP["former"][0]["file_stem"]
FORMER_SLUG = _APP["former"][0]["slug"]


def load(path, name):
    """Imports one tool by file location, whatever its file name spells."""
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


class TempCase(unittest.TestCase):
    """A case that owns one private temporary folder."""

    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.tmp = Path(owner.name).resolve()
