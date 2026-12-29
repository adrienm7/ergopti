#!/usr/bin/env python3
# tools/dev/field-report/field_toml_cases_test.py
"""The field report tools read TOML on a Python without tomllib (before 3.11)."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS.parents[1] / "lib" / "_generated"))

from repo_paths import rel, repo_root  # noqa: E402  (the generated projection)

SHARED = repo_root() / rel("ergoptia.shared")

# Runs a script as its own program, on an interpreter that lacks tomllib. The
# older pip's parser is tomllib under its first name.
OLDER_PYTHON = """
import runpy, sys, types
parser = __import__("tomllib")
sys.modules["tomllib"] = None
pip, vendor = types.ModuleType("pip"), types.ModuleType("pip._vendor")
sys.modules.update({"pip": pip, "pip._vendor": vendor})
if sys.argv.pop(1) == "pip":
    vendor.tomli = parser
sys.argv = sys.argv[1:]
runpy.run_path(sys.argv[0], run_name="__main__")
"""


def run(pip, script, *arguments):
    """Runs one tool without tomllib, with or without pip's copy of it."""
    return subprocess.run(
        [sys.executable, "-c", OLDER_PYTHON, pip, str(TOOLS / script), *map(str, arguments)],
        capture_output=True,
        encoding="utf-8",
        check=False,
    )


class OlderPythonTests(unittest.TestCase):
    def test_the_collisions_are_listed(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            personal = Path(temporary) / "personal.toml"
            personal.write_text('[[mine]]\n"é★" = { output = "secret" }\n', encoding="utf-8")
            bundled = Path(temporary) / "bundled"
            bundled.mkdir()
            (bundled / "a.toml").write_text('[[b]]\n"é★" = { output = "x" }\n', encoding="utf-8")
            result = run("pip", "hotstring-collisions.py", personal, bundled)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("1 personal trigger(s) shared with a bundled one", result.stdout)

            personal.write_text("not = = toml", encoding="utf-8")
            result = run("pip", "hotstring-collisions.py", personal, bundled)
            self.assertEqual(result.returncode, 1)
            self.assertIn("is not valid TOML", result.stderr)

    def test_the_folders_of_the_driver_are_printed(self) -> None:
        result = run("pip", "field-report-paths.py", SHARED)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotEqual(result.stdout, "")

    def test_a_log_is_scrubbed(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            log = Path(temporary) / "a.log"
            log.write_text("a line\n", encoding="utf-8")
            bundled = Path(temporary) / "bundled"
            bundled.mkdir()
            (bundled / "a.toml").write_text('[[b]]\n"x★" = { output = "y" }\n', encoding="utf-8")
            result = run("pip", "field-log-scrub.py", log, Path(temporary) / "out.log", bundled)
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_a_python_without_any_parser_says_what_to_install(self) -> None:
        for script in ("hotstring-collisions.py", "field-report-paths.py", "field-log-scrub.py"):
            with self.subTest(script=script):
                result = run("none", script)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(
                    result.stderr.strip(),
                    "TOML cannot be read: install Python 3.11 or newer, "
                    "or pip 21.2 or newer for this Python.",
                )


if __name__ == "__main__":
    unittest.main()
