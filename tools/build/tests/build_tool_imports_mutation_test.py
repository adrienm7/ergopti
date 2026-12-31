"""The build tools import their own shared modules, whatever else is on the path."""

import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mutation_support import BUILD, ROOT, TempCase, rel
from tool_import_mutation_support import load_beside_decoys

FOLDER = ROOT / BUILD


class Imports(TempCase):
    def loads(self, tool, *decoys, stubs=()):
        done = load_beside_decoys(tool, self.tmp, decoys, stubs)
        self.assertEqual(done.returncode, 0, done.stderr)

    def test_the_changelog(self):
        self.loads(FOLDER / "release/build_changelog.py", "repo_paths.py", "identifiers.py")

    def test_the_pac_sources(self):
        self.loads(FOLDER / "release/prepare_network_pac_sources.py", "repo_paths.py")

    def test_the_toml_formatter(self):
        self.loads(ROOT / rel("tools", "format_toml.py"), rel("tools", "__init__.py"))

    def test_the_menu_fonts(self):
        fonts = [("fontTools/__init__.py", ""), ("fontTools/ttLib.py", "TTFont = woff2 = None\n")]
        self.loads(FOLDER / "imports/import-menu-fonts.py", "repo_paths.py", stubs=fonts)


if __name__ == "__main__":
    unittest.main()
