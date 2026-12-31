"""Pin the picker command, admission verdict and partial-output receipts."""

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import hs274_accessibility_picker as picker


class PickerMutationTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.app = self.make("Hammerspoon.app")
        self.report = {}

    def make(self, name, binary=True):
        macos = self.root / name / "Contents/MacOS"
        macos.mkdir(parents=True)
        if binary:
            (macos / "Hammerspoon").write_text("x")
        return self.root / name

    def select(self, response, app=None):
        with (
            patch.dict("os.environ", {"RUNNER_TEMP": "/tmp/fixture"}),
            patch.object(picker.subprocess, "run", side_effect=[response]) as self.run,
        ):
            picker.select_application(app or self.app, self.report)

    def response(self, code=0, stdout="application_selected\n"):
        return SimpleNamespace(returncode=code, stdout=stdout, stderr="e")

    def test_selection_passes_paths_as_data(self):
        self.select(self.response())
        arguments, options = self.run.call_args
        self.assertEqual(
            arguments[0],
            [
                "/usr/bin/osascript",
                "-e",
                picker.SCRIPT,
                str(self.app),
                "/tmp/fixture/hs274-picker-before-open.png",
                "/tmp/fixture/hs274-picker-after-open.png",
            ],
        )
        self.assertEqual(options, {"capture_output": True, "text": True, "timeout": 15})
        self.assertEqual(
            self.report,
            {
                "hammerspoon_accessibility_picker": {
                    "exit": 0,
                    "stdout": "application_selected\n",
                    "stderr": "e",
                }
            },
        )

    def test_only_the_owned_bundle(self):
        for app in (self.make("Other.app"), self.make("x/Hammerspoon.app", binary=False)):
            with self.subTest(app):
                with self.assertRaisesRegex(
                    ValueError, "^Missing owned Hammerspoon application bundle$"
                ):
                    self.select(self.response(), app=app)
                self.run.assert_not_called()
        with self.assertRaises(FileNotFoundError):
            self.select(self.response(), app=self.root / "absent")

    def test_unconfirmed_selection(self):
        for response in (self.response(1), self.response(0, "no")):
            with self.subTest(response):
                with self.assertRaisesRegex(
                    RuntimeError, "^Owned application selection was not confirmed$"
                ):
                    self.select(response)

    def test_timeout_decodes_partial_output(self):
        error = subprocess.TimeoutExpired("osascript", 15, output=b"a\xff", stderr=None)
        with self.assertRaises(subprocess.TimeoutExpired):
            self.select(error)
        self.assertEqual(
            self.report["hammerspoon_accessibility_picker"],
            {"timed_out": True, "stdout": "a�", "stderr": None},
        )


if __name__ == "__main__":
    unittest.main()
