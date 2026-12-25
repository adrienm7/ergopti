#!/usr/bin/env python3
# tools/dev/tests/script_loading_mutation_test.py
"""Loading and running of scripts, shared by the mutation tests of the Python tools.

The scripts have hyphens in their names or run at import, so they are loaded by
path. Run directly, it checks its own two helpers.
"""

from __future__ import annotations

import contextlib
import importlib.util
import io
import runpy
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

TOOLS = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(TOOLS / "lib" / "_generated"))

from repo_paths import PRODUCTS, rel, repo_root  # noqa: E402  (the generated projection)

ROOT = repo_root()
DEV = TOOLS / "dev"
BENCH = TOOLS / "bench"


def load_script(path, name):
    """Imports one script by path; importing it must run no command."""
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    with mock.patch("subprocess.run", side_effect=AssertionError("import ran a command")):
        spec.loader.exec_module(module)
    return module


def run_script(path, *arguments):
    """Runs a script as __main__ and returns (exit code, stdout, stderr)."""
    out, err = io.StringIO(), io.StringIO()
    code = None
    with (
        mock.patch("sys.argv", [str(path), *arguments]),
        contextlib.redirect_stdout(out),
        contextlib.redirect_stderr(err),
    ):
        try:
            runpy.run_path(str(path), run_name="__main__")
        except SystemExit as exit_:
            code = exit_.code
        else:
            raise AssertionError(f"{path.name} did not exit")
    return code, out.getvalue(), err.getvalue()


def imports_alone(path):
    """Loads a script in a fresh isolated interpreter, where only it extends sys.path."""
    code = (
        "import importlib.util, sys\n"
        "spec = importlib.util.spec_from_file_location('alone', sys.argv[1])\n"
        "spec.loader.exec_module(importlib.util.module_from_spec(spec))\n"
    )
    result = subprocess.run(
        [sys.executable, "-I", "-B", "-c", code, str(path)], capture_output=True, text=True
    )
    return result.returncode, result.stderr


class HelperTests(unittest.TestCase):
    def test_a_script_that_cannot_import_says_why(self) -> None:
        code, err = imports_alone(DEV / "no-such-script.py")
        self.assertNotEqual(code, 0)
        self.assertIn("no-such-script.py", err)

    def test_a_script_is_loaded_without_running_anything(self) -> None:
        module = load_script(DEV / "scrub-release-notes.py", "helper_probe")
        self.assertEqual(module.ROOT, ROOT)
        self.assertNotEqual(subprocess.run.__class__.__name__, "MagicMock")

    def test_a_script_run_reports_its_status_and_output(self) -> None:
        code, out, err = run_script(DEV / "field-report/field-report-tidy.py")
        self.assertEqual((code, out), (2, ""))
        self.assertIn("usage:", err)


if __name__ == "__main__":
    unittest.main()
