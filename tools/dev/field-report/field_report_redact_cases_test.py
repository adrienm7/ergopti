#!/usr/bin/env python3
# tools/dev/field-report/field_report_redact_cases_test.py
"""What field-report-redact.py must never let through, on made-up identities."""

from __future__ import annotations

import contextlib
import io
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))

from script_loading_mutation_test import DEV, load_script  # noqa: E402

SCRIPT = DEV / "field-report/field-report-redact.py"
MODULE = load_script(SCRIPT, "field_report_redact_cases_m")

IDENTITY = {
    "homes": {"/home/zelda.quux"},
    "logins": {"zelda.quux"},
    "domains": {"acmeworks"},
    "hosts": {"zeldabox"},
    "names": {"Zelda Quux"},
    "serials": {"SN4411XYZ"},
}
PAIRS = MODULE.replacements(IDENTITY)
# Made up: locally administered, so no vendor owns it.
MAC = "02:11:22:33:44:55"


class FolderCase(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.folder = self.root / "report"
        self.folder.mkdir()

    def redact(self):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            remaining = MODULE.redact_folder(self.folder, PAIRS)
        return remaining, err.getvalue()

    def names(self):
        return sorted(p.relative_to(self.folder).as_posix() for p in self.folder.rglob("*"))


class LinkTests(FolderCase):
    """A link is committed as its target path, and writing through it leaves the report."""

    def test_a_link_to_an_outside_file_is_withheld_and_the_file_untouched(self) -> None:
        outside = self.root / "outside.txt"
        outside.write_bytes(b"owner zelda.quux\n")
        os.symlink(outside, self.folder / "linked.txt")
        remaining, err = self.redact()
        self.assertEqual(remaining, [])
        self.assertEqual(outside.read_bytes(), b"owner zelda.quux\n")
        self.assertEqual(self.names(), [])
        self.assertEqual(err, "[field-report-redact] withheld linked.txt: a link, not a report.\n")

    def test_a_link_to_a_folder_or_to_nothing_is_withheld(self) -> None:
        (self.root / "zelda.quux").mkdir()
        (self.root / "zelda.quux" / "kept.txt").write_bytes(b"zelda.quux")
        os.symlink(self.root / "zelda.quux", self.folder / "folder")
        os.symlink(self.root / "zelda.quux" / "gone", self.folder / "broken")
        self.assertEqual(self.redact()[0], [])
        self.assertEqual(self.names(), [])
        self.assertEqual((self.root / "zelda.quux" / "kept.txt").read_bytes(), b"zelda.quux")


class WideTextTests(FolderCase):
    """UTF-16 files, as Windows tools export them."""

    def withheld(self, data: bytes) -> None:
        (self.folder / "export.reg").write_bytes(data)
        remaining, err = self.redact()
        self.assertEqual(remaining, [])
        self.assertEqual(self.names(), [], data)
        self.assertIn("withheld export.reg", err)

    def kept(self, data: bytes) -> None:
        (self.folder / "export.reg").write_bytes(data)
        self.assertEqual(self.redact(), ([], ""))
        self.assertEqual((self.folder / "export.reg").read_bytes(), data)

    def test_a_marked_file_is_held_to_every_rule(self) -> None:
        for text in (MAC, "other.person@example.org", "Serial Number: QQ12345", "zeldabox"):
            for data in (text.encode("utf-16"), b"\xfe\xff" + text.encode("utf-16-be")):
                with self.subTest(text=text, data=data[:2]):
                    self.withheld(data)

    def test_an_unmarked_file_is_held_to_every_rule(self) -> None:
        for text in ("zeldabox", MAC, "other.person@example.org"):
            with self.subTest(text=text):
                self.withheld(text.encode("utf-16-le"))

    def test_an_unmarked_string_on_an_odd_offset_is_found(self) -> None:
        self.withheld(b"\xff" + "zeldabox".encode("utf-16-le"))

    def test_a_string_at_the_start_of_binary_data_is_found(self) -> None:
        self.withheld(b"zeldabox\xff")
        self.withheld("zeldabox".encode("utf-16-le") + b"\xff\xff")

    def test_clean_wide_files_and_nul_padding_stay(self) -> None:
        self.kept("nothing here".encode("utf-16"))
        self.kept("nothing here".encode("utf-16-le"))
        self.kept(b"boot\x00\x00\x00done\n")

    def test_a_padded_log_is_still_rewritten(self) -> None:
        (self.folder / "a.log").write_bytes(b"by zelda.quux\x00\x00\n")
        self.assertEqual(self.redact(), ([], ""))
        self.assertEqual((self.folder / "a.log").read_bytes(), b"by <user>\x00\x00\n")


class StagedGateTests(unittest.TestCase):
    """The pre-commit gate on a real index."""

    def staged(self, data: bytes):
        with tempfile.TemporaryDirectory() as temporary:
            (Path(temporary) / "notes.txt").write_bytes(data)
            environment = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
            for command in (["git", "init", "-q"], ["git", "add", "notes.txt"]):
                subprocess.run(command, cwd=temporary, env=environment, check=True)
            saved = dict(os.environ)
            os.environ.clear()
            os.environ.update(environment)
            try:
                with contextlib.chdir(temporary):
                    return MODULE.staged_leaks(PAIRS)
            finally:
                os.environ.clear()
                os.environ.update(saved)

    def test_a_line_after_a_bare_carriage_return_is_read(self) -> None:
        for separator in (b"\r", b"\x0c", "\u2028".encode()):
            with self.subTest(separator=separator):
                found = self.staged(b"progress 1%" + separator + b"on zeldabox\n")
                self.assertEqual(found, [("notes.txt", "zeldabox")])

    def test_an_added_line_that_looks_like_a_header_is_read(self) -> None:
        found = self.staged(b"++ zeldabox\nthen acmeworks\n")
        self.assertEqual(found, [("notes.txt", "zeldabox"), ("notes.txt", "acmeworks")])
        self.assertEqual(self.staged(b"ok\n++ zeldabox\n"), [("notes.txt", "zeldabox")])


if __name__ == "__main__":
    unittest.main()
