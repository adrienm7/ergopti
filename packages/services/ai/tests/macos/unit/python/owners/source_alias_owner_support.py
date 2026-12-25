# packages/services/ai/tests/macos/unit/python/owners/source_alias_owner_support.py

"""Load the source alias owner and hold the layout of its tests."""

import contextlib
import hashlib
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from mounted_tree import altered, load_subject


OWNER = load_subject("source_alias_owner")


REFUSAL = OWNER.POLICY.AliasRefusal


@contextlib.contextmanager
def foreign_fstat(wanted, **changes):
    """Report different metadata for the descriptors ``wanted`` selects."""
    actual = os.fstat

    def fake(descriptor):
        value = actual(descriptor)
        return altered(value, **changes) if wanted(descriptor, value) else value

    with patch.object(os, "fstat", fake):
        yield


class Layout(unittest.TestCase):
    content = b"independent executable bytes"

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.anchor = Path(temporary.name).resolve()
        self.anchor.chmod(0o700)
        self.registered = None
        self.build(self.anchor / "runtime")

    def build(self, root, *, content=None, mode=0o755):
        content = self.content if content is None else content
        self.root = root
        root.mkdir(mode=0o755, parents=True)
        root.chmod(mode)
        self.binary = root / "ollama"
        self.binary.write_bytes(content)
        self.binary.chmod(0o755)
        self.fingerprint = hashlib.sha256(content).hexdigest()
        self.source = self.open_source(self.binary)
        value = os.fstat(self.source)
        self.identity = {"device": str(value.st_dev), "inode": str(value.st_ino)}

    def open_source(self, path, flags=os.O_RDONLY):
        descriptor = os.open(path, flags | os.O_CLOEXEC)
        self.addCleanup(os.close, descriptor)
        return descriptor

    def register(self, value):
        self.registered = value
        self.addCleanup(self.discard, value)

    def discard(self, value):
        for descriptor in tuple(value._fds.values()):
            with contextlib.suppress(OSError):
                os.close(descriptor)
        value._fds.clear()

    def acquire(self, **options):
        return OWNER.AliasOwner.acquire(
            options.get("root", self.root),
            options.get("source", self.source),
            options.get("identity", self.identity),
            options.get("fingerprint", self.fingerprint),
            register=options.get("register", self.register),
            progress=options.get("progress", lambda: None),
        )

    def names(self):
        return sorted(path.name for path in self.root.iterdir())

    def refused(self, reason="admission", **options):
        with self.assertRaises(REFUSAL) as caught:
            self.acquire(**options)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception

    def assert_clean(self):
        self.assertEqual(self.names(), ["ollama"])
        self.assertEqual(self.registered._fds, {})

    def refused_before_the_lease(self, **options):
        with patch.object(os, "mkdir", wraps=os.mkdir) as mkdir:
            self.refused(**options)
        mkdir.assert_not_called()
        self.assert_clean()

    def assert_refusal(self, reason, operation, *arguments):
        with self.assertRaises(REFUSAL) as caught:
            operation(*arguments)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception
