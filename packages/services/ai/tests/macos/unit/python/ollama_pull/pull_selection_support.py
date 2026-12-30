# packages/services/ai/tests/macos/unit/python/ollama_pull/pull_selection_support.py

"""Hold the fixtures of the owner selection tests."""

import json
import types
import unittest
from unittest import mock

from pull_support import PULL, Time, temporary_directory
from tools.lib._generated.repo_paths import rel, repo_root  # noqa: E402


# ==============================
# ===== 1) Owner selection =====
# ==============================

ASSET = {"source_commit": "a" * 40, "binary_sha256": "b" * 64, "sha256": "c" * 64}


def fingerprinted(name):
    """The runtime contract's own spelling of a source, which its catalogue repeats."""
    contract = json.loads(
        (repo_root() / rel("ai", "data/managed_ollama_runtime.json")).read_text("utf-8")
    )
    return next(path for path in contract["source_fingerprint_paths"] if path.endswith("/" + name))


class Owner:
    admit_error = None

    def __init__(self, *arguments):
        self.arguments, self.admitted_with = arguments, []

    def admit(self, timeout):
        self.admitted_with.append(timeout)
        if self.admit_error is not None:
            raise self.admit_error


class SelectionFixture(unittest.TestCase):
    def setUp(self):
        self.root = temporary_directory(self)
        self.target = self.root / "ollama-native-http"
        self.target.mkdir()
        self.binary = self.target / "ollama"
        self.binary.write_bytes(b"x")
        self.binary.chmod(0o700)
        self.clock = Time()
        self.verifications, self.selections = [], []
        self.verify_error = None
        self.contract = {"binary_path": "ollama"}
        self.catalogue = json.dumps(
            {"repository_source_sha256": {fingerprinted("managed_ollama_bootstrap.json"): "p"}}
        ).encode()
        self.patch(PULL, "time", self.clock)
        self.patch(PULL.RUNTIME, "owned_directory", lambda: self.target)
        self.patch(PULL.RUNTIME, "native_verify", self.native_verify)
        self.patch(PULL.RUNTIME.POLICY, "receipt", lambda *values: ("receipt", values))
        self.patch(
            PULL.RUNTIME,
            "inputs",
            lambda: (b"contract", self.catalogue, "host", self.contract, ASSET),
        )
        self.patch(PULL.PULL, "PullOwner", Owner)
        self.patch(Owner, "admit_error", None)
        self.patch(PULL.SESSIONS, "select", self.select)

    def patch(self, target, name, value):
        patcher = mock.patch.object(target, name, value)
        patcher.start()
        self.addCleanup(patcher.stop)

    def native_verify(self, *positional, **keywords):
        self.verifications.append((positional, keywords))
        if self.verify_error is not None:
            raise self.verify_error
        return self.binary

    def select(self, *positional, **keywords):
        self.selections.append((positional, keywords))
        return types.SimpleNamespace()

    def expected(self):
        actual = self.binary.stat()
        return {
            "source_commit": "a" * 40,
            "binary_sha256": "b" * 64,
            "asset_sha256": "c" * 64,
            "device": str(actual.st_dev),
            "inode": str(actual.st_ino),
        }

    def digests(self, owner):
        return (owner.contract_sha256, owner.catalogue_sha256)

    def expected_digests(self):
        return (PULL.AUTH.digest(b"contract"), PULL.AUTH.digest(self.catalogue))
