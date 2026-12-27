#!/usr/bin/env python3
# tools/dev/field-report/field_log_analyse_cases_test.py
"""What a whole analyzer run writes for a synthetic report folder."""

from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().with_name("field-log-analyse.py")
sys.path.insert(0, str(SCRIPT.parents[2] / "lib" / "_generated"))

from repo_paths import repo_root  # noqa: E402  (the generated projection)

NO_RECORD = "No log record was read: the errors, warnings and measures of this run are unknown."
NOTHING = "Nothing to fix: no crash, no error, no warning, no measure over its budget."


def load_analyzer():
    """Imports the script as a module, for what a caller reads from it."""
    spec = importlib.util.spec_from_file_location("field_log_analyse_cases_m", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class RunCase(unittest.TestCase):
    """Runs the script on a report folder of its own."""

    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.out = self.root / "linux-2026-01-02_000000"
        self.out.mkdir()

    def log(self, name, *lines, raw=None):
        path = self.out / name
        path.write_bytes(raw if raw is not None else ("\n".join(lines) + "\n").encode("utf-8"))
        return path

    def run_script(self, *arguments, stdin=b"", repo=None):
        """Runs the script and returns (exit status, stdout, stderr)."""
        out, err = io.StringIO(), io.StringIO()
        argv = [str(SCRIPT), "--repo", str(repo or repo_root()), *map(str, arguments)]
        with (
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(sys, "stdin", io.TextIOWrapper(io.BytesIO(stdin))),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            try:
                runpy.run_path(str(SCRIPT), run_name="__main__")
            except SystemExit as exit_:
                return exit_.code, out.getvalue(), err.getvalue()
        raise AssertionError("the script did not exit")

    def analyse(self, *logs, repo=None):
        """Returns (console output, analysis.md, analysis.json)."""
        code, out, err = self.run_script("--out", self.out, *logs, repo=repo)
        self.assertEqual((code, err), (0, ""))
        return (
            out,
            (self.out / "analysis.md").read_text(encoding="utf-8"),
            json.loads((self.out / "analysis.json").read_text(encoding="utf-8")),
        )


class NoRecordTests(RunCase):
    def check_unknown(self, *logs) -> None:
        console, markdown, document = self.analyse(*logs)
        self.assertEqual(document["records"], 0)
        self.assertIn(NO_RECORD, markdown.split("\n"))
        self.assertNotIn(NOTHING, markdown)
        self.assertIn("[field-report] !! " + NO_RECORD, console.split("\n"))

    def test_a_run_without_log_is_not_a_clean_run(self) -> None:
        self.check_unknown()

    def test_a_foreign_log_is_not_a_clean_run(self) -> None:
        self.check_unknown(self.log("a.log", "Jan 2 00:00:00 host kernel: oops", "ERROR boom"))

    def test_an_empty_log_is_not_a_clean_run(self) -> None:
        self.check_unknown(self.log("a.log", raw=b""))

    def test_a_clean_log_has_nothing_to_fix(self) -> None:
        log = self.log("a.log", "2026-01-02 00:00:00:000 [INFO] [m] fine")
        console, markdown, _document = self.analyse(log)
        self.assertIn(NOTHING, markdown.split("\n"))
        self.assertNotIn(NO_RECORD, markdown + console)


class CommandLineTests(RunCase):
    def test_a_report_folder_is_required(self) -> None:
        code, out, err = self.run_script()
        self.assertEqual((code, out), (2, ""))
        self.assertIn("--out is required unless --explain or --describe is given", err)

    def test_a_log_outside_the_report_is_refused_and_nothing_written(self) -> None:
        raw = self.root / "raw.log"
        raw.write_text("typed text\n", encoding="utf-8")
        code, out, _err = self.run_script("--out", self.out, raw)
        self.assertIn("is not a copy inside the report folder", code)
        self.assertEqual((out, list(self.out.iterdir())), ("", []))

    def test_describe_lists_the_budgets_the_code_declares(self) -> None:
        code, out, _err = self.run_script("--describe")
        described = json.loads(out)
        self.assertEqual(code, 0)
        self.assertEqual(described["patterns"], len(load_analyzer().PATTERNS))
        self.assertIn("event_tap_disabled", described["lifecycle"])
        self.assertIn("boot.total", described["budgets"])
        self.assertTrue(described["segments"])
        self.assertEqual(described["sources"], sorted(set(described["sources"])))

    def test_explain_reads_one_record_per_line(self) -> None:
        stdin = ("2026-01-02 00:00:00 [INFO] [m] Boot complete in 5 ms\r\n\nfree text\n").encode(
            "utf-8"
        )
        code, out, _err = self.run_script("--explain", stdin=stdin)
        first, second = (json.loads(line) for line in out.splitlines())
        self.assertEqual((code, second), (0, {"kind": "continuation"}))
        self.assertEqual(first["body"], "Boot complete in 5 ms")
        self.assertEqual((first["repeat"], first["field_check"]), (0, None))
        measure = first["measures"][0]
        self.assertEqual(
            (measure["metric"], measure["value"], measure["budget"]), ("boot.total", 5.0, None)
        )
        self.assertIsInstance(measure["declared"], float)


if __name__ == "__main__":
    unittest.main()
