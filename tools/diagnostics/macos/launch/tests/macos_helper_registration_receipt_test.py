#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_helper_registration_receipt_test.py
"""The registration receipt is a whole text file, and a refusal hides no context.

launchctl and the helper are the fake job table of the neighboring suite.
"""

import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_helper_registration as subject
from macos_helper_registration_mutation_test import APP, Launchd


class Receipt(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name).resolve()
        self.app = root / "A.app"
        executable = self.app / f"Contents/MacOS/{APP}"
        executable.parent.mkdir(parents=True)
        executable.write_bytes(b"x")
        self.output = root / "receipt.json"
        self.launchd = Launchd(executable.stat().st_ino)

    def observe(self):
        with (
            mock.patch.object(subject.sys, "platform", "darwin"),
            mock.patch.object(subject.subprocess, "run", self.launchd),
            mock.patch.dict(os.environ, {"RUNNER_ENVIRONMENT": "github-hosted"}),
        ):
            return subject.observe(str(self.app), str(self.output))

    def test_the_receipt_ends_with_a_newline(self):
        self.observe()
        self.assertTrue(self.output.read_bytes().endswith(b"}\n"))

    def test_a_published_refusal_keeps_the_context_of_its_caller(self):
        self.launchd.registered = True
        try:
            raise KeyError("the caller was already handling this")
        except KeyError:
            with self.assertRaises(RuntimeError) as raised:
                self.observe()
        self.assertFalse(raised.exception.__suppress_context__)
        self.assertIsInstance(raised.exception.__context__, KeyError)


if __name__ == "__main__":
    unittest.main()
