#!/usr/bin/env python3
# tools/dev/field-report/field_log_scrub_cases_test.py
"""Lines of field-log-scrub.py where typed text could slip past, all made up."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))

from script_loading_mutation_test import DEV, load_script  # noqa: E402

SCRIPT = DEV / "field-report/field-log-scrub.py"
MODULE = load_script(SCRIPT, "field_log_scrub_cases_m")


class UnreadableLineTests(unittest.TestCase):
    def test_a_later_pattern_does_not_keep_the_text_before_it(self) -> None:
        line = "t Hotstring 'typed secret' answered «model text»"
        self.assertEqual(MODULE.scrub_record(line, {}), ("t Hotstring '<text withheld>", True))

    def test_several_records_on_a_line_lose_everything_after_the_first_marker(self) -> None:
        line = "tail Raw (3c): one\\n2026-01-02 03:04:05 two"
        self.assertEqual(MODULE.scrub_record(line, {}), ("tail Raw (<text withheld>", True))


if __name__ == "__main__":
    unittest.main()
