#!/usr/bin/env python3
# tools/dev/tests/field_report_tidy_mutation_test.py
"""Mutation-killing tests for field-report-tidy.py on a synthetic report folder."""

from __future__ import annotations

import contextlib
import io
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, load_script, run_script

SCRIPT = DEV / "field-report/field-report-tidy.py"
MODULE = load_script(SCRIPT, "field_report_tidy_m")

# The reading order the README lists, spelled here independently of MAIN_FILES.
MAIN_ORDER = [
    ("analysis.md", "What to fix first, check verdicts, errors and warnings: start here."),
    (
        "timeline.txt",
        "Every step with its start and duration, the slowest and over-budget ones first.",
    ),
    ("todo_summary.md", "One verdict per TODO point to confirm on this OS."),
    ("steps.txt", "Every collector step with its exit status."),
    (
        "env.json",
        "The machine: Ergopti instances per phase, other remappers, permissions, devices, idle CPU.",
    ),
    ("field_run.txt", "The field run's terminal output, one verdict per step."),
    ("not_automated.txt", "What the run cannot automate, and why."),
    ("analysis_console.txt", "The analysis's console output."),
    ("analysis.json", "analysis.md as data (the next report compares against it)."),
    ("todo_summary.json", "todo_summary.md as data."),
    ("todo_summary.txt", "todo_summary.md as the terminal printed it."),
    ("timeline.json", "timeline.txt as data."),
    ("step_times.tsv", "The raw step timings (epoch seconds) the timeline is built from."),
    ("facts_console.txt", "The facts builder's console output."),
]


class TidyTests(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name) / "macos-synthetic"
        self.folder.mkdir()

    def files(self):
        return sorted(
            p.relative_to(self.folder).as_posix() for p in self.folder.rglob("*") if p.is_file()
        )

    def test_each_root_file_goes_to_its_subfolder(self) -> None:
        for name in ("analysis.md", "a.log", "digest_x.txt", "crash_y.txt", "other.txt", "log.txt"):
            (self.folder / name).write_text(name)
        (self.folder / "field_run").mkdir()
        (self.folder / "field_run" / "01_a.json").write_text("{}")
        MODULE.tidy(self.folder)
        self.assertEqual(
            self.files(),
            [
                "0_main/README.md",
                "0_main/analysis.md",
                "1_logs/a.log",
                "2_digests/crash_y.txt",
                "2_digests/digest_x.txt",
                "3_system/log.txt",
                "3_system/other.txt",
                "field_run/01_a.json",
            ],
        )

    def test_the_readme_lists_the_present_files_in_reading_order(self) -> None:
        for name, _ in reversed(MAIN_ORDER):
            (self.folder / name).write_text("x")
        MODULE.tidy(self.folder)
        expected = "\n".join(
            ["# Field report macos-synthetic", "", "## Read first (0_main)", ""]
            + [f"- [{name}]({name}): {role}" for name, role in MAIN_ORDER]
            + [
                "",
                "## Folders",
                "",
                "- `../1_logs/`: the scrubbed driver logs.",
                "- `../2_digests/`: grep digests over those logs and crash summaries.",
                "- `../3_system/`: every other step output (system, toolchain, Karabiner, runtime).",
                "- `../field_run/`: the app's own results per step (field_run_attempt_N: runs a reload cut short).",
                "",
            ]
        )
        self.assertEqual((self.folder / "0_main" / "README.md").read_bytes(), expected.encode())

    def test_the_readme_is_lf_on_a_crlf_platform(self) -> None:
        real = Path.write_text

        def windows(path, data, encoding=None, errors=None, newline=None):
            if newline is None:
                data = data.replace("\n", "\r\n")
            return real(path, data, encoding=encoding, errors=errors, newline="")

        (self.folder / "0_main").mkdir()
        with mock.patch.object(Path, "write_text", windows):
            MODULE.write_readme(self.folder)
        self.assertNotIn(b"\r", (self.folder / "0_main" / "README.md").read_bytes())

    def test_an_empty_report_still_gets_its_index_twice(self) -> None:
        MODULE.tidy(self.folder)
        MODULE.tidy(self.folder)
        self.assertEqual(self.files(), ["0_main/README.md"])

    def test_an_existing_target_keeps_both_files_and_says_so(self) -> None:
        (self.folder / "1_logs").mkdir()
        (self.folder / "1_logs" / "a.log").write_text("old")
        (self.folder / "a.log").write_text("new")
        (self.folder / "b.log").write_text("b")
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            MODULE.tidy(self.folder)
        self.assertEqual((self.folder / "a.log").read_text(), "new")
        self.assertEqual((self.folder / "1_logs" / "a.log").read_text(), "old")
        self.assertEqual((self.folder / "1_logs" / "b.log").read_text(), "b")
        self.assertEqual(
            err.getvalue(),
            f"[field-report-tidy] kept a.log: {self.folder / '1_logs' / 'a.log'} already exists\n",
        )

    def test_main_checks_its_argument(self) -> None:
        usage = "usage: field-report-tidy.py <report folder>\n"
        for argv in (["t"], ["t", str(self.folder), "x"], ["t", str(self.folder / "absent")]):
            err = io.StringIO()
            with contextlib.redirect_stderr(err):
                self.assertEqual(MODULE.main(argv), 2)
            self.assertEqual(err.getvalue(), usage)
        (self.folder / "x.txt").write_text("x")
        self.assertEqual(MODULE.main(["t", str(self.folder)]), 0)
        self.assertEqual(self.files(), ["0_main/README.md", "3_system/x.txt"])

    def test_run_as_a_script_it_exits_with_the_status_of_main(self) -> None:
        self.assertEqual(run_script(SCRIPT)[0], 2)


if __name__ == "__main__":
    unittest.main()
