"""Drive the disconnected-output observation through a fake child process."""

import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from hs274_disconnect import disconnected_capture

DIAGNOSTIC = "Physical capture failed: Capture output disconnected\n"


class Child:
    """A child that exits with a chosen status, or hangs until killed."""

    pid = 77

    def __init__(self, status, text=DIAGNOSTIC, hang=False):
        self.status, self.text, self.hang = status, text, hang
        self.returncode = None
        self.killed = False
        self.waits = []

    def __call__(self, command, stdout, stderr):
        self.command = command
        self.write_error = None
        try:
            os.write(stdout, b"x")
        except OSError as error:
            self.write_error = type(error)
        stderr.write(self.text)
        stderr.flush()
        return self

    def wait(self, timeout):
        self.waits.append(timeout)
        if self.hang and not self.killed:
            raise subprocess.TimeoutExpired("capture", timeout)
        self.returncode = self.status

    def poll(self):
        return self.returncode

    def kill(self):
        self.killed = True


class DisconnectMutationTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.output = Path(directory.name)

    def run_capture(self, child, report, **options):
        with patch("hs274_disconnect.subprocess.Popen", child):
            disconnected_capture(["capture"], self.output, report, **options)

    def test_expected_failure_is_recorded(self):
        child, report = Child(1), {}
        self.run_capture(child, report)
        self.assertEqual(child.command, ["capture"])
        self.assertIs(child.write_error, BrokenPipeError)
        self.assertEqual(child.waits, [20])
        self.assertFalse(child.killed)
        self.assertEqual(
            report,
            {
                "processes": {"disconnected-stream": {"pid": 77, "exit": 1, "reaped": True}},
                "stream_disconnect": {"stderr": DIAGNOSTIC},
            },
        )
        log = self.output / "hs274-remap-disconnected-stream-stderr.log"
        self.assertEqual(log.read_text(), DIAGNOSTIC)

    def test_existing_process_state_is_kept(self):
        report = {"processes": {"disconnected-stream": {"owner": "test"}}}
        self.run_capture(Child(1), report)
        self.assertEqual(
            report["processes"]["disconnected-stream"],
            {"owner": "test", "exit": 1, "reaped": True},
        )

    def test_hung_child_is_killed_and_reaped(self):
        child, report = Child(1, hang=True), {}
        with self.assertRaises(subprocess.TimeoutExpired):
            self.run_capture(child, report, timeout=5)
        self.assertTrue(child.killed)
        self.assertEqual(child.waits, [5, 3])
        self.assertEqual(
            report["processes"]["disconnected-stream"],
            {"pid": 77, "forced_cleanup": True, "exit": 1, "reaped": True},
        )

    def test_other_exit_or_diagnostic_is_refused(self):
        for child in (Child(0), Child(2), Child(1, "Capture output disconnected")):
            with self.subTest(status=child.status, text=child.text):
                log = self.output / "hs274-remap-disconnected-stream-stderr.log"
                log.unlink(missing_ok=True)
                with self.assertRaisesRegex(
                    RuntimeError,
                    "^Capture did not report the expected disconnected output failure$",
                ):
                    self.run_capture(child, {})


if __name__ == "__main__":
    unittest.main()
