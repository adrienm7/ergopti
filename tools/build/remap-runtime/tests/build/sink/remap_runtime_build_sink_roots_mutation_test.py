# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_roots_mutation_test.py
"""Both working roots stay the ones created, and the last copy is judged at once.

Covers: Roots, LastFile.
"""

import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import (
    BUILD,
    SigningCase,
    put,
)


class Roots(SigningCase):
    def test_a_verification_folder_replaced_by_an_empty_one_is_refused(self):
        def replace():
            self.work.rename(self.base / "old-work")
            self.work.mkdir(mode=0o700)

        self.hooks["signing_identity"] = replace
        self.refused("signed_inventory")
        self.assertEqual(len(self.calls), 1)

    def test_a_signed_tree_moved_under_a_new_root_is_refused(self):
        def replace():
            old = self.tree.rename(self.base / "old-tree")
            self.tree.mkdir(mode=0o700)
            for member in list(old.iterdir()):
                member.rename(self.tree / member.name)

        self.hooks["signing_identity"] = replace
        self.refused("signed_inventory")
        self.assertEqual(len(self.calls), 1)


class LastFile(SigningCase):
    def test_an_input_changed_under_the_last_copy_is_seen_before_the_tree_is_listed(self):
        fchmod, copied = BUILD.os.fchmod, []

        def counting(descriptor, mode):
            fchmod(descriptor, mode)
            if not self.tree.is_dir():
                return
            files = [path for path in self.tree.rglob("*") if path.is_file()]
            opened = BUILD.os.fstat(descriptor).st_ino
            if opened not in {path.stat().st_ino for path in files}:
                return
            copied.append(opened)
            unsigned = self.owner / ".unsigned-runtime-preparation"
            if len(copied) == sum(path.is_file() for path in unsigned.rglob("*")):
                (self.source_root / "input.txt").write_bytes(b"edited")
                put(self.tree / "unowned", b"x", 0o644)

        with patch.object(BUILD.os, "fchmod", counting):
            self.refused("source_identity")
        self.assertEqual(self.calls, [])


if __name__ == "__main__":
    unittest.main()
