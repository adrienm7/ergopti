#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_tooltip_canvas_paths_mutation_test.py
"""Hold the canvas run to real, absolute, private paths and to honest cleanup."""

import os
import shutil
import unittest
from pathlib import Path
from unittest import mock

import macos_tooltip_canvas_run_mutation_test as runs

canvas = runs.canvas


class Paths(unittest.TestCase):
    def setUp(self):
        self.harness = runs.Run("setUp")
        self.addCleanup(self.harness.doCleanups)
        self.harness.setUp()
        self.addCleanup(self.harness.tearDown)

    def succeeded(self):
        report = self.harness.run_canvas()
        self.harness.scratch = Path(report["scratch"])
        self.assertEqual(report["status"], "ok", report.get("error"))
        return report

    def test_a_repository_reached_through_a_link_is_the_same_repository(self):
        alias = self.harness.root / "alias"
        alias.symlink_to(self.harness.repo)
        real, self.harness.repo = self.harness.repo, alias
        owner_file = real / runs.rel(
            "tools", "diagnostics", "macos/processes/macos_owned_process.py"
        )
        report = self.harness.run_canvas(owner_file=owner_file)
        self.harness.scratch = Path(report["scratch"])
        self.assertEqual(report["status"], "ok", report.get("error"))

    def test_a_missing_application_stops_before_any_evidence_is_opened(self):
        self.harness.app = self.harness.root / "Absent.app"
        with self.assertRaises(FileNotFoundError):
            self.harness.run_canvas()
        self.assertFalse(self.harness.output.exists())

    def test_a_missing_repository_stops_before_any_evidence_is_opened(self):
        self.harness.repo = self.harness.root / "absent"
        with self.assertRaises(FileNotFoundError):
            self.harness.run_canvas()
        self.assertFalse(self.harness.output.exists())

    def test_a_relative_output_is_handed_over_as_absolute(self):
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.harness.root)
        self.harness.output = Path("relative/output")
        self.succeeded()
        observed = next(call for call in self.harness.calls if call[0] == "observe")
        self.assertEqual(observed[3], self.harness.root / "relative/output")

    def test_the_scratch_folder_is_made_private(self):
        shared = self.harness.root / "shared-scratch"
        shared.mkdir()
        shared.chmod(0o755)
        self.addCleanup(shutil.rmtree, shared, True)
        with mock.patch.object(canvas.tempfile, "mkdtemp", lambda **_: str(shared)):
            self.succeeded()
        self.assertEqual(shared.stat().st_mode & 0o777, 0o700)


class Cleanup(unittest.TestCase):
    setUp = runs.Temporary.setUp

    def test_an_acquisition_that_never_registered_leaves_no_cleanup_debt(self):
        with mock.patch.object(canvas.owner, "acquire_owned", side_effect=OSError("spawn refused")):
            receipt = canvas.owned_observation(
                "engine", self.root / "config.lua", self.root, lambda _: {}, "native"
            )
        self.assertEqual(receipt["operation_error"], "spawn refused")
        self.assertEqual(receipt["cleanup_errors"], [])
        self.assertIsNone(receipt["native_owner"])


if __name__ == "__main__":
    unittest.main()
