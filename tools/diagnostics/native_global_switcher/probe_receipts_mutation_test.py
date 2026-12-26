# tools/diagnostics/native_global_switcher/probe_receipts_mutation_test.py
"""Boundary and type controls for switcher receipt acceptance; no native evidence."""

import unittest

from probe_receipts import qualify
from test_probe_receipts import independent_receipt


def with_samples(count):
    """Build a receipt carrying `count` released, consecutively numbered samples."""
    value = independent_receipt()
    template = value["hardware"][-1]
    value["hardware"] = [
        dict(template, request=index, session=dict(template["session"], request=index))
        for index in range(1, count + 1)
    ]
    value["hardware_sample_count"] = count
    return value


class ProbeReceiptBoundaries(unittest.TestCase):
    def refused(self, value, a=101, b=202, hs=303):
        # The exact boolean matters: callers serialize it into evidence.
        self.assertIs(qualify(value, a, b, hs), False)

    def test_non_mapping_receipts_refuse(self):
        for value in (None, [], "observed", 1):
            with self.subTest(value=value):
                self.refused(value)

    def test_status_coverage_and_foreign_pids_refuse_with_false(self):
        for key, replacement in (
            ("status", "pending"),
            ("coverage", "foreign"),
            ("before_pid", 7),
            ("hs_pid", 7),
            ("before_pid", None),
        ):
            with self.subTest(key=key, replacement=replacement):
                value = independent_receipt()
                value[key] = replacement
                self.refused(value)

    def test_fixture_and_runtime_pids_must_be_positive_and_distinct(self):
        for a, b, hs in ((0, 202, 303), (101, 0, 303), (101, 202, 0), (101, 101, 303)):
            with self.subTest(a=a, b=b, hs=hs):
                value = independent_receipt()
                value.update(before_pid=a, after_pid=b, hs_pid=hs)
                self.refused(value, a, b, hs)
        value = independent_receipt()
        value.update(before_pid=1, after_pid=2, hs_pid=1)
        self.assertIs(qualify(value, 1, 2, 1), True)

    def test_observations_must_be_a_list_of_exact_typed_mappings(self):
        base = independent_receipt()["observations"]
        for observed in (
            None,
            tuple(base),
            base[:3],
            base + base[:1],
            [None] + base[1:],
            [list(base[0])] + base[1:],
            [dict(base[0], extra=1)] + base[1:],
            [dict(base[0], tag=float(base[0]["tag"]))] + base[1:],
            [dict(base[0], key=55.0)] + base[1:],
            [dict(base[0], cmd=1)] + base[1:],
            base[:3] + [dict(base[3], cmd=0)],
        ):
            with self.subTest(observed=observed):
                value = independent_receipt()
                value["observations"] = observed
                self.refused(value)

    def test_phase_type_must_be_an_exact_string(self):
        class Text(str):
            pass

        value = independent_receipt()
        value["observations"][0]["type"] = Text("flagsChanged")
        self.refused(value)

    def test_hardware_type_and_sample_bounds(self):
        for count in (5, 64):
            with self.subTest(count=count):
                self.assertIs(qualify(with_samples(count), 101, 202, 303), True)
        for count in (4, 65):
            with self.subTest(count=count):
                self.refused(with_samples(count))
        value = independent_receipt()
        value["hardware"] = tuple(value["hardware"])
        self.refused(value)
        value = independent_receipt()
        value["hardware"] = None
        self.refused(value)
        value = independent_receipt()
        value["hardware_sample_count"] = 5.0
        self.refused(value)

    def test_each_sample_must_be_a_mapping_with_integer_version_and_request(self):
        value = independent_receipt()
        value["hardware"][0] = None
        self.refused(value)
        for key, replacement in (
            ("version", 2),
            ("version", True),
            ("version", 1.0),
            ("request", 1.0),
            ("request", True),
            ("request", 2),
            ("source", "other"),
            ("held", [1]),
            ("flags", 0.0),
            ("listen_access", 1),
        ):
            with self.subTest(key=key, replacement=replacement):
                value = independent_receipt()
                value["hardware"][0][key] = replacement
                self.refused(value)
        value = independent_receipt()
        value["hardware"][0]["session"]["version"] = 2
        self.refused(value)

    def test_sample_numbering_and_session_refusals_are_booleans(self):
        value = independent_receipt()
        value["hardware"][0]["request"] = 2
        value["hardware"][0]["session"]["request"] = 2
        self.refused(value)
        value = independent_receipt()
        value["hardware"][0]["session"] = None
        self.refused(value)
        value = independent_receipt()
        value["hardware"][0]["session"]["held"] = None
        self.refused(value)

    def test_hardware_refuses_each_owned_modifier_flag_and_tolerates_others(self):
        # Quartz masks: shift, control, option, command, function key.
        for flag in (0x20000, 0x40000, 0x80000, 0x100000, 0x800000):
            with self.subTest(flag=hex(flag)):
                value = independent_receipt()
                value["hardware"][0]["flags"] = flag
                self.refused(value)
        # Caps Lock, numeric pad, help and unrelated low bits are not held modifiers.
        for flag in (0, 1, 0x100, 0x10000, 0x200000, 0x400000, 0x1000000):
            with self.subTest(flag=hex(flag)):
                value = independent_receipt()
                value["hardware"][0]["flags"] = flag
                self.assertIs(qualify(value, 101, 202, 303), True)

    def test_terminal_session_release_mask(self):
        for flag in (0x20000, 0x40000, 0x80000, 0x100000, 0x800000):
            with self.subTest(flag=hex(flag)):
                value = independent_receipt()
                value["hardware"][-1]["session"]["flags"] = flag
                self.refused(value)
        for flag in (1, 0x10000, 0x200000, 0x400000, 0x1000000):
            with self.subTest(flag=hex(flag)):
                value = independent_receipt()
                value["hardware"][-1]["session"]["flags"] = flag
                self.assertIs(qualify(value, 101, 202, 303), True)


if __name__ == "__main__":
    unittest.main(verbosity=2)
