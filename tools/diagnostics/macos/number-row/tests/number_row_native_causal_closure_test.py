#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_native_causal_closure_test.py
"""Returned composition, quiet ancestry check and entry of number_row_native_causal.py."""

import ast
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import number_row_native_causal as core
from number_row_causal_mutation_support import AUXILIARY, REMAP, WithWorld


class Returned(WithWorld):
    def setUp(self):
        super().setUp()
        world = self.world
        for path in REMAP + world.network:
            world.write(path, world.old[path])
        world.head = world.commit()

    def create(self, record):
        path, digest = self.approval(record)
        world = self.world
        return core.create_composition(world.repo, world.head, world.recipe_path, path, digest)

    def test_the_validated_composition_is_returned(self):
        world = self.world
        composition = self.create(world.record(AUXILIARY))
        rows = [world.row(p, world.old[p]) for p in world.old if p != AUXILIARY]
        self.assertEqual(composition["schema"], 1)
        self.assertIn(world.row(AUXILIARY, world.new[AUXILIARY]), composition["paths"])
        self.assertEqual([row for row in composition["paths"] if row["path"] != AUXILIARY], rows)

    def test_an_unknown_approved_commit_is_refused_without_git_noise(self):
        unknown = self.world.record(AUXILIARY, published_source_commit="1" * 40)
        envelope = {**self.world.envelope([AUXILIARY]), "approvals": [unknown]}
        for record in (unknown, envelope):
            with tempfile.TemporaryFile() as noise:
                saved = os.dup(2)
                os.dup2(noise.fileno(), 2)
                try:
                    self.refused(
                        "approved committed source is not an ancestor", self.create, record
                    )
                finally:
                    os.dup2(saved, 2)
                    os.close(saved)
                noise.seek(0)
                self.assertEqual(noise.read(), b"")


class Entry(unittest.TestCase):
    def test_run_as_a_program_exits_with_the_status_of_main(self):
        source = Path(core.__file__).read_text(encoding="utf-8")
        guard = ast.Module(body=[ast.parse(source).body[-1]], type_ignores=[])
        names = {"__name__": "__main__", "sys": sys, "main": lambda: 7}
        with self.assertRaises(SystemExit) as caught:
            exec(compile(guard, core.__file__, "exec"), names)
        self.assertEqual(caught.exception.code, 7)


if __name__ == "__main__":
    unittest.main()
