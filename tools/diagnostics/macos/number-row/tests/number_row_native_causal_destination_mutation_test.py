#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_native_causal_destination_mutation_test.py
"""The destination of the historical projection of number_row_native_causal.py."""

import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import number_row_native_causal as core
from number_row_causal_fake_git_support import FakeGit
from number_row_causal_mutation_support import WithWorld


class Destination(FakeGit, WithWorld):
    def test_a_destination_without_its_parent_is_refused_and_nothing_is_written(self):
        world = self.world
        for path, data in world.old.items():
            world.write(path, data)
        world.git("reset", "-q", "--hard", world.original_head)
        parent = world.root / "absent"
        with self.assertRaises(FileNotFoundError):
            core.materialize_projection(
                world.repo, world.original_head, world.recipe_path, parent / "out"
            )
        self.assertFalse(parent.exists())


if __name__ == "__main__":
    unittest.main()
