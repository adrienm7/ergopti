# tools/diagnostics/hs274/session/tests/hs274_modifiers_test.py
"""Reject lost physical modifier edges before native acquisition is attempted."""

import copy
from datetime import datetime, timezone
import json
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "baseline"))
from hs274_capture import MARKER

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hs274_modifiers import (
    KEYCODES,
    modifier_drain,
    validate_modifier_capture,
    validate_modifier_output,
)

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "stream"))
from hs274_stream_test import fixture
from hs274_stream import validate_stream

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "target"))


def modifier_fixture(*, overlap=False):
    """Use synthetic modifier edges and the retained native trailing pair."""
    capture, _ = fixture()
    template = capture["records"][2]
    prefix = [
        dict(template, usage=usage, has_cookie=True, cookie=usage, value=value)
        for usage in range(224, 232)
        for value in (1, 0)
    ]
    if overlap:
        prefix += [
            dict(template, usage=usage, has_cookie=True, cookie=usage, value=value)
            for usage, value in ((225, 1), (229, 1), (225, 0), (229, 0))
        ]
    capture["records"] = prefix + capture["records"]
    for sequence, row in enumerate(capture["records"], 1):
        row["sequence"] = sequence
        row["timestamp"] = sequence
    capture["seen"] = len(capture["records"])
    return capture


class ModifierTests(unittest.TestCase):
    def test_shifted_collision_requires_each_physical_edge_and_output_flag(self):
        capture = modifier_fixture()
        template = capture["records"][0]
        combinations = [(225, 1), (41, 1), (41, 0), (225, 0), (225, 1), (44, 1), (44, 0), (225, 0)]
        capture["records"][16:16] = [
            dict(template, usage=usage, cookie=usage, value=value) for usage, value in combinations
        ]
        for sequence, row in enumerate(capture["records"], 1):
            row.update(sequence=sequence, timestamp=sequence)
        capture["seen"] = len(capture["records"])
        device = template["device"]
        validate_modifier_capture(MARKER + json.dumps(capture) + "\n", device, combinations=True)
        drain = modifier_drain(device, combinations=True)
        for count in range(len(capture["records"])):
            self.assertFalse(drain({"records": capture["records"][:count]}))
        self.assertTrue(drain(capture))
        evidence = json.loads(
            (
                Path(__file__).parents[3] / "fixtures" / "hs274-native-modifier-consumer.json"
            ).read_text(encoding="utf-8")
        )
        native = evidence["native"]
        native.update(reports_queued=28, combinations_observed=True)
        events = [
            {"type": kind, "keycode": code, "flags": flags}
            for kind, code, flags in (
                (12, 56, 131072),
                (10, 49, 131072),
                (11, 49, 131072),
                (12, 56, 0),
            )
        ] * 2
        native["events"][16:16] = events
        validate_modifier_output(native, combinations=True)
        for index in range(16, 24):
            broken = copy.deepcopy(native)
            broken["events"][index]["flags"] ^= 131072
            with self.subTest(output=index), self.assertRaises(ValueError):
                validate_modifier_output(broken, combinations=True)
            broken_capture = copy.deepcopy(capture)
            broken_capture["records"].pop(index)
            with self.subTest(input=index), self.assertRaises(ValueError):
                drain(broken_capture)

    def test_overlapping_shift_keeps_partial_release_and_rejects_repeat_credit(self):
        capture = modifier_fixture(overlap=True)
        device = capture["records"][0]["device"]
        self.assertEqual(
            validate_modifier_capture(MARKER + json.dumps(capture) + "\n", device, overlap=True),
            capture,
        )
        drain = modifier_drain(device, overlap=True)
        for count in range(len(capture["records"])):
            self.assertFalse(drain({"records": capture["records"][:count]}))
        self.assertTrue(drain(capture))
        evidence = json.loads(
            (
                Path(__file__).parents[3] / "fixtures" / "hs274-native-modifier-consumer.json"
            ).read_text(encoding="utf-8")
        )
        native = evidence["native"]
        native.update(reports_queued=26, overlap_observed=True)
        overlapping = [
            {"type": 12, "keycode": code, "flags": shifted * 131072}
            for code, shifted in ((56, 1), (60, 1), (56, 1), (60, 0))
        ]
        native["events"][16:16] = overlapping
        validate_modifier_output(native, overlap=True)
        native["events"][18]["flags"] = 0
        with self.assertRaisesRegex(ValueError, "remaining side"):
            validate_modifier_output(native, overlap=True)
        repeated = copy.deepcopy(capture)
        repeated["records"].insert(17, dict(repeated["records"][16]))
        with self.assertRaises(ValueError):
            drain(repeated)

    def test_retained_native_modifiers_keep_every_side_and_one_credit(self):
        for overlap, combinations in ((False, False), (True, False), (False, True)):
            with self.subTest(overlap=overlap, combinations=combinations):
                self.replay_native_modifiers(overlap, combinations)

    def replay_native_modifiers(self, overlap, combinations):
        from hs274_hammerspoon import validate_consumer

        name = (
            "hs274-native-combination-consumer.json"
            if combinations
            else "hs274-native-overlap-consumer.json"
            if overlap
            else "hs274-native-modifier-consumer.json"
        )
        path = Path(__file__).parents[3] / "fixtures" / name
        evidence = json.loads(path.read_text(encoding="utf-8"))
        device = evidence["native"]["registry_entry_id"]
        validate_modifier_output(evidence["native"], overlap=overlap, combinations=combinations)
        capture = validate_modifier_capture(
            MARKER + json.dumps(evidence["capture"]) + "\n",
            device,
            overlap=overlap,
            combinations=combinations,
        )
        stream = validate_stream(evidence["stream_output"], capture, historical_baseline=True)
        self.assertEqual(len(stream["records"]), 80 if combinations else 62 if overlap else 52)
        drain = modifier_drain(device, overlap=overlap, combinations=combinations)
        self.assertTrue(drain(stream))
        modifiers = [
            row for row in stream["records"] if row["page"] == 7 and 224 <= row["usage"] <= 231
        ]
        self.assertEqual(
            [(row["cookie"], row["value"]) for row in modifiers],
            [(cookie, value) for cookie in range(24, 32) for value in (1, 0)]
            + (
                [(25, 1), (29, 1), (25, 0), (29, 0)]
                if overlap
                else [(25, 1), (25, 0)] * 2
                if combinations
                else []
            ),
        )
        utc_clock = SimpleNamespace(
            fromtimestamp=lambda epoch: datetime.fromtimestamp(epoch, timezone.utc)
        )
        with patch("hs274_hammerspoon.datetime", utc_clock):
            validate_consumer(
                evidence["hammerspoon"],
                capture,
                modifiers=True,
                overlap=overlap,
                combinations=combinations,
            )
        if overlap or combinations:
            isolation = evidence["isolation"]
            self.assertIsNone(isolation["observation_error"])
            self.assertEqual(isolation["runtime_process_inventory"]["after-cleanup"], [])
            self.assertEqual(len(isolation["registration_helpers"]), 3)
            self.assertTrue(all(row["restored"] for row in isolation["registration_helpers"]))
        for count in range(len(stream["records"])):
            self.assertFalse(drain({"records": stream["records"][:count]}))

    def test_native_modifier_flags_require_both_edges_and_exact_sides(self):
        pairs = (
            (59, 262144),
            (56, 131072),
            (58, 524288),
            (55, 1048576),
            (62, 262144),
            (60, 131072),
            (61, 524288),
            (54, 1048576),
        )
        events = [
            {"type": 12, "keycode": code, "flags": flags}
            for code, mask in pairs
            for flags in (mask, 0)
        ]
        events += [{"type": kind, "keycode": 49} for kind in (10, 11, 10, 11)]
        native = {"events": events, "reports_queued": 20, "modifier_pairs_observed": True}
        validate_modifier_output(native)
        for index in range(16):
            broken = copy.deepcopy(native)
            broken["events"][index]["flags"] = 0 if index % 2 == 0 else pairs[index // 2][1]
            with self.subTest(index=index), self.assertRaises(ValueError):
                validate_modifier_output(broken)

    def test_all_sides_and_complete_collision_tail_are_required(self):
        capture = modifier_fixture()
        device = capture["records"][0]["device"]
        output = MARKER + json.dumps(capture) + "\n"
        self.assertEqual(validate_modifier_capture(output, device), capture)
        self.assertEqual(KEYCODES[225], 56)
        self.assertEqual(KEYCODES[229], 60)
        drain = modifier_drain(device)
        for count in range(len(capture["records"])):
            self.assertFalse(drain({"records": capture["records"][:count]}))
        self.assertTrue(drain(capture))
        for index in range(16):
            for duplicate in (False, True):
                broken = copy.deepcopy(capture)
                if duplicate:
                    broken["records"].insert(index, dict(broken["records"][index], cookie=999))
                else:
                    broken["records"].pop(index)
                for sequence, row in enumerate(broken["records"], 1):
                    row["sequence"] = sequence
                broken["seen"] = len(broken["records"])
                with self.subTest(index=index, duplicate=duplicate), self.assertRaises(ValueError):
                    validate_modifier_capture(MARKER + json.dumps(broken) + "\n", device)
                with self.subTest(drain=index, duplicate=duplicate), self.assertRaises(ValueError):
                    drain(broken)


if __name__ == "__main__":
    unittest.main()
