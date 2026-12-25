# packages/services/ai/tests/common/integration/python/operation_authority_files_support.py

"""Load the operation authority and hold the file fixtures of its mutation tests."""

import hashlib
import importlib.util
import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch


SOURCE = (
    Path(__file__).resolve().parents[4]
    / "src"
    / "common"
    / "adapters"
    / "python"
    / "managed_ollama_operation_authority.py"
)


SPEC = importlib.util.spec_from_file_location("operation_authority_files_under_test", SOURCE)


AUTHORITY = importlib.util.module_from_spec(SPEC)


SPEC.loader.exec_module(AUTHORITY)


Refusal = AUTHORITY.AuthorityRefusal


NONCE = "01234567-89ab-cdef-0123-456789abcdef"


BOOT = "01234567-89ab-cdef-0123-456789abcdef"


OPERATION = "ab" * 16


BINARY = "b1" * 32


TOKEN = "c2" * 32


SECOND = 1_000_000_000


NAMES = ["authority.json", "window.json"]


POLICY = {"retirement_ms": 2000, "idle_ms": 3000, "maximum_bytes": 4096}


def after(name, action, calls=1):
    """Run the module's real OS calls, and ``action`` once after call number ``calls``."""
    real, seen = getattr(os, name), []

    def wrapped(*arguments, **options):
        result = real(*arguments, **options)
        seen.append(name)
        if len(seen) == calls:
            action()
        return result

    return patch.object(os, name, wrapped)


def clock(*readings):
    """A monotonic clock that returns each reading once."""
    return patch.object(
        AUTHORITY, "time", SimpleNamespace(monotonic_ns=lambda values=iter(readings): next(values))
    )


def open_descriptors():
    live = set()
    for name in os.listdir("/dev/fd"):
        try:
            os.fstat(int(name))
        except OSError:
            continue
        live.add(int(name))
    return live


def owner(**changes):
    value = {
        "admitted": True,
        "submitted": False,
        "session": {"token": TOKEN, "binary_sha256": BINARY, "device": "7", "inode": "8"},
        "listener": {"pid": 9, "device": "7", "inode": "8"},
        "executable": "/opt/ergopti/ollama",
        "operation": OPERATION,
        "contract_sha256": "d3" * 32,
        "catalogue_sha256": "e4" * 32,
    }
    value.update(changes)
    return SimpleNamespace(**value)


def alias(**changes):
    value = {
        "version": 1,
        "nonce": "f5" * 16,
        "directory_device": "1",
        "directory_inode": "2",
        "ancestor_device": "3",
        "ancestor_inode": "4",
        "lease_device": "5",
        "lease_inode": "6",
        "binary_sha256": BINARY,
    }
    value.update(changes)
    return value


class FilesCase(unittest.TestCase):
    """A reserved empty anchor, and a descriptor leak check on every test."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.before = open_descriptors()
        self.addCleanup(lambda: self.assertEqual(open_descriptors(), self.before))
        self.count = 0

    def reserve(self):
        self.count += 1
        self.anchor = self.root / ("anchor-" + str(self.count))
        self.anchor.touch()
        self.anchor.chmod(0o600)
        self.directory = Path(str(self.anchor) + ".operation")
        return self.ref(self.anchor)

    def ref(self, path, data=None):
        value = path.stat()
        result = {"path": str(path), "device": str(value.st_dev), "inode": str(value.st_ino)}
        if data is not None:
            result["sha256"] = hashlib.sha256(data).hexdigest()
        return result

    def create(self):
        files = AUTHORITY.OperationFiles(self.reserve(), NONCE)
        self.addCleanup(files.close)
        return files

    def bound(self, **policy):
        files = self.create()
        files.bind(owner(), {**POLICY, **policy}, dict, dict)
        return files

    def intrude(self):
        (self.directory / "stranger").touch()

    def replace_directory(self):
        """An empty private directory takes the name of the original one."""
        self.directory.rename(self.root / ("moved-" + str(self.count)))
        self.directory.mkdir(0o700)

    def touch_file(self, name):
        with (self.directory / name).open("ab") as stream:
            stream.write(b"x")

    def content(self, name):
        return (self.directory / name).read_bytes()
