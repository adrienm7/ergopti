# tools/diagnostics/native_global_switcher/run_owner_controls_census_mutation_test.py
"""A control file without its census is refused; the command documents its interpreter."""

import contextlib
import io
import tempfile
import unittest
from pathlib import Path

import run_owner_controls

HERE = Path(__file__).resolve().parent


class Census(unittest.TestCase):
    def test_a_file_without_a_census_is_a_fixed_refusal(self):
        with tempfile.TemporaryDirectory() as temporary:
            source = Path(temporary)
            (source / "global-switcher.lua").write_bytes(b"")
            (source / "test_probe_owner.lua").write_bytes(b"return 1\n")
            errors = io.StringIO()
            with contextlib.redirect_stderr(errors):
                status = run_owner_controls.main(
                    ["--lua", "lua", "--source-directory", str(source)]
                )
        self.assertEqual(status, 1)
        self.assertIn("refused", errors.getvalue())

    def test_help_says_what_the_interpreter_option_takes(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), self.assertRaises(SystemExit):
            run_owner_controls.main(["--help"])
        self.assertIn("Literal Lua interpreter executable", " ".join(output.getvalue().split()))


if __name__ == "__main__":
    unittest.main()
