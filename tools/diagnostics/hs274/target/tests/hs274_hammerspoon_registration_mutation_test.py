"""Pin bundle admission and exact resolution readback of native registration."""

import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs274_hammerspoon_registration as registration


class HammerspoonRegistrationMutationTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.app = self.make("Hammerspoon.app")
        self.report = {}
        self.good = {
            "identifier": "org.hammerspoon.Hammerspoon",
            "status": 0,
            "after": str(self.app),
        }

    def make(self, name, binary=True):
        macos = self.root / name / "Contents/MacOS"
        macos.mkdir(parents=True)
        if binary:
            (macos / "Hammerspoon").write_text("x")
        return self.root / name

    def register(self, response=None, app=None, status=0):
        if response is None:
            response = self.good
        if not isinstance(response, BaseException):
            response = SimpleNamespace(returncode=status, stdout=json.dumps(response), stderr="log")
        with patch.object(registration.subprocess, "run", side_effect=[response]) as self.run:
            registration.register_application(self.report, app or self.app)
        return self.report["hammerspoon_registration"]

    def test_exact_resolution(self):
        state = self.register()
        self.assertEqual(
            state,
            {
                "exit": 0,
                "stdout": json.dumps(self.good),
                "stderr": "log",
                "truncated": False,
                "resolution": self.good,
            },
        )
        arguments, options = self.run.call_args
        self.assertEqual(
            arguments[0],
            ["/usr/bin/osascript", "-l", "JavaScript", "-e", registration.SCRIPT, str(self.app)],
        )
        self.assertEqual(options, {"capture_output": True, "text": True, "timeout": 10})

    def test_only_the_owned_bundle_is_registered(self):
        for app in (self.make("Other.app"), self.make("x/Hammerspoon.app", binary=False)):
            with self.subTest(app):
                with self.assertRaisesRegex(ValueError, "^Missing owned Hammerspoon bundle$"):
                    self.register(app=app)
                self.run.assert_not_called()
        with self.assertRaises(FileNotFoundError):
            self.register(app=self.root / "absent")

    def test_failed_command(self):
        with self.assertRaisesRegex(
            RuntimeError, "^Native Hammerspoon registration command failed$"
        ):
            self.register(status=1)
        self.assertNotIn("resolution", self.report["hammerspoon_registration"])

    def test_inexact_resolution(self):
        for response in (
            [],
            dict(self.good, identifier="other"),
            dict(self.good, status=1),
            dict(self.good, status=False),
            dict(self.good, after=None),
        ):
            with self.subTest(response):
                with self.assertRaisesRegex(
                    RuntimeError, "^Native Hammerspoon bundle resolution is not exact$"
                ):
                    self.register(response)

    def test_timeout_retains_partial_output(self):
        with self.assertRaises(subprocess.TimeoutExpired):
            self.register(subprocess.TimeoutExpired("osascript", 10, output=b"partial"))
        self.assertEqual(
            self.report["hammerspoon_registration"],
            {"timed_out": True, "stdout": "partial", "stderr": "", "truncated": False},
        )


if __name__ == "__main__":
    unittest.main()
