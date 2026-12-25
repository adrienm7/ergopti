# packages/services/ai/tests/common/integration/python/runtime_catalogue_support.py

"""Load the runtime policy and hold the fixtures of its catalogue tests."""

import hashlib
import importlib.util
from pathlib import Path
import unittest


SOURCE = (
    Path(__file__).resolve().parents[4]
    / "src"
    / "common"
    / "adapters"
    / "python"
    / "managed_ollama_runtime.py"
)


SPEC = importlib.util.spec_from_file_location("ollama_runtime_catalogue_under_test", SOURCE)


RUNTIME = importlib.util.module_from_spec(SPEC)


SPEC.loader.exec_module(RUNTIME)


Refusal = RUNTIME.RuntimeRefusal


HOST = "darwin-arm64"


FILENAME = "ollama-darwin-arm64.tar.zst"


RECEIPT = ".ergopti-managed-runtime.json"


METADATA_LIMIT = 1048576


IDENTITY = {
    "version": "0.40.4",
    "source_commit": "a1" * 20,
    "capability": "ERGOPTI",
    "native_http_capability": 1,
}


CONTRACT = {
    "schema_version": 1,
    **IDENTITY,
    "source_fingerprint_paths": ["one.go", "two.go"],
    "binary_path": "ollama",
    "license_path": "LICENSE",
    "assets": {HOST: {"os": "darwin", "architecture": "arm64", "filename": FILENAME}},
}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def asset(**changes):
    value = {
        "os": "darwin",
        "architecture": "arm64",
        "filename": FILENAME,
        "url": "https://example.test/releases/" + FILENAME,
        "sha256": "b2" * 32,
        "bytes": 1,
        "unpacked_bytes": 1,
        **IDENTITY,
        "binary_sha256": "c3" * 32,
        "runtime_libraries_sha256": {"lib/libggml.dylib": "d4" * 32},
        "provenance_sha256": "e5" * 32,
    }
    value.update(changes)
    return value


class RefusalCase(unittest.TestCase):
    def refuse(self, reason, function, *arguments, **options):
        with self.assertRaises(Refusal) as caught:
            function(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)
