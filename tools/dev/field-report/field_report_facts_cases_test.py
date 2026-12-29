#!/usr/bin/env python3
# tools/dev/field-report/field_report_facts_cases_test.py
"""Bare and unnamed rows a collector writes are still counted."""

from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().with_name("field-report-facts.py")
SPEC = importlib.util.spec_from_file_location("field_report_facts_cases_m", SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class RowTests(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name)

    def test_a_fact_with_no_field_is_read(self) -> None:
        (self.folder / "probe.txt").write_bytes(b"fact\tremapper\r\nfact\tpermission\n")
        self.assertEqual(
            MODULE.read_facts(self.folder),
            [("remapper", {}, "probe"), ("permission", {}, "probe")],
        )

    def test_a_timed_step_without_a_name_is_not_dropped(self) -> None:
        (self.folder / "step_times.tsv").write_text(
            "name\tkind\tstart\tend\tstatus\tbudget\n\tcollector\t1\t3\t0\t0\n", encoding="utf-8"
        )
        self.assertEqual(
            [(e["name"], e["duration_s"]) for e in MODULE.read_step_times(self.folder)], [("", 2.0)]
        )


if __name__ == "__main__":
    unittest.main()
