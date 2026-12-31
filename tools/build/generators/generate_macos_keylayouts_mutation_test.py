"""The repository binding hands the generator its export and both folders."""

import runpy
import sys
import types
import unittest
from unittest import mock
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE, ROOT, rel

TOOL = HERE / "generators/generate_macos_keylayouts.py"
sys.path.insert(0, str(HERE.parent / "lib"))
from paths import repo


class Binding(unittest.TestCase):
    def run_tool(self, *arguments):
        calls = []
        fake = types.ModuleType("generate_keylayouts")
        fake.main = lambda name, **options: calls.append((name, options))
        with (
            mock.patch.dict(sys.modules, {"generate_keylayouts": fake}),
            mock.patch.object(sys, "argv", [str(TOOL), *arguments]),
            mock.patch.object(
                sys, "path", [p for p in sys.path if p != str(ROOT / rel("tools.lib"))]
            ),
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
            added = sys.path[:2]
        return calls, added

    def expected(self, name):
        return [
            (
                name,
                {
                    "input_directory": repo("layouts.kbdedit"),
                    "output_directory": repo("layouts.macos_bundles"),
                    "overwrite": True,
                },
            )
        ]

    def test_default_export_and_named_export(self):
        calls, added = self.run_tool()
        self.assertEqual(calls, self.expected("Ergopti_v2.2.2_v0.keylayout"))
        self.assertEqual(
            added, [str(repo("generator", "src", "macos")), str(ROOT / rel("tools.lib"))]
        )
        self.assertEqual(self.run_tool("other.keylayout")[0], self.expected("other.keylayout"))

    def test_importing_generates_nothing(self):
        fake = types.ModuleType("generate_keylayouts")
        fake.main = mock.Mock()
        with mock.patch.dict(sys.modules, {"generate_keylayouts": fake}):
            runpy.run_path(str(TOOL), run_name="imported")
        fake.main.assert_not_called()


if __name__ == "__main__":
    unittest.main()
