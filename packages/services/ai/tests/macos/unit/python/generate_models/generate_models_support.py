# packages/services/ai/tests/macos/unit/python/generate_models/generate_models_support.py

"""
==============================================================================
MODULE: Model Catalogue Generator — Test Support
DESCRIPTION:
Stages generate_models.py in the layout it ships in and fakes the web it reads.
==============================================================================
"""

import contextlib
import importlib.util
import io
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import requests

REPOSITORY = next(
    folder
    for folder in Path(__file__).resolve().parents
    if (folder / "manifest/paths.json").is_file()
)
sys.path.insert(0, str(REPOSITORY))
from tools.lib.paths import repo, shared  # noqa: E402

SOURCE = repo("ai.package", "src", "macos", "data", "generate_models.py")
IDENTIFIERS = shared("core", "text", "_generated", "identifiers.py")

HF = "https://huggingface.co"
OLLAMA = "https://ollama.com"
REGISTRY = "https://registry.ollama.ai/v2/library"
MANIFEST_ACCEPT = {"Accept": "application/vnd.docker.distribution.manifest.v2+json"}
EMPTY_META = {"tags": [], "total_params": "N/A", "readme": "", "last_updated": "Unknown"}


def stage(root):
    """Copies the generator and the identifiers into the shipped layout."""
    source_root = Path(root) / "src"
    script = source_root / "macos/ai/data/generate_models.py"
    identifiers = source_root / "common/core/text/_generated/identifiers.py"
    catalogue = source_root / "common/ai/data"
    for directory in (script.parent, identifiers.parent, catalogue):
        directory.mkdir(parents=True)
    shutil.copy(SOURCE, script)
    shutil.copy(IDENTIFIERS, identifiers)
    return script, catalogue


def load(script, dont_write_bytecode=False):
    """Imports the staged module and returns it with the flag it left behind."""
    saved_path, saved_flag = list(sys.path), sys.dont_write_bytecode
    saved_identifiers = sys.modules.pop("identifiers", None)
    try:
        sys.dont_write_bytecode = dont_write_bytecode
        spec = importlib.util.spec_from_file_location("generate_models_under_test", script)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module, sys.dont_write_bytecode
    finally:
        sys.path[:] = saved_path
        sys.dont_write_bytecode = saved_flag
        sys.modules.pop("identifiers", None)
        if saved_identifiers is not None:
            sys.modules["identifiers"] = saved_identifiers


class Response:
    """The part of requests.Response the generator reads."""

    def __init__(self, status=200, body=None, text=""):
        self.status_code = status
        self.body = body
        self.text = text

    def json(self):
        if isinstance(self.body, Exception):
            raise self.body
        return self.body

    def raise_for_status(self):
        if self.status_code >= 400:
            raise requests.HTTPError(f"status {self.status_code}")


class FakeWeb:
    """Answers requests.get from a URL table; unknown URLs fail like a dead network."""

    def __init__(self, routes=None):
        self.routes = dict(routes or {})
        self.calls = []

    def get(self, url, **kwargs):
        self.calls.append((url, kwargs))
        answer = self.routes.get(url, requests.ConnectionError(f"no route: {url}"))
        if isinstance(answer, Exception):
            raise answer
        return answer


class GeneratorCase(unittest.TestCase):
    """Stages one private copy of the generator per test class."""

    @classmethod
    def setUpClass(cls):
        cls.stage_dir = tempfile.TemporaryDirectory()
        cls.script, cls.catalogue = stage(cls.stage_dir.name)
        cls.gm, _ = load(cls.script)

    @classmethod
    def tearDownClass(cls):
        cls.stage_dir.cleanup()

    def web(self, routes=None):
        fake = FakeWeb(routes)
        patcher = mock.patch.object(requests, "get", fake.get)
        patcher.start()
        self.addCleanup(patcher.stop)
        return fake

    def quiet(self):
        out = io.StringIO()
        redirect = contextlib.redirect_stdout(out)
        redirect.__enter__()
        self.addCleanup(redirect.__exit__, None, None, None)
        return out
