# tools/diagnostics/macos/number-row/tests/prepare_number_row_composition_mode_mutation_test.py
"""A composition request with no other argument is told what the mode requires."""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / "prepare_number_row_native_causal.py"


class CompositionMode(unittest.TestCase):
    def test_a_bare_composition_flag_states_the_required_arguments(self):
        with tempfile.TemporaryDirectory() as temporary:
            done = subprocess.run(
                [sys.executable, "-B", str(SOURCE), "--composition"],
                capture_output=True,
                text=True,
                cwd=temporary,
                timeout=30,
            )
        self.assertEqual(done.returncode, 1)
        self.assertIn("composition requires head recipe projection", done.stderr)


if __name__ == "__main__":
    unittest.main()
