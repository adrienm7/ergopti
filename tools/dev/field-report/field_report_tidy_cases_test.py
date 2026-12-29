#!/usr/bin/env python3
# tools/dev/field-report/field_report_tidy_cases_test.py
"""The index field-report-tidy.py writes for a partial report."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))

from script_loading_mutation_test import DEV, load_script  # noqa: E402

SCRIPT = DEV / "field-report/field-report-tidy.py"
MODULE = load_script(SCRIPT, "field_report_tidy_cases_m")


class IndexTests(unittest.TestCase):
    def test_only_the_files_present_are_listed(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "steps.txt").write_text("x")
            MODULE.tidy(folder)
            index = (folder / "0_main" / "README.md").read_text(encoding="utf-8")
        listed = [line for line in index.splitlines() if line.startswith("- [")]
        self.assertEqual(
            listed, ["- [steps.txt](steps.txt): Every collector step with its exit status."]
        )


if __name__ == "__main__":
    unittest.main()
