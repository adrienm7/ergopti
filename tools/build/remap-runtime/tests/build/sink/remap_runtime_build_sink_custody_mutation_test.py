# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_custody_mutation_test.py
"""Nothing is created once a source, the unsigned copy or a credential moved.

Also the smallest certificate, and the folders above the certificate alone.

Covers: BeforeTheTree, Certificate.
"""

import hashlib
import os
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, CLI, SigningCase, put


class BeforeTheTree(SigningCase):
    def change_after_admission(self, change):
        """Apply a change once the credentials are admitted, before any folder."""
        lexists, done = os.path.lexists, []

        def looking(path):
            if not done:
                done.append(path)
                change()
            return lexists(path)

        patcher = patch.object(BUILD.os.path, "lexists", looking)
        self.addCleanup(patcher.stop)
        patcher.start()

    def nothing_created(self, code, **options):
        self.refused(code, **options)
        self.assertFalse(self.tree.exists())
        self.assertFalse(self.work.exists())
        self.assertEqual(self.calls, [])

    def test_a_changed_compilation_input_creates_nothing(self):
        edit = self.source_root / "input.txt"
        self.change_after_admission(lambda: edit.write_bytes(b"edited"))
        self.nothing_created("source_identity")

    def test_a_changed_unsigned_copy_creates_nothing(self):
        copy = self.owner / ".unsigned-runtime-preparation"
        self.change_after_admission(lambda: (copy / CLI).write_bytes(b"other program"))
        self.refused("identity_changed")
        self.assertFalse(self.tree.exists())

    def test_a_changed_keychain_creates_nothing(self):
        self.change_after_admission(lambda: self.keychain.chmod(0o644))
        self.nothing_created("identity_changed")

    def test_a_leftover_verification_folder_leaves_no_new_signed_tree(self):
        self.work.mkdir(mode=0o700)
        self.refused("signed_collision")
        self.assertFalse(self.tree.exists())


class Certificate(SigningCase):
    def test_a_certificate_of_one_byte_is_admitted(self):
        self.public_leaf.write_bytes(b"c")
        self.identity = hashlib.sha1(b"c").hexdigest().upper()
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)

    def test_the_folders_above_the_certificate_alone_must_stay_the_same(self):
        outer = self.base / "certificates"
        certificate = outer / "kept/leaf.cer"
        put(certificate, self.public_leaf.read_bytes(), 0o644)
        self.public_leaf = certificate

        def replace_outer():
            old = outer.with_name("old")
            outer.rename(old)
            outer.mkdir()
            # The folder and the file themselves stay the admitted ones.
            (old / "kept").rename(outer / "kept")

        self.hooks["signing_identity"] = replace_outer
        self.refused("identity_changed")
        self.assertEqual([call[0] for call in self.calls], ["signing_identity"])


if __name__ == "__main__":
    unittest.main()
