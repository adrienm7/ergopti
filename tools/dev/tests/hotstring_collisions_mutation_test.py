#!/usr/bin/env python3
# tools/dev/tests/hotstring_collisions_mutation_test.py
"""Mutation-killing tests for hotstring-collisions.py on synthetic TOML files."""

from __future__ import annotations

import contextlib
import io
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, load_script, run_script

SCRIPT = DEV / "field-report/hotstring-collisions.py"
MODULE = load_script(SCRIPT, "hotstring_collisions_m")

PERSONAL = """
[[mine]]
"ABC" = { output = "secret one", is_word = true, priority = 3 }
"lonely" = { output = "secret two" }
[_meta]
"abc" = { output = "x" }
"""
BUNDLED_A = """
[[first]]
"abc" = { output = "public", auto_expand = false }
"other" = "not a table"
[[_hidden]]
"abc" = { output = "hidden" }
[plain]
"abc" = { output = "not an array" }
"""
BUNDLED_B = """
[[second]]
"Abc" = { output = "public", is_case_sensitive = true, is_case_sensitive_strict = false, final_result = true }
"""


class EntriesTests(unittest.TestCase):
    def test_only_tables_of_array_sections_are_entries(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "a.toml"
            path.write_text(BUNDLED_A, encoding="utf-8")
            self.assertEqual(
                list(MODULE.entries(path)),
                [("first", "abc", {"output": "public", "auto_expand": False})],
            )

    def test_flags_keep_the_declared_order_and_omit_absent_ones(self) -> None:
        fields = {
            "priority": 1,
            "output": "no",
            "final_result": True,
            "is_case_sensitive_strict": False,
            "is_case_sensitive": True,
            "auto_expand": False,
            "is_word": True,
        }
        self.assertEqual(
            MODULE.flags(fields),
            "is_word=True auto_expand=False is_case_sensitive=True"
            " is_case_sensitive_strict=False final_result=True priority=1",
        )
        self.assertEqual(MODULE.flags({"output": "x"}), "")


class MainTests(unittest.TestCase):
    def run_main(self, personal, stdout=None):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "bundled" / "sub").mkdir(parents=True)
            (root / "bundled" / "a_file.toml").write_text(BUNDLED_A, encoding="utf-8")
            (root / "bundled" / "sub" / "b_file.toml").write_text(BUNDLED_B, encoding="utf-8")
            if personal is not None:
                (root / "personal_hotstrings.toml").write_text(personal, encoding="utf-8")
            argv = ["t", str(root / "personal_hotstrings.toml"), str(root / "bundled")]
            out = stdout or io.StringIO()
            with mock.patch.object(MODULE.sys, "argv", argv), contextlib.redirect_stdout(out):
                status = MODULE.main()
            return status, out

    def test_each_collision_is_listed_without_any_replacement(self) -> None:
        status, out = self.run_main(PERSONAL)
        self.assertEqual(status, 0)
        self.assertEqual(
            out.getvalue(),
            "'abc' personal is_word=True priority=3\n"
            "    bundled a_file.first auto_expand=False\n"
            "'Abc' personal is_word=True priority=3\n"
            "    bundled b_file.second is_case_sensitive=True is_case_sensitive_strict=False"
            " final_result=True\n"
            "2 personal trigger(s) shared with a bundled one\n",
        )
        self.assertNotIn("secret", out.getvalue())
        self.assertNotIn("lonely", out.getvalue())

    def test_a_missing_personal_file_is_named_without_its_folder(self) -> None:
        status, out = self.run_main(None)
        self.assertEqual(status, 0)
        self.assertEqual(
            out.getvalue(), "no personal hotstrings file at personal_hotstrings.toml\n"
        )

    def test_the_console_is_switched_to_utf8(self) -> None:
        raw = io.BytesIO()
        stream = io.TextIOWrapper(raw, encoding="ascii")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "b").mkdir()
            (root / "b" / "a.toml").write_text('[[s]]\n"★" = { output = "o" }\n', encoding="utf-8")
            (root / "p.toml").write_text('[[s]]\n"★" = { output = "o" }\n', encoding="utf-8")
            argv = ["t", str(root / "p.toml"), str(root / "b")]
            with mock.patch.object(MODULE.sys, "argv", argv), contextlib.redirect_stdout(stream):
                self.assertEqual(MODULE.main(), 0)
            stream.flush()
        self.assertIn("'★' personal".encode("utf-8"), raw.getvalue())

    def test_help_shows_the_first_docstring_line_and_both_arguments(self) -> None:
        out = io.StringIO()
        with mock.patch.object(MODULE.sys, "argv", ["t", "--help"]):
            with contextlib.redirect_stdout(out), self.assertRaises(SystemExit):
                MODULE.main()
        text = " ".join(out.getvalue().split())
        self.assertIn("List the personal hotstrings whose trigger is also a bundled trigger.", text)
        self.assertIn("personal personal_hotstrings.toml bundled the bundled", text)
        self.assertIn("bundled the bundled hotstrings folder options:", text)

    def test_run_as_a_script_it_exits_with_the_status_of_main(self) -> None:
        code, out, _ = run_script(SCRIPT, "/nonexistent/p.toml", "/nonexistent")
        self.assertEqual(code, 0)
        self.assertIn("no personal hotstrings file at p.toml", out)


if __name__ == "__main__":
    unittest.main()
