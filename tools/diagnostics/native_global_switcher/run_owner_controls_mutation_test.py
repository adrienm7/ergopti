# tools/diagnostics/native_global_switcher/run_owner_controls_mutation_test.py
"""Refusal, scope naming and command line controls; no Lua interpreter is run."""

import contextlib
import io
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import run_owner_controls

HERE = Path(__file__).resolve().parent
MESSAGE = "Global switcher portable control setup or interpreter refused.\n"


class RunnerBoundaries(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.source = Path(directory.name)
        for name in ("global-switcher.lua", "test_probe_owner.lua"):
            (self.source / name).write_bytes((HERE / name).read_bytes())

    def test_only_the_first_census_opening_is_read(self):
        tests = self.source / "test_probe_owner.lua"
        tests.write_bytes(tests.read_bytes() + b"\n-- local cases = { is quoted here\n")
        with patch.object(
            run_owner_controls.subprocess, "run", return_value=SimpleNamespace(returncode=0)
        ):
            self.assertEqual(run_owner_controls.run_controls("lua", self.source), 0)

    def test_quoted_names_before_the_census_are_not_cases(self):
        tests = self.source / "test_probe_owner.lua"
        tests.write_bytes(b'local early = "foreign_name"\n' + tests.read_bytes())
        with patch.object(
            run_owner_controls.subprocess, "run", return_value=SimpleNamespace(returncode=0)
        ):
            self.assertEqual(run_owner_controls.run_controls("lua", self.source), 0)

    def test_scope_is_named_after_this_diagnostic(self):
        names = []

        def observe(argv, **options):
            names.append(Path(argv[2]).name)
            return SimpleNamespace(returncode=0)

        with patch.object(run_owner_controls.subprocess, "run", side_effect=observe):
            run_owner_controls.run_controls("lua", str(self.source))
        self.assertRegex(names[0], r"-global-switcher-controls-[a-z0-9_]{8}$")

    def test_inventory_difference_is_explained(self):
        (self.source / "test_probe_owner.lua").write_text('local cases = {\n"other"\n}\n')
        with self.assertRaisesRegex(
            ValueError,
            "^Portable control inventory differs from the reviewed diagnostic version$",
        ):
            run_owner_controls.run_controls("lua", self.source)

    def test_setup_refusals_exit_one_with_a_fixed_message(self):
        for failure in (OSError("x"), ValueError("y")):
            errors = io.StringIO()
            with patch.object(run_owner_controls, "run_controls", side_effect=failure):
                with contextlib.redirect_stderr(errors):
                    self.assertEqual(run_owner_controls.main(["--lua", "lua"]), 1)
            self.assertEqual(errors.getvalue(), MESSAGE)

    def test_interpreter_is_required(self):
        with patch.object(run_owner_controls, "run_controls", return_value=0) as run:
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as code:
                run_owner_controls.main([])
        self.assertEqual(code.exception.code, 2)
        run.assert_not_called()

    def test_default_sources_are_beside_the_runner(self):
        with patch.object(run_owner_controls, "run_controls", return_value=0) as run:
            run_owner_controls.main(["--lua", "lua"])
        run.assert_called_once_with("lua", HERE)

    def test_script_entry_propagates_the_refusal_status(self):
        absent = self.source / "absent-interpreter"
        result = subprocess.run(
            [sys.executable, str(HERE / "run_owner_controls.py"), "--lua", str(absent)],
            capture_output=True,
            text=True,
            cwd=self.source,
        )
        self.assertEqual((result.returncode, result.stderr), (1, MESSAGE))


if __name__ == "__main__":
    unittest.main(verbosity=2)
