# tools/build/remap-runtime/tests/build/remap_runtime_build_refused_modes_mutation_test.py
"""Two command modes refuse today: files they read were never tracked.

Covers: RefusedModes.
"""

import contextlib
import io
from pathlib import Path
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, REPOSITORY


class RefusedModes(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.base = Path(temporary.name).resolve()
        self.owner = self.base / "owner"
        self.owner.mkdir(mode=0o700)

    def run_mode(self, *arguments):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = BUILD.main([str(REPOSITORY), str(self.owner), *arguments])
        return status, out.getvalue(), err.getvalue()

    def test_the_export_refuses_without_its_untracked_distribution_source(self):
        self.assertFalse((REPOSITORY / BUILD.DISTRIBUTION_RELATIVE).exists())
        status, out, err = self.run_mode(
            "--export-owned",
            "--signing-identity",
            "A" * 40,
            "--signing-keychain",
            str(self.base / "keychain"),
            "--signing-public-leaf",
            str(self.base / "leaf.cer"),
        )
        self.assertEqual((status, out), (1, ""), err)
        self.assertIn("unsigned preparation not completed: unsafe_path", err)

    def test_the_source_controls_refuse_without_their_untracked_companions(self):
        for relative, _ in BUILD.SOURCE_CONTROL_INPUTS:
            self.assertFalse((REPOSITORY / relative).exists(), relative)
        status, out, err = self.run_mode("--source-controls", "--budget", "300")
        self.assertEqual((status, out), (1, ""), err)
        self.assertIn("Owned runtime compilation refused: unsafe_path", err)


if __name__ == "__main__":
    unittest.main()
