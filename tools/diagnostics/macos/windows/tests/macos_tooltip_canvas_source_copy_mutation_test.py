#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_tooltip_canvas_source_copy_mutation_test.py
"""Refuse a source snapshot that is not the source that was fenced."""

import sys
import shutil
import unittest
from pathlib import Path
from unittest import mock

import macos_tooltip_canvas_run_mutation_test as runs

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (generated projection)

canvas = runs.canvas


class SourceCopy(unittest.TestCase):
    def setUp(self):
        self.harness = runs.Run("setUp")
        self.addCleanup(self.harness.doCleanups)
        self.harness.setUp()
        self.addCleanup(self.harness.tearDown)

    def test_a_copied_source_that_differs_is_refused(self):
        real = shutil.copytree

        def lossy(source, destination, *a, **k):
            real(source, destination, *a, **k)
            if Path(destination).name == "macos":
                (Path(destination) / "a.lua").write_bytes(b"other")

        with mock.patch.object(canvas.shutil, "copytree", lossy):
            report = self.harness.run_canvas()
        self.harness.scratch = Path(report["scratch"])
        self.assertEqual(
            (report["status"], report.get("error")),
            ("error", f"Source copy differs: {rel('ergoptia.macos')}/a.lua"),
        )

    def test_a_copied_source_that_drifts_during_observation_is_refused(self):
        def drift():
            observed = next(call for call in self.harness.calls if call[0] == "observe")
            (observed[2].parent / f"source/{rel('ergoptia.macos')}/a.lua").write_bytes(b"z")

        self.harness.during = drift
        self.harness.observation = lambda group, output, version, unchanged: unchanged()
        report = self.harness.run_canvas()
        self.harness.scratch = Path(report["scratch"])
        self.assertEqual(
            (report["status"], report.get("error")),
            (
                "error",
                "Copied production source drifted during native observation: "
                f"{rel('ergoptia.macos')}/a.lua",
            ),
        )


if __name__ == "__main__":
    unittest.main()
