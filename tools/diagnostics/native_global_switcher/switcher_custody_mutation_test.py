#!/usr/bin/env python3
# tools/diagnostics/native_global_switcher/switcher_custody_mutation_test.py
"""Keep the persistent scope's token short-lived and its report inventory exact."""

import json
import sys
import unittest

from switcher_scope_support import Scope, subject

REPORT_KEYS = {
    "coverage",
    "native_switcher_qualified",
    "scratch_preserved",
    "native_child_capabilities",
    "source_pins_before",
    "official_runtime_asset",
    "source_pins_before_payload",
    "source_pins_after_match",
    "native_receipt",
    "controller_alive",
    "status",
}


class Custody(Scope):
    def test_the_token_is_dropped_before_any_native_child_starts(self):
        held = []

        def build(arguments, group):
            frame = sys._getframe()
            while frame.f_code is not subject.main.__code__:
                frame = frame.f_back
            held.extend(name for name, value in frame.f_locals.items() if value == "tok")
            Scope.build(self, arguments, group)

        self.build = build
        self.main()
        self.assertTrue(self.owner.commands)
        self.assertEqual(held, [])

    def test_the_report_carries_only_its_named_fields(self):
        self.main()
        report = json.loads((self.scratch / "report.json").read_text(encoding="utf-8"))
        self.assertEqual(set(report) - REPORT_KEYS, set())


if __name__ == "__main__":
    unittest.main()
