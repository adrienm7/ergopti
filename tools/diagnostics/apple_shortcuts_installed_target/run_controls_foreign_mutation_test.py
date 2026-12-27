# tools/diagnostics/apple_shortcuts_installed_target/run_controls_foreign_mutation_test.py
"""A case that only shares the module's name as a prefix is not the module's case."""

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
MODULE = "test_installed_target_reader"
SOURCE = """
import types
import unittest


class A(unittest.TestCase):
    def test_a(self):
        pass


A.__module__ = "test_installed_target_reader_support"
"""


class Foreign(unittest.TestCase):
    def test_a_case_of_a_neighboring_module_is_refused(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "candidate").mkdir()
            (root / "candidate" / (MODULE + ".py")).write_text(SOURCE)
            name = MODULE + "_support.A.test_a"
            (root / "plan.json").write_text(json.dumps({"groups": {"reader": [name]}}))
            process = subprocess.run(
                [sys.executable, "-B", str(HERE / "run_controls.py"), "--worker", str(root),
                 "--plan", str(root / "plan.json"), "--group", "reader",
                 "--result", str(root / "result.json")],
                capture_output=True,
                text=True,
                cwd=root,
                timeout=30,
            )  # fmt: skip
            self.assertNotEqual(process.returncode, 0)
            self.assertIn("selection_refused", process.stderr)
            self.assertFalse((root / "result.json").exists())


if __name__ == "__main__":
    unittest.main()
