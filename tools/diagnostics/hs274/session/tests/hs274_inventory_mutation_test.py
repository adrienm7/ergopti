"""Pin each refusal and bound of the native key inventory reader."""

import json
import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from hs274_inventory import MARKER, read_inventories


def row(**changes):
    value = {
        "version": 2,
        "device": "5",
        "coverage": "fixture_only",
        "capacity": 2,
        "enumerated": True,
        "exhausted": False,
        "elements": [1],
        "readable": True,
    }
    value.update(changes)
    return value


def lines(*rows):
    return "".join(MARKER + json.dumps(item) + "\n" for item in rows)


class InventoryMutationTests(unittest.TestCase):
    def assert_rejected(self, output, message, device=5):
        with self.assertRaisesRegex(ValueError, "^" + message + "$"):
            read_inventories(output, device)

    def test_marker_is_literal_and_foreign_lines_are_ignored(self):
        self.assertEqual(MARKER, "HS274_KEY_INVENTORY ")
        other = row(device="6", readable=False)
        self.assertEqual(read_inventories("noise\n" + lines(other, row()), 5), [other, row()])
        self.assert_rejected("noise\n", "Controlled fixture key inventory was not readable")

    def test_bounds_are_inclusive(self):
        for item in (
            row(capacity=1),
            row(elements=[1, 2]),
            row(capacity=(1 << 32) - 1),
            row(device="1"),
        ):
            with self.subTest(item):
                device = int(item["device"])
                self.assertEqual(read_inventories(lines(item), device), [item])

    def test_expected_device(self):
        with self.assertRaisesRegex(
            ValueError, "^Invalid capture integer: expected fixture device$"
        ):
            read_inventories(lines(row()), 0)

    def test_envelope(self):
        self.assert_rejected(MARKER + json.dumps(row()), "Incomplete native key inventory")
        missing = row()
        del missing["readable"]
        for item in (missing, row(extra=1), [1], sorted(row())):
            with self.subTest(item):
                self.assert_rejected(lines(item), "Invalid native key inventory envelope")
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            read_inventories(MARKER + '{"version":2,"version":2}\n', 5)

    def test_version_coverage_flags_and_bound(self):
        for item in (row(version=2.0), row(version=3), row(coverage="full")):
            with self.subTest(item):
                self.assert_rejected(lines(item), "Unsupported native key inventory")
        for field in ("enumerated", "exhausted", "readable"):
            with self.subTest(field):
                self.assert_rejected(lines(row(**{field: 1})), "Invalid native key inventory flags")
        for item in (row(elements=[1, 2, 3]), row(elements="ab")):
            with self.subTest(item):
                self.assert_rejected(lines(item), "Invalid native key inventory bound")
        for capacity in (0, 1 << 32):
            with self.subTest(capacity):
                self.assert_rejected(
                    lines(row(capacity=capacity, elements=[])),
                    "Invalid capture integer: native inventory capacity",
                )
        with self.assertRaisesRegex(ValueError, "decimal"):
            read_inventories(lines(row(device="0")), 5)

    def test_contradictions(self):
        for changes in ({"enumerated": False}, {"exhausted": True}, {"elements": []}):
            with self.subTest(changes):
                self.assert_rejected(lines(row(**changes)), "Contradictory native key inventory")

    def test_every_fixture_observation_must_be_readable(self):
        unreadable = row(readable=False, enumerated=False, elements=[])
        self.assert_rejected(
            lines(row(), unreadable), "Controlled fixture key inventory was not readable"
        )


if __name__ == "__main__":
    unittest.main()
