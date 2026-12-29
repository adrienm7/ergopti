#!/usr/bin/env python3
# tools/dev/field-report/field_report_paths_cases_test.py
"""Which paths.toml folders field-report-paths.py accepts."""

from __future__ import annotations

import os
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))

from script_loading_mutation_test import DEV, load_script  # noqa: E402

SCRIPT = DEV / "field-report/field-report-paths.py"
MODULE = load_script(SCRIPT, "field_report_paths_cases_m")


class OverrideTests(unittest.TestCase):
    def test_another_users_home_is_not_expanded(self) -> None:
        def expand(value):
            return "/srv/expanded" + value[1:]

        with mock.patch.object(os.path, "expanduser", expand):
            self.assertEqual(MODULE.override({"K": "~/a"}, "K"), "/srv/expanded/a")
            with self.assertRaises(SystemExit) as caught:
                MODULE.override({"K": "~someone/a"}, "K")
        self.assertEqual(str(caught.exception), "K in paths.toml must be an absolute path.")


if __name__ == "__main__":
    unittest.main()
