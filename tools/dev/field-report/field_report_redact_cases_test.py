#!/usr/bin/env python3
# tools/dev/field-report/field_report_redact_cases_test.py
"""What field-report-redact.py must never let through, on made-up identities."""

from __future__ import annotations

import contextlib
import io
import os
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
        os.symlink("/home/zelda.quux/gone", self.folder / "broken")
        self.assertEqual(self.redact()[0], [])
        self.assertEqual(self.names(), [])
        self.assertEqual((self.root / "zelda.quux" / "kept.txt").read_bytes(), b"zelda.quux")


if __name__ == "__main__":
    unittest.main()
