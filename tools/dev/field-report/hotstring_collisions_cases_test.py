#!/usr/bin/env python3
# tools/dev/field-report/hotstring_collisions_cases_test.py
"""A collision listing that cannot read its inputs fails instead of saying none."""

from __future__ import annotations

import contextlib
import io
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().with_name("hotstring-collisions.py")


class CollisionCase(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.bundled = self.root / "catalogue"
        self.bundled.mkdir()
        self.personal = self.root / "personal_hotstrings.toml"

    def run_script(self, *arguments):
        """Runs the script and returns (exit status, stdout, stderr)."""
        out, err = io.StringIO(), io.StringIO()
        argv = [str(SCRIPT), *map(str, arguments)]
        with (
            mock.patch.object(sys, "argv", argv),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
            self.assertRaises(SystemExit) as raised,
        ):
            runpy.run_path(str(SCRIPT), run_name="__main__")
        return raised.exception.code, out.getvalue(), err.getvalue()

    def add_bundled(self, text='[[s]]\n"abc" = { output = "public" }\n'):
        (self.bundled / "b.toml").write_text(text, encoding="utf-8")


class BundledFolderTests(CollisionCase):
    def check_refused(self, folder) -> None:
        self.personal.write_text('[[mine]]\n"abc" = { output = "x" }\n', encoding="utf-8")
        code, out, err = self.run_script(self.personal, folder)
        self.assertEqual((code, out), (1, ""))
        self.assertEqual(err, f"no bundled hotstring in {folder.name}: nothing was compared\n")

    def test_a_missing_folder_is_not_a_folder_without_collision(self) -> None:
        self.check_refused(self.root / "moved")

    def test_a_folder_without_entry_is_refused(self) -> None:
        self.add_bundled('[_meta]\ncolor = "#000000"\n')
        self.check_refused(self.bundled)

    def test_one_bundled_entry_is_enough_to_compare(self) -> None:
        self.add_bundled()
        self.personal.write_text('[[mine]]\n"zzz" = { output = "x" }\n', encoding="utf-8")
        code, out, err = self.run_script(self.personal, self.bundled)
        self.assertEqual((code, err), (0, ""))
        self.assertEqual(out, "0 personal trigger(s) shared with a bundled one\n")


class UnreadablePersonalFileTests(CollisionCase):
    def check_refused(self, content: bytes) -> None:
        self.add_bundled()
        self.personal.write_bytes(content)
        code, out, err = self.run_script(self.personal, self.bundled)
        self.assertEqual((code, out), (1, ""))
        self.assertEqual(err, "personal_hotstrings.toml is not valid TOML: nothing was compared\n")

    def test_a_broken_file_never_names_the_users_own_words(self) -> None:
        # The parser's own message quotes the table declared twice.
        self.check_refused(b'[zorglub]\n"a" = 1\n[zorglub]\n')

    def test_a_truncated_file_is_refused(self) -> None:
        self.check_refused(b'[[mine]]\n"abc" = { output = "x')

    def test_a_file_that_is_not_utf8_is_refused(self) -> None:
        self.check_refused(b'[[mine]]\n"\xff" = { output = "x" }\n')


if __name__ == "__main__":
    unittest.main()
