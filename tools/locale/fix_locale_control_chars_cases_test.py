#!/usr/bin/env python3
# tools/locale/fix_locale_control_chars_cases_test.py

"""
==============================================================================
MODULE: Locale Control Character Repair Cases
DESCRIPTION:
The repair reads the catalogue of the shared tree and never reports success when
it found nothing to read. The script runs from a copy beside a stand-in path
resolver, so the shipped locales are never touched.
==============================================================================
"""

from __future__ import annotations

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "lib"))
import paths  # noqa: E402

# Where the repair tool, its path resolver and the catalogue stand in a checkout.
TOOL = HERE.relative_to(paths.REPO_ROOT)
LIB = TOOL.parent / "lib"
CATALOGUE = Path("core") / "i18n" / "data" / "locales"


class Script(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="fix-locale-script-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.locales = self.root / "shared" / CATALOGUE
        for folder in (self.root / TOOL, self.root / LIB, self.locales):
            folder.mkdir(parents=True)
        self.script = self.root / TOOL / "fix_locale_control_chars.py"
        shutil.copyfile(HERE / "fix_locale_control_chars.py", self.script)
        (self.root / LIB / "paths.py").write_text(
            "from pathlib import Path\n"
            "def shared(*parts):\n"
            f"    return Path({str(self.root / 'shared')!r}).joinpath(*parts)\n",
            encoding="utf-8",
        )

    def launch(self, *argv, cwd=None):
        return subprocess.run(
            [sys.executable, *(argv or [str(self.script)])],
            cwd=cwd or self.script.parent,
            capture_output=True,
            text=True,
            check=False,
        )

    def test_a_broken_locale_of_the_shared_tree_is_repaired(self):
        path = self.locales / "fr.json"
        path.write_bytes(b'{"a": "x\ty",,"b": "z"}')
        result = self.launch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(path.read_bytes(), b'{"a": "x\\ty","b": "z"}')

    def test_finding_no_locale_is_a_failure(self):
        result = self.launch()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertEqual(result.stdout, "")
        self.assertEqual(result.stderr, f"ERROR: no locale file under {self.locales}\n")

    def test_a_foreign_paths_module_does_not_replace_the_repository_resolver(self):
        elsewhere = self.root / "elsewhere"
        elsewhere.mkdir()
        (elsewhere / "paths.py").write_text("raise SystemExit(7)\n", encoding="utf-8")
        (self.locales / "fr.json").write_text("{}", encoding="utf-8")
        launch = "import runpy, sys; runpy.run_path(sys.argv[1], run_name='__main__')"
        result = self.launch("-c", launch, str(self.script), cwd=elsewhere)
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
