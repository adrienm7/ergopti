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


class Script(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="fix-locale-script-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for folder in ("tools/locale", "tools/lib", "shared/core/i18n/data/locales"):
            (self.root / folder).mkdir(parents=True)
        self.script = self.root / "tools" / "locale" / "fix_locale_control_chars.py"
        shutil.copyfile(HERE / "fix_locale_control_chars.py", self.script)
        (self.root / "tools" / "lib" / "paths.py").write_text(
            "from pathlib import Path\n"
            "def shared(*parts):\n"
            "    return Path(__file__).parents[2].joinpath('shared', *parts)\n",
            encoding="utf-8",
        )
        self.locales = self.root / "shared" / "core" / "i18n" / "data" / "locales"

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


if __name__ == "__main__":
    unittest.main()
