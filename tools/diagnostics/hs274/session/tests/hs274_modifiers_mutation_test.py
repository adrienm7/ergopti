"""Pin each operand of the modifier stimulus, output, capture and drain checks."""

import json
import unittest
from unittest.mock import patch

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import hs274_modifiers as modifiers
from hs274_modifiers import transitions, validate_modifier_capture, validate_modifier_output

PAIRS = (
    (59, 1 << 18),
    (56, 1 << 17),
    (58, 1 << 19),
    (55, 1 << 20),
    (62, 1 << 18),
    (60, 1 << 17),
    (61, 1 << 19),
    (54, 1 << 20),
)
SHIFT = 1 << 17


def event(kind, keycode, flags=0):
    return {"type": kind, "keycode": keycode, "flags": flags}


def native(mode="plain"):
    events = [event(12, code, flags) for code, mask in PAIRS for flags in (mask, 0)]
    if mode == "combinations":
        events += [
            event(12, 56, SHIFT),
            event(10, 49, SHIFT),
            event(11, 49, SHIFT),
            event(12, 56),
        ] * 2
    if mode == "overlap":
        events += [
            event(12, 56, SHIFT),
            event(12, 60, SHIFT),
            event(12, 56, SHIFT),
            event(12, 60),
        ]
    events += [event(10, 49), event(11, 49), event(10, 49), event(11, 49)]
    reports = {"plain": 20, "overlap": 26, "combinations": 28}[mode]
    return {
        "events": events,
        "reports_queued": reports,
        "modifier_pairs_observed": True,
        "overlap_observed": True,
        "combinations_observed": True,
    }


OPTIONS = {"plain": {}, "overlap": {"overlap": True}, "combinations": {"combinations": True}}


class OutputMutationTests(unittest.TestCase):
    def assert_rejected(self, value, message, mode="plain", **options):
        with self.assertRaisesRegex(ValueError, "^" + message + "$"):
            validate_modifier_output(value, **(options or OPTIONS[mode]))

    def test_every_mode_accepts_its_stimulus(self):
        for mode, options in OPTIONS.items():
            with self.subTest(mode):
                self.assertIsNone(validate_modifier_output(native(mode), **options))

    def test_transitions(self):
        self.assertEqual(len(transitions()), 16)
        self.assertEqual(transitions()[:2], [(224, 1), (224, 0)])
        with self.assertRaisesRegex(ValueError, "^Combination and overlap fixtures are distinct$"):
            transitions(overlap=True, combinations=True)

    def test_stimulus(self):
        message = "Native modifier stimulus did not complete all reports"
        for mode in OPTIONS:
            for changes in ({"modifier_pairs_observed": 1}, {"reports_queued": 21}):
                with self.subTest(mode=mode, changes=changes):
                    self.assert_rejected(dict(native(mode), **changes), message, mode)

    def test_event_count(self):
        for mode in OPTIONS:
            value = native(mode)
            value["events"].append(event(10, 49))
            with self.subTest(mode):
                self.assert_rejected(value, "Native modifier output is incomplete", mode)

    def mutate(self, mode, index, **changes):
        value = native(mode)
        value["events"][index] = dict(value["events"][index], **changes)
        return value

    def test_side_edges_check_type_keycode_and_flag(self):
        for changes in ({"type": 10}, {"keycode": 56}, {"flags": 0}):
            with self.subTest(changes):
                self.assert_rejected(
                    self.mutate("plain", 0, **changes),
                    "Native modifier output changed side or edge",
                )
        self.assert_rejected(
            self.mutate("plain", 0, flags=None),
            "Invalid capture integer: native modifier flags",
        )

    def test_combination_events(self):
        for index in (16, 23):
            for changes in ({"type": 13}, {"keycode": 1}):
                with self.subTest(index=index, changes=changes):
                    self.assert_rejected(
                        self.mutate("combinations", index, **changes),
                        "Native key combination lost its key or Shift state",
                        "combinations",
                    )
        self.assert_rejected(
            self.mutate("combinations", 17, flags=-1),
            "Invalid capture integer: native combination flags",
            "combinations",
        )
        message = "Native key combinations were not observed"
        self.assert_rejected(
            dict(native("combinations"), combinations_observed=1), message, "combinations"
        )
        # Overlap and combinations share no fixture, whatever the event count.
        both = native("combinations")
        self.assert_rejected(both, message, overlap=True, combinations=True)

    def test_overlap_events(self):
        for index in (16, 19):
            for changes in ({"type": 10}, {"keycode": 1}):
                with self.subTest(index=index, changes=changes):
                    self.assert_rejected(
                        self.mutate("overlap", index, **changes),
                        "Native overlapping Shift lost its remaining side",
                        "overlap",
                    )
        self.assert_rejected(
            self.mutate("overlap", 16, flags=True),
            "Invalid capture integer: native overlapping flags",
            "overlap",
        )
        self.assert_rejected(
            dict(native("overlap"), overlap_observed=1),
            "Native overlapping modifier reports were not observed",
            "overlap",
        )


def key(sequence, usage, value, **changes):
    row = {
        "sequence": sequence,
        "device": 3,
        "timestamp": sequence,
        "value": value,
        "page": 7,
        "usage": usage,
        "has_page": True,
        "has_usage": True,
    }
    row.update(changes)
    return row


def rows(edges):
    return [key(sequence, usage, value) for sequence, (usage, value) in enumerate(edges, 1)]


class CaptureMutationTests(unittest.TestCase):
    def test_anonymous_usage_is_not_credited(self):
        records = rows(transitions() + [(41, 1), (41, 0), (44, 1), (44, 0)])
        records[0]["has_usage"] = False
        output = "HS274_RAW_CAPTURE " + json.dumps(
            {
                "coverage": "fixture_only",
                "records": records,
                "seen": len(records),
                "overflow": 0,
                "contention": 0,
            }
        )
        with self.assertRaisesRegex(ValueError, r"transitions: \[\(None, 1\)"):
            validate_modifier_capture(output + "\n", 3)


class DrainMutationTests(unittest.TestCase):
    """The independent tail verifier is replaced to observe what it receives."""

    def drain(self, records):
        self.tails = []

        def complete(stream):
            self.tails.append(stream["records"])
            return "tail"

        with (
            patch.object(modifiers, "fixture_drain", return_value=complete),
            patch.object(modifiers, "fixture_records", lambda records, device: records),
        ):
            return modifiers.modifier_drain(3)({"records": records})

    def stream(self, *tail):
        return rows(transitions() + list(tail))

    def test_prefix_is_incomplete_until_a_trailing_edge(self):
        complete = self.stream()
        self.assertIs(self.drain(complete), False)
        self.assertIs(self.drain(complete[:3]), False)
        broken = [dict(row) for row in complete[:3]]
        broken[2]["value"] = 0
        with self.assertRaisesRegex(
            ValueError, "^Modifier drain prefix lost or duplicated a physical edge$"
        ):
            self.drain(broken)

    def test_tail_keeps_two_auxiliary_rows_and_renumbers(self):
        records = self.stream()
        records += [key(17, -1, 0), key(18, -1, 0), key(19, 41, 1)]
        self.assertEqual(self.drain(records), "tail")
        self.assertEqual(
            self.tails[0],
            [dict(row, sequence=number) for number, row in enumerate(records[16:], 1)],
        )

    def test_missing_trailing_escape(self):
        message = "^Modifier drain is missing the trailing Escape pair$"
        for first in ((41, 0), (44, 1)):
            with self.subTest(first), self.assertRaisesRegex(ValueError, message):
                self.drain(self.stream(first))

    def test_rows_outside_keyboard_usages_are_not_edges(self):
        for extra in (
            {"has_page": False},
            {"has_usage": False},
            {"page": 12},
            {"usage": 3},
            {"usage": 256},
        ):
            records = self.stream() + [dict(key(17, 41, 1), **extra)]
            with self.subTest(extra):
                self.assertIs(self.drain(records), False)
        for usage in (4, 255):
            with self.subTest(usage), self.assertRaisesRegex(ValueError, "Escape pair"):
                self.drain(self.stream((usage, 1)))

    def test_escape_needs_two_preceding_rows(self):
        # A two-edge stimulus puts the Escape row at index 2, the first legal place.
        with patch.object(modifiers, "transitions", lambda **options: [(225, 1), (225, 0)]):
            records = rows([(225, 1), (225, 0), (41, 1)])
            self.assertEqual(self.drain(records), "tail")
            self.assertEqual(len(self.tails[0]), 3)
        with patch.object(modifiers, "transitions", lambda **options: [(225, 1)]):
            with self.assertRaisesRegex(ValueError, "Escape pair"):
                self.drain(rows([(225, 1), (41, 1)]))


if __name__ == "__main__":
    unittest.main()
