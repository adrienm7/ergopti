# tools/build/remap-runtime/source/tests/remap_runtime_source_conserved_mutation_test.py
"""Bytes the broker step must not move, and dangling links named as unavailable."""

import os
import unittest
from unittest.mock import patch

import remap_runtime_source_mutation_support as S
from remap_runtime_source_mutation_support import LIFECYCLE, SUBJECT, Base
from remap_runtime_source_mutation_support import setUpModule, tearDownModule  # noqa: F401


class Overreaching(dict):
    """Broker outputs that name their own scope, then write one path beyond it."""

    def __iter__(self):
        return super().__iter__()

    def keys(self):
        return [*super().keys(), LIFECYCLE]

    def __getitem__(self, key):
        return b"moved" if key == LIFECYCLE else super().__getitem__(key)


class Conserved(Base):
    def test_a_broker_step_writing_outside_its_scope_is_refused(self):
        actual = S.WORLD.transport
        with patch.object(
            S.WORLD, "transport", lambda rows, header: Overreaching(actual(rows, header))
        ):
            self.refused(
                "inventory",
                "Complete following projection or conserved auth bytes differ",
                lambda: SUBJECT._assemble_vhd_outputs(
                    S.WORLD.originals, S.PROJECTION.dependencies, S.WORLD.deadline
                ),
            )


class Dangling(Base):
    def linked(self):
        root = self.scratch()
        os.symlink("nowhere", root / "dangling")
        return root

    def test_a_dangling_source_input_is_unavailable(self):
        root = self.linked()
        self.refused(
            "unsafe_path",
            "Actual source input is unavailable",
            lambda: SUBJECT.read_input(root, "dangling", 16, S.WORLD.deadline),
        )

    def test_a_staged_link_below_a_dangling_folder_is_unavailable(self):
        root = self.linked()
        self.refused(
            "unsafe_path",
            "Actual staged source link is unavailable",
            lambda: SUBJECT._staged_link(root, "dangling/leaf", S.WORLD.deadline),
        )

    def test_a_dangling_staged_tree_is_unavailable(self):
        root = self.linked()
        self.refused(
            "unsafe_path",
            "Actual staged tree is unavailable",
            lambda: SUBJECT._staged_inventory(root / "dangling", S.WORLD.deadline),
        )


if __name__ == "__main__":
    unittest.main()
