#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_app_relocation_ownership_mutation_test.py
"""leave() after a refused enter() must not touch what the gate did not create."""

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_app_relocation as relocation  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]


class RefusedEntry(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        self.home = root / "home"
        self.installed = root / f"Applications/{APP}.app"
        self.installed.mkdir(parents=True)
        self.home.mkdir()

    def refused_then_left(self, scenario):
        moved = relocation.Relocation(scenario, self.installed, self.home, runner=None)
        with self.assertRaises(RuntimeError):
            moved.enter()
        # macos_launch_gate.run leaves every relocation whose entry failed.
        moved.runner = lambda *a, **k: type("R", (), {"returncode": 0, "stdout": "", "stderr": ""})
        moved.leave()

    def test_a_copy_the_user_already_had_survives(self):
        users = self.home / f"Applications/{APP}.app"
        users.mkdir(parents=True)
        self.refused_then_left("translocated")
        self.assertTrue(users.is_dir())

    def test_a_relocation_folder_already_there_survives(self):
        theirs = self.home / f"gitcfg/Applications de Léa/{APP}.app"
        theirs.mkdir(parents=True)
        self.refused_then_left("spaced_accented_path")
        self.assertTrue(theirs.is_dir())


if __name__ == "__main__":
    unittest.main()
