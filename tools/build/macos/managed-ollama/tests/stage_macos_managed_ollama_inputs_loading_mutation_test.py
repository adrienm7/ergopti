"""How the staging command loads the catalogue owner."""

import importlib.util
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import HERE

SPEC = importlib.util.spec_from_file_location(
    "managed_inputs_loading", HERE / "macos/managed-ollama/stage-macos-managed-ollama-inputs.py"
)
INPUTS = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(INPUTS)


class Owner(unittest.TestCase):
    def test_the_owner_carries_a_module_name_its_diagnostics_can_show(self):
        self.assertTrue(INPUTS.OWNER.__name__.isidentifier())
        self.assertEqual(INPUTS.OWNER.Inputs.__module__, INPUTS.OWNER.__name__)


if __name__ == "__main__":
    unittest.main()
