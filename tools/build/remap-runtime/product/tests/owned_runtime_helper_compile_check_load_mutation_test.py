# tools/build/remap-runtime/product/tests/owned_runtime_helper_compile_check_load_mutation_test.py
"""The helper compile check loads the product builder under a name of its own."""

import importlib.util
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import HERE

SPEC = importlib.util.spec_from_file_location(
    "helper_check_load", HERE / "remap-runtime/product/owned_runtime_helper_compile_check.py"
)
CHECK = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECK)


class Load(unittest.TestCase):
    def test_the_builder_has_its_own_module_name(self):
        self.assertEqual(CHECK.load_product().__name__, "owned_runtime_product_build_compile_check")


if __name__ == "__main__":
    unittest.main()
