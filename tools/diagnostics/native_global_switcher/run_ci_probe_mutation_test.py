# tools/diagnostics/native_global_switcher/run_ci_probe_mutation_test.py
"""Exact CI annotations and argument refusals; no native launch occurs."""

import contextlib
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import run_ci_probe

HERE = Path(__file__).resolve().parent
NOTICE = (
    "::notice title=Global switcher probe::Isolated native switch observed and physically "
    "retired; product/physical-key qualification remains unexecuted.\n"
)
REFUSED = (
    "::error title=Global switcher probe::Native prerequisites refused; UNQUALIFIED, never "
    "passed or skipped. No TCC grant attempted.\n"
)
FAILED = (
    "::error title=Global switcher probe::Native probe failed; preserve exact owned receipts "
    "and logs.\n"
)


class CIAnnotations(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def invoke(self, status, output):
        capture = io.StringIO()
        with patch.object(run_ci_probe.run_native_probe, "main", return_value=status):
            with contextlib.redirect_stdout(capture):
                result = run_ci_probe.main(
                    ["--source-root", str(self.root), "--output", str(output)]
                )
        return result, capture.getvalue()

    def test_each_controller_status_has_its_exact_annotation(self):
        class Status(int):
            pass

        for index, (status, expected) in enumerate(
            (
                (0, (0, NOTICE)),
                (77, (1, REFUSED)),
                (1, (1, FAILED)),
                (78, (1, FAILED)),
                (None, (1, FAILED)),
                (77.0, (1, FAILED)),
                (Status(77), (1, FAILED)),
            )
        ):
            with self.subTest(status=status):
                self.assertEqual(self.invoke(status, self.root / str(index)), expected)

    def test_missing_output_parents_are_created(self):
        output = self.root / "a" / "b"
        self.invoke(0, output)
        self.assertTrue(output.is_dir())

    def test_existing_output_is_never_reused(self):
        with self.assertRaises(FileExistsError):
            self.invoke(0, self.root)

    def test_absent_source_root_refuses_before_output(self):
        output = self.root / "out"
        with patch.object(run_ci_probe.run_native_probe, "main") as controller:
            with self.assertRaises(FileNotFoundError):
                run_ci_probe.main(["--source-root", str(self.root / "no"), "--output", str(output)])
        controller.assert_not_called()
        self.assertFalse(output.exists())

    def test_both_arguments_are_required(self):
        for arguments in (["--output", "x"], ["--source-root", str(self.root)]):
            with self.subTest(arguments=arguments):
                with contextlib.redirect_stderr(io.StringIO()):
                    with self.assertRaises(SystemExit) as code:
                        run_ci_probe.main(arguments)
                self.assertEqual(code.exception.code, 2)

    @unittest.skipIf(sys.platform == "darwin", "the script entry would start a native probe")
    def test_script_entry_exits_with_the_probe_verdict(self):
        result = subprocess.run(
            [
                sys.executable,
                str(HERE / "run_ci_probe.py"),
                "--source-root",
                str(self.root),
                "--output",
                str(self.root / "entry"),
            ],
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn(REFUSED, result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
