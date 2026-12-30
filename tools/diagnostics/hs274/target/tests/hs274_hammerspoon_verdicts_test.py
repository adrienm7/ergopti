# tools/diagnostics/hs274/target/tests/hs274_hammerspoon_verdicts_test.py
"""Exact bounds and refusal reasons of the native Hammerspoon consumer evidence."""

import copy
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs274_hammerspoon as consumer
from hs274_hammerspoon_test import receipt

LAST = (1 << 63) - 1
OVERFLOW = "Invalid capture integer: stream decimal"


class Refusal(unittest.TestCase):
    def refused(self, message, function, *args, kind=ValueError, **options):
        with self.assertRaises(kind) as caught:
            function(*args, **options)
        self.assertEqual(str(caught.exception), message)


class Clock(Refusal):
    def test_scale_accepts_the_whole_unsigned_range(self):
        for value in (1, (1 << 32) - 1):
            scale = {"version": 1, "domain": "mach_absolute_time", "numer": value, "denom": value}
            self.assertEqual(consumer.read_clock(scale), scale)
        self.refused("Invalid native physical clock timebase", consumer.read_clock, [])

    def result(self, start, original, observed):
        return {
            "clock": {"version": 1, "domain": "mach_absolute_time", "numer": 1, "denom": 1},
            "capture_started_ns": str(start),
            "clock_samples": [{"original_ns": str(original), "observed_ns": str(observed)}],
        }

    def check(self, start, original, observed):
        consumer.validate_clock(self.result(start, original, observed), [{"timestamp": original}])

    def test_timestamps_reach_the_last_signed_nanosecond(self):
        self.check(LAST, LAST, LAST)
        for start, original, observed in (
            (LAST + 1, LAST + 1, LAST + 1),
            (0, LAST + 1, LAST + 1),
            (0, 1, LAST + 1),
        ):
            with self.subTest(observed=observed):
                self.refused(OVERFLOW, self.check, start, original, observed)

    def test_ordering_and_sample_shape_are_refused_by_name(self):
        outside = "Physical timestamp is not in the native capture clock domain"
        self.refused(outside, self.check, 2, 1, 3)
        self.refused(outside, self.check, 0, 3, 2)
        missing = "Missing original physical clock samples"
        value = self.result(0, 1, 1)
        for samples, rows in ((None, []), ([], [{"timestamp": 1}])):
            self.refused(missing, consumer.validate_clock, dict(value, clock_samples=samples), rows)
        for sample in (["original_ns", "observed_ns"], {"original_ns": "1"}, None):
            self.refused(
                "Invalid original physical clock sample",
                consumer.validate_clock,
                dict(value, clock_samples=[sample]),
                [{"timestamp": 1}],
            )


def context(observations, presses=()):
    return {
        "context_source": "native app/window/AX",
        "context_stopped": True,
        "clock": {"version": 1, "domain": "mach_absolute_time", "numer": 1, "denom": 1},
        "context_observations": observations,
        "presses": list(presses),
    }


def seen(observed, **changes):
    row = {"observed_ns": str(observed), "allowed": True, "app": "App", "epoch": 1000}
    row.update(changes)
    return row


class Context(Refusal):
    def check(self, *observations):
        consumer.validate_context(context(list(observations)), [])

    def test_missing_history_is_refused(self):
        message = "Missing native context ownership evidence"
        for observations in ([], {}, None):
            self.refused(message, consumer.validate_context, context(observations), [])
        value = context([seen(1)])
        value["context_stopped"] = 1
        self.refused(message, consumer.validate_context, value, [])

    def test_each_observation_is_typed_and_strictly_later(self):
        for row in (["allowed"], seen(1, allowed=1), None):
            self.refused("Invalid native privacy observation", self.check, row)
        unordered = "Native privacy observations are unordered or retain private context"
        self.check(seen(0), seen(LAST))
        self.refused(unordered, self.check, seen(5), seen(5))
        self.refused(unordered, self.check, seen(5), seen(4))
        self.refused(unordered, self.check, {"observed_ns": "1", "allowed": False, "app": "x"})
        self.refused(OVERFLOW, self.check, seen(LAST + 1))

    def test_an_allowed_observation_names_its_application_and_time(self):
        self.check(seen(1, epoch=1000.5))
        self.check({"observed_ns": "1", "allowed": False})
        for changes in (
            {"app": ""},
            {"app": 1},
            {"epoch": True},
            {"epoch": "1000"},
            {"epoch": float("inf")},
            {"epoch": float("nan")},
        ):
            with self.subTest(changes=changes):
                self.refused(
                    "Incomplete native application observation", self.check, seen(1, **changes)
                )

    def test_credit_must_match_the_retained_context(self):
        self.refused(
            "Physical credits do not match retained native application/privacy context",
            consumer.validate_context,
            context([seen(1)], [{"app": "Other", "timestamp": "x"}]),
            [{"timestamp": 2}],
        )


class Probe(Refusal):
    def result(self, rows=(2, 3, 4, 5), decisions=(True, False, True, False, True), first=100):
        phases = ("private", "public", "secure", "resumed")
        return {
            "context_probe": [
                {"phase": phase, "observation": row} for phase, row in zip(phases, rows)
            ],
            "context_observations": [
                {"observed_ns": str(index * 10), "allowed": allowed}
                for index, allowed in enumerate(decisions)
            ],
            "clock_samples": [{"original_ns": str(first)}],
        }

    def test_four_ordered_decisions_settle_before_input(self):
        consumer.validate_context_probe(self.result())
        consumer.validate_context_probe(self.result(first=41))

    def test_transitions_are_refused_by_name(self):
        missing = "Missing native context probe transitions"
        value = self.result()
        for probe in (None, {}, value["context_probe"][:3], value["context_probe"] * 2):
            self.refused(missing, consumer.validate_context_probe, dict(value, context_probe=probe))
        invalid = "Invalid native context probe transition"
        for rows in ((1, 3, 4, 5), (2, 2, 4, 5), (2, 3, 4, 6), (2, 3, 4, 3)):
            with self.subTest(rows=rows):
                self.refused(invalid, consumer.validate_context_probe, self.result(rows))
        for row in (None, {"phase": "private"}, {"phase": "private", "observation": 2.0}):
            altered = self.result()
            altered["context_probe"][0] = row
            self.refused(invalid, consumer.validate_context_probe, altered)

    def test_decision_and_settlement_are_refused_by_name(self):
        self.refused(
            "Native context probe did not observe its privacy decision",
            consumer.validate_context_probe,
            self.result(decisions=(True, True, True, False, True)),
        )
        late = "Native context probe did not settle before physical input"
        for first in (40, 39):
            self.refused(late, consumer.validate_context_probe, self.result(first=first))


class Verdict(Refusal):
    def check(self, result, capture, **options):
        return consumer.validate_consumer(result, capture, **options)

    def test_scenarios_are_exclusive(self):
        message = "Held and modifier consumer scenarios are distinct"
        for options in (
            {"held": True, "modifiers": True},
            {"overlap": True},
            {"combinations": True},
            {"modifiers": True, "overlap": True, "combinations": True},
        ):
            with self.subTest(options=options):
                self.refused(message, self.check, {}, {}, **options)

    def test_focus_identity_is_a_positive_integer(self):
        capture, result = receipt()
        focus = result["field_focus"]
        self.check(dict(result, field_focus=dict(focus, fixture_id=1, focused_id=1)), capture)
        message = "Native field focus is not trusted and exact"
        for changes in ({"fixture_id": 0, "focused_id": 0}, {"focused_id": 51.0}):
            altered = dict(result, field_focus=dict(focus, **changes))
            self.refused(message, self.check, altered, capture)
        for value in (None, [], dict(result, field_focus=None)):
            self.refused(message, self.check, value, capture)

    def test_delivery_pair_and_presses_are_refused_by_name(self):
        capture, result = receipt()
        self.refused(
            "Native Hammerspoon did not prove complete fixture delivery",
            self.check,
            dict(result, settled=1),
            capture,
        )
        self.refused(
            "Independent fixture does not contain the expected physical pair",
            self.check,
            result,
            {"records": capture["records"][:0]},
        )
        samples = copy.deepcopy(result["clock_samples"])
        samples[0]["observed_ns"] = "0"
        self.refused(
            "Physical timestamp is not in the native capture clock domain",
            self.check,
            dict(result, clock_samples=samples),
            capture,
        )
        changed = "Native Hammerspoon changed physical timestamps or device identities"
        self.refused(changed, self.check, dict(result, contexts=[]), capture)
        presses = result["presses"]
        with patch.object(consumer, "validate_context"):
            for value in ([], presses + presses[-1:], tuple(presses)):
                self.refused(changed, self.check, dict(result, presses=value), capture)
            lost = "Native Hammerspoon lost or changed a physical press"
            code = dict(presses[0], keycode=float(presses[0]["keycode"]))
            for press in (code, dict(presses[0], device=None)):
                self.refused(lost, self.check, dict(result, presses=[press, presses[1]]), capture)
            self.refused(lost, self.check, dict(result, presses=[[], presses[1]]), capture)


class Receipt(Refusal):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "result.json"
        self.live = [42]
        native = SimpleNamespace(matching=lambda executable: list(self.live))
        self.client = consumer.CaptureReceipt(self.path, native, Path("exe"))
        self.now = 0.0
        self.sleeps = []

        def sleep(seconds):
            self.sleeps.append(seconds)
            self.now += seconds

        for name, value in (("monotonic", lambda: self.now), ("sleep", sleep)):
            patcher = patch.object(consumer.time, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def write(self, **changes):
        value = {"error_count": 0, "errors": {}, "settled": True, "exit": 143}
        value.update(changes)
        self.path.write_text(json.dumps(value), encoding="utf-8")
        return value

    def test_nothing_is_known_before_the_receipt(self):
        self.assertEqual(
            (self.client.returncode, self.client.result, self.client.observed),
            (None, None, False),
        )
        self.path.write_text("{")
        self.assertIsNone(self.client.poll())
        value = self.write()
        self.assertEqual(self.client.poll(), 143)
        self.assertEqual((self.client.result, self.client.returncode), (value, 143))

    def test_reasons_of_a_refused_receipt(self):
        self.write(errors=["x"])
        with self.assertRaises(RuntimeError) as caught:
            self.client.poll()
        self.assertTrue(str(caught.exception).startswith("Native Hammerspoon consumer failed: {"))
        self.write(settled=False)
        self.refused(
            "Native Hammerspoon receipt does not prove task settlement",
            self.client.poll,
            kind=RuntimeError,
        )
        self.path.unlink()
        self.live = []
        self.refused(
            "Native Hammerspoon exited before its capture receipt",
            self.client.poll,
            kind=RuntimeError,
        )

    def test_wait_polls_until_the_receipt_or_the_deadline(self):
        self.refused(
            "Native Hammerspoon capture did not settle before its deadline",
            self.client.wait,
            1,
            kind=RuntimeError,
        )
        self.assertEqual(set(self.sleeps), {0.05})
        self.assertIn(len(self.sleeps), (20, 21))
        self.write(exit=0)
        self.sleeps.clear()
        self.assertEqual(self.client.wait(1), 0)
        self.assertEqual(self.sleeps, [])

    def test_wait_stops_exactly_at_its_deadline(self):
        with patch.object(consumer.time, "sleep", lambda seconds: setattr(self, "now", 1.0)):
            with patch.object(self.client, "poll", side_effect=[None, 7]) as poll:
                with self.assertRaises(RuntimeError):
                    self.client.wait(1)
        self.assertEqual(poll.call_count, 1)


class Lifecycle(unittest.TestCase):
    def test_the_bench_process_supervisor_is_reused(self):
        module = consumer.native_lifecycle()
        self.assertTrue(callable(module.NativeProcesses))
        self.assertTrue(callable(module.cleanup))


if __name__ == "__main__":
    unittest.main()
