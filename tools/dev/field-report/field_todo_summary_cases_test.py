#!/usr/bin/env python3
# tools/dev/field-report/field_todo_summary_cases_test.py
"""Refusals and written files of field-todo-summary.py."""

from __future__ import annotations

import contextlib
import importlib.util
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().with_name("field-todo-summary.py")
sys.path.insert(0, str(SCRIPT.parents[2] / "lib" / "_generated"))

import repo_paths  # noqa: E402  (the generated projection)


def load(name):
    spec = importlib.util.spec_from_file_location(name, SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


MODULE = load("field_todo_summary_cases_m")


class SharedFolderTests(unittest.TestCase):
    def test_two_shared_folders_stop_the_run(self) -> None:
        ids = {**repo_paths.IDS, "other.shared": "x"}
        with mock.patch.object(repo_paths, "IDS", ids), self.assertRaises(SystemExit) as raised:
            load("field_todo_summary_two_shared_m")
        self.assertIn("expected one .shared path id, found [", raised.exception.code)
        self.assertIn("other.shared", raised.exception.code)


class TableTextTests(unittest.TestCase):
    def test_only_table_rows_are_compared_cell_by_cell(self) -> None:
        self.assertEqual(MODULE.normalized_table("x  |  y\n|  x  |  y |"), ["x  |  y", "x|y"])


class CommandTests(unittest.TestCase):
    def test_a_run_without_an_action_says_which_exist(self) -> None:
        err = io.StringIO()
        with contextlib.redirect_stderr(err), self.assertRaises(SystemExit) as raised:
            MODULE.main([])
        self.assertEqual(raised.exception.code, 2)
        self.assertIn("--report, --doc or --check-doc is required", err.getvalue())

    def test_the_written_summary_keeps_accents_readable(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            coverage = {"points": [{"id": "p", "title": "Fenêtre ★"}]}
            with (
                mock.patch.object(MODULE, "load", return_value=coverage),
                mock.patch.object(MODULE, "load_specs", return_value={"steps": []}),
                contextlib.redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(MODULE.main(["--report", temporary]), 0)
            written = (Path(temporary) / "todo_summary.json").read_text(encoding="utf-8")
        self.assertIn("Fenêtre ★", written)


if __name__ == "__main__":
    unittest.main()
