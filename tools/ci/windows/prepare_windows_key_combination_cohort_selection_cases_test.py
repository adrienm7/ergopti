# tools/ci/windows/prepare_windows_key_combination_cohort_selection_cases_test.py

"""
==============================================================================
MODULE: Cohort Source Selection Cases
DESCRIPTION:
A source the Windows bundle must not ship blocks only itself and what lies
under it, never a neighbor whose name merely starts the same way.
==============================================================================
"""

from __future__ import annotations

from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import prepare_windows_key_combination_cohort_inputs_mutation_test as base  # noqa: E402


class NotShipped(unittest.TestCase):
    def test_a_longer_name_beside_the_blocked_one_is_still_shipped(self):
        cases = base.Selection()
        manifest = cases.manifest(includes=["runtime"], not_shipped=["runtime/key"])
        result = cases.select(["runtime/keyboard"], manifest)
        self.assertEqual(result["runtime/keyboard"], ["original-bundle-runtime-source"])
        with self.assertRaisesRegex(ValueError, "^Original bundle refuses declared source$"):
            cases.select(["runtime/key/a"], manifest)


if __name__ == "__main__":
    unittest.main()
