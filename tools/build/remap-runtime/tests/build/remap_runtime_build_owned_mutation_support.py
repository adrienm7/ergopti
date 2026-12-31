# tools/build/remap-runtime/tests/build/remap_runtime_build_owned_mutation_support.py
"""A private owner folder and a stand-in for the pinned source factory.

The factory is the module's own dependency: the stand-in records what it was
asked and can refuse, so a test can watch the caller's checks around it.
"""

import dataclasses
import hashlib
from pathlib import Path
import tempfile
import time
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, put


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Refusal(RuntimeError):
    def __init__(self, code):
        super().__init__(code)
        self.code = code


class Factory:
    """Answers the fixed factory operations; `hooks` run when one is called."""

    SourceRefusal = Refusal

    def __init__(self):
        self.calls = []
        self.hooks = {}
        self.answers = {}

    def answer(self, name, arguments):
        self.calls.append((name, *arguments))
        if name in self.hooks:
            self.hooks[name]()
        value = self.answers.get(name)
        return value() if callable(value) else value

    def __getattr__(self, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return lambda *arguments: self.answer(name, arguments)

    def names(self):
        return [call[0] for call in self.calls]


class OwnedCase(unittest.TestCase):
    def setUp(self):
        self.started = time.monotonic()
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.base = Path(temporary.name).resolve()
        self.owner = self.base / "owner"
        self.owner.mkdir(mode=0o700)
        self.factory = Factory()

    def refused(self, code, operation, message=None):
        with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
            operation()
        self.assertEqual(caught.exception.code, code, str(caught.exception))
        if message is not None:
            self.assertEqual(str(caught.exception), message)
        return caught.exception

    def near(self, deadline, seconds):
        """The deadline was set `seconds` after a moment of this test, however slow it runs."""
        self.assertLessEqual(self.started, deadline - seconds)
        self.assertLessEqual(deadline - seconds, time.monotonic())


__all__ = ["BUILD", "Factory", "OwnedCase", "Refusal", "dataclasses", "put", "sha"]
