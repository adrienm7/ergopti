#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_launch_gate_leftover_test.py
"""A scenario seeded over a leftover repository folder deletes nothing in it."""

import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_app_dirs as app_dirs
import macos_launch_gate as gate
from macos_launch_gate_mutation_support import Temporary


class Leftover(Temporary):
    def test_an_earlier_hammerspoon_folder_is_kept_beside_the_new_one(self):
        leftover = self.root / "gitcfg/hammerspoon"
        leftover.mkdir(parents=True)
        (leftover / "keep.lua").write_text("theirs", encoding="utf-8")
        state = gate.seed("symlink_hammerspoon", self.root, None, "2026-03-04")
        link = self.root / app_dirs.CONFIG_RELATIVE / "hammerspoon"
        self.assertEqual(state["symlinks"], [str(link)])
        self.assertEqual((link / "keep.lua").read_text(encoding="utf-8"), "theirs")
        self.assertTrue((link / "hammerspoon").is_dir())


if __name__ == "__main__":
    unittest.main()
