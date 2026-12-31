#!/usr/bin/env python3
# tools/diagnostics/macos/hammerspoon/tests/hs_karabiner_config_summary_mutation_test.py
"""Refuse a Karabiner summary carrying a field its contract does not name."""

import unittest

from hs_karabiner_config_probe_receipt_mutation_test import judge, probe, receipt


class SummaryInventory(unittest.TestCase):
    def test_an_unknown_field_is_refused(self):
        summary = {**judge(receipt()), "preference_restored": True}
        probe.validate_summary(dict(summary))
        with self.assertRaisesRegex(ValueError, "^Malformed native Karabiner summary$"):
            probe.validate_summary({**summary, "unknown": True})


if __name__ == "__main__":
    unittest.main()
