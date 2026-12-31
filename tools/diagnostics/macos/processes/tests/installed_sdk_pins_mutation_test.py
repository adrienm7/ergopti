# tools/diagnostics/macos/processes/tests/installed_sdk_pins_mutation_test.py
"""Every input the software controls authenticate exists and carries a full digest."""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import repo_root  # noqa: E402  (the generated projection)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import run_installed_sdk_software_controls as subject

ROOT = repo_root(Path(subject.__file__))


class Pins(unittest.TestCase):
    def test_each_pinned_input_names_a_file(self):
        for relative, digest in subject.INPUTS.items():
            self.assertTrue((ROOT / relative).is_file(), relative)
            self.assertRegex(digest, r"\A[0-9a-f]{64}\Z")
        self.assertRegex(subject.PROVENANCE_SHA256, r"\A[0-9a-f]{64}\Z")


if __name__ == "__main__":
    unittest.main()
