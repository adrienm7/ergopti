# tools/build/remap-runtime/product/tests/owned_runtime_helper_compile_check_folder_mutation_test.py
"""A private folder that is gone before the check starts is reported as itself."""

import importlib.util
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import HERE, ROOT

SPEC = importlib.util.spec_from_file_location(
    "helper_check_folder", HERE / "remap-runtime/product/owned_runtime_helper_compile_check.py"
)
CHECK = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECK)


class Folder(unittest.TestCase):
    def test_a_vanished_private_folder_is_named_before_anything_is_made_in_it(self):
        gone = ROOT / "no-such-private-folder"
        self.assertFalse(gone.exists())
        temporary = mock.MagicMock()
        temporary.return_value.__enter__.return_value = str(gone)
        with (
            mock.patch.object(CHECK.sys, "platform", "darwin"),
            mock.patch.object(
                CHECK.subprocess, "run", lambda *args, **options: SimpleNamespace(stdout=str(ROOT))
            ),
            mock.patch.object(CHECK, "load_product", lambda: SimpleNamespace()),
            mock.patch.object(CHECK.tempfile, "TemporaryDirectory", temporary),
            self.assertRaises(FileNotFoundError) as caught,
        ):
            CHECK.main()
        self.assertEqual(Path(caught.exception.filename), gone)


if __name__ == "__main__":
    unittest.main()
