#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_metrics_apps_page_receipt_mutation_test.py
"""Name every refused observation of the metrics page receipt."""

import json
import unittest

import macos_metrics_apps_page_test as model

probe = model.probe
CENSUS = "native page step census differs"
RESULT = "native step JSON result missing or oversized"


class Receipt(unittest.TestCase):
    def refused(self, message, value, architecture="arm64"):
        with self.assertRaises(ValueError) as caught:
            probe.validate(value, 711, "1.1.1", "owned-nonce", "a" * 40, architecture, "b" * 64)
        self.assertEqual(str(caught.exception), message)

    def value(self, **changes):
        return {**model.wire_example(model.schema_example()), **changes}

    def test_status_and_shape_are_named(self):
        for value in ([], self.value(status="bad")):
            self.refused("native page failed: " + str(value), value)
        mips = self.value(arch="mips")
        self.refused("unsupported native page architecture", mips, "mips")
        self.refused("native page receipt schema differs", self.value(extra=1))
        self.refused(
            "native page identity or observation differs: phase", self.value(phase="partial")
        )

    def steps(self, change):
        value = self.value()
        change(value["steps"])
        return value

    def test_the_step_census_is_closed(self):
        for value in (
            self.value(steps=[]),
            self.steps(lambda s: s.update(skipped="{}")),
            self.steps(lambda s: s.pop("stale")),
        ):
            self.refused(CENSUS, value)

    def test_a_step_is_a_bounded_json_string(self):
        def padded(length):
            return self.steps(lambda s: s.update(initial=s["initial"].ljust(length)))

        probe.validate(padded(8192), 711, "1.1.1", "owned-nonce", "a" * 40, "arm64", "b" * 64)
        self.refused(RESULT, padded(8193))
        self.refused(RESULT, self.steps(lambda s: s.update(initial=7)))
        self.refused(
            "native page publication, categories or stale result differs",
            self.steps(lambda s: s.update(initial=json.dumps({"applied": True}))),
        )

    def cleanup(self, **changes):
        value = self.value()
        value["cleanup"].update(changes)
        return value

    def test_cleanup_facts_are_exact(self):
        self.refused("native cleanup facts missing", self.value(cleanup=[]))
        for baseline in (-1, True, "0", None):
            self.refused(
                "native timer baseline unavailable",
                self.cleanup(product_timer_baseline=baseline, product_timer_final=baseline),
            )
        self.refused("native page retains cleanup debt", self.cleanup(probe_timers_final=1))


if __name__ == "__main__":
    unittest.main()
