"""Pin each refusal of the baseline probe, held-state and fixture validators."""

import json
from tempfile import TemporaryDirectory
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import hs274_baseline as baseline

U32 = (1 << 32) - 1


def sample(value="0", cookie=1, started="10", finished="20", status=0, returned=True):
    result = {
        "status": status,
        "returned_value": returned,
        "started": started,
        "finished": finished,
    }
    if status == 0 and returned:
        result.update(timestamp=finished, value=value, value_cookie=cookie)
    return result


def element(usage=41, cookie=1, cached=None, updated=None, **changes):
    result = {
        "page": 7,
        "usage": usage,
        "cookie": cookie,
        "cached": cached or sample("1", cookie, "10", "20"),
        "updated": updated or sample("0", cookie, "20", "30"),
    }
    result.update(changes)
    return result


def pair(**second):
    values = {
        "cached": sample("0", 2, "40", "50"),
        "updated": sample("1", 2, "50", "60"),
    }
    values.update(second)
    return [element(), element(44, 2, **values)]


def probe(elements=None, **changes):
    result = {
        "device": "5",
        "coverage": "fixture_only",
        "enumerated": True,
        "exhausted": False,
        "elements": pair() if elements is None else elements,
    }
    result.update(changes)
    return result


def line(value):
    return "HS274_BASELINE_PROBE " + json.dumps(value) + "\n"


class Case(unittest.TestCase):
    def refused(self, message, call, kind=ValueError):
        with self.assertRaisesRegex(kind, "^" + message + "$"):
            call()

    def rejects(self, message, value, device=5):
        self.refused(message, lambda: baseline.read_baseline(line(value), device))


class ReadMutationTests(Case):
    def test_each_source_selects_its_reading(self):
        self.assertEqual(baseline.MARKER, "HS274_BASELINE_PROBE ")
        for options, source, held in (
            ({}, "forced", {41: 0, 44: 1}),
            ({"source": "kernel"}, "kernel", {41: 1, 44: 0}),
        ):
            with self.subTest(source):
                self.assertEqual(
                    baseline.read_baseline("x\n" + line(probe()), 5, **options),
                    {"probe": probe(), "source": source, "acquired": True, "held": held},
                )
        self.refused(
            "Invalid explicit baseline source",
            lambda: baseline.read_baseline(line(probe()), 5, source="cached"),
        )

    def test_envelope(self):
        one = "Expected one complete native baseline probe"
        for output in ("", line(probe()) * 2, line(probe())[:-1]):
            self.refused(one, lambda: baseline.read_baseline(output, 5))
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            baseline.read_baseline('HS274_BASELINE_PROBE {"a":1,"a":1}\n', 5)
        self.refused(
            "Invalid capture integer: expected baseline device",
            lambda: baseline.read_baseline(line(probe(device="0")), 0),
        )
        for value in (sorted(probe()), probe(extra=1)):
            self.rejects("Unexpected baseline probe fields", value)
        other = "Unexpected baseline device or coverage"
        self.rejects(other, probe(device="6"))
        self.rejects(other, probe(coverage="all"))
        self.rejects("Invalid capture integer: stream decimal", probe(device="0"), device=1)
        for field in ("enumerated", "exhausted"):
            self.rejects("Invalid baseline inventory flags", probe(**{field: 1}))
        for elements in ({}, pair() + [element()]):
            self.rejects("Invalid baseline element inventory", probe(elements))

    def test_partial_inventory_is_not_acquired(self):
        for value in (
            probe(enumerated=False),
            probe(exhausted=True),
            probe([element()]),
            probe([]),
        ):
            with self.subTest(value):
                result = baseline.read_baseline(line(value), 5)
                self.assertEqual((result["acquired"], result["held"]), (False, None))

    def test_element_fields(self):
        self.rejects("Invalid baseline element fields", probe([1]))
        self.rejects("Invalid baseline element fields", probe([element(extra=1)]))
        for field in ("page", "usage", "cookie"):
            for value in (-1, U32 + 1):
                self.rejects(
                    "Invalid capture integer: baseline " + field,
                    probe([element(**{field: value})]),
                )
        unexpected = "Unexpected or duplicated baseline element"
        for elements in (
            [element(page=U32)],
            [element(page=8)],
            [element(usage=42)],
            [element(usage=U32)],
            [element(), element(41, 2, sample("0", 2, "40", "50"), sample("0", 2, "50", "60"))],
            [element(), element(44, 1, sample("0", 1, "40", "50"), sample("0", 1, "50", "60"))],
        ):
            with self.subTest(elements):
                self.rejects(unexpected, probe(elements))
        high = element(cookie=U32)
        self.assertEqual(
            baseline.read_baseline(line(probe([high])), 5)["probe"]["elements"], [high]
        )

    def test_sample_fields(self):
        missing = sample()
        del missing["finished"]
        for value in (missing, list(sample())):
            self.rejects("Invalid baseline read fields", probe([element(cached=value)]))
        for status in (-(1 << 31) - 1, 1 << 31):
            self.rejects(
                "Invalid capture integer: baseline status",
                probe([element(cached=sample(status=status))]),
            )
        self.rejects(
            "Invalid baseline value presence",
            probe([element(cached=dict(sample(), returned_value=1))]),
        )
        untrusted = "Untrusted or missing baseline value fields"
        for value in (
            dict(sample(), extra=1),
            dict(sample(status=1), value="0"),
            dict(sample(returned=False), value="0"),
        ):
            self.rejects(untrusted, probe([element(cached=value)]))

    def test_failed_queries(self):
        failed = sample(status=-(1 << 31), started="20", finished="30")
        absent = sample(returned=False, started="20", finished="30")
        for bad in (failed, absent, sample(status=(1 << 31) - 1, started="20", finished="30")):
            with self.subTest(bad):
                selected = [element(updated=bad), pair()[1]]
                result = baseline.read_baseline(line(probe(selected)), 5)
                self.assertFalse(result["acquired"])
                ignored = baseline.read_baseline(line(probe(selected)), 5, source="kernel")
                self.assertTrue(ignored["acquired"])

    def test_timing_and_value_identity(self):
        reversed_message = "Baseline query timestamps are reversed"
        self.rejects(reversed_message, probe([element(cached=sample(started="21"))]))
        self.rejects(
            reversed_message, probe([element(updated=sample(started="19", finished="30"))])
        )
        instant = element(cached=sample(started="0", finished="0"))
        baseline.read_baseline(line(probe([instant])), 5)
        self.rejects(
            "Baseline value belongs to another element",
            probe([element(cached=sample(cookie=2))]),
        )
        for cookie in (-1, U32 + 1):
            self.rejects(
                "Invalid capture integer: baseline value cookie",
                probe([element(cached=sample(cookie=cookie))]),
            )
        self.rejects(
            "Baseline value timestamp is in the future",
            probe([element(cached=dict(sample(), timestamp="21"))]),
        )
        self.rejects(
            "Invalid capture integer: stream decimal", probe([element(cached=sample("2"))])
        )

    def test_lowest_identities(self):
        baseline.read_baseline(line(probe(device="1")), 1)

    def test_usage_is_claimed_even_without_a_trusted_value(self):
        failed = sample(status=1, started="20", finished="30")
        second = element(41, 2, sample("0", 2, "40", "50"), sample("0", 2, "50", "60"))
        self.rejects(
            "Unexpected or duplicated baseline element",
            probe([element(updated=failed), second]),
        )

    def test_every_observation_is_read(self):
        output = line(probe()) + "noise\n" + line(probe(exhausted=True))
        results = baseline.read_observation_baselines(output, 5, source="kernel")
        self.assertEqual([r["acquired"] for r in results], [True, False])
        self.assertEqual(results[0]["source"], "kernel")
        self.refused(
            "Missing native baseline observations",
            lambda: baseline.read_observation_baselines("noise\n", 5),
        )


class HeldMutationTests(Case):
    def test_expected_state(self):
        result = baseline.require_held_baseline(line(probe()), 5, {41: 0, 44: 1})
        self.assertEqual(result["held"], {41: 0, 44: 1})
        baseline.require_held_baseline(line(probe()), 5, {41: 1, 44: 0}, source="kernel")
        invalid = "Invalid expected fixture baseline"
        for expected in ([41, 44], {41: 0}, {41: 0, 44: True}, {41: 0, 44: 2}):
            with self.subTest(expected):
                self.refused(
                    invalid,
                    lambda: baseline.require_held_baseline(line(probe()), 5, expected),
                )
        missed = "Native acquisition did not establish the controlled held baseline"
        for output, expected in (
            (line(probe()), {41: 1, 44: 1}),
            (line(probe(exhausted=True)), {41: 0, 44: 1}),
        ):
            self.refused(missed, lambda: baseline.require_held_baseline(output, 5, expected))


class WaitMutationTests(Case):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "log"
        self.clock, self.sleeps, self.polls = 0.0, [], 0
        self.exit = None
        self.publish_after = None

    def poll(self):
        self.polls += 1
        # A wait that stops honouring its deadline must fail, not hang.
        self.assertLess(self.polls, 20)
        return self.exit

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.clock += 1
        if len(self.sleeps) == self.publish_after:
            self.path.write_text(line(probe()))

    def wait(self, seconds, **options):
        with (
            patch.object(baseline.time, "monotonic", lambda: self.clock),
            patch.object(baseline.time, "sleep", self.sleep),
        ):
            process = SimpleNamespace(poll=self.poll)
            return baseline.wait_baseline(self.path, process, 5, seconds, **options)

    def test_returns_the_published_probe(self):
        self.publish_after = 2
        self.assertEqual(self.wait(10, source="kernel")["source"], "kernel")
        self.assertEqual(self.sleeps, [0.1, 0.1])

    def test_unrelated_complete_lines_are_waited_past(self):
        self.path.write_text("noise\n")
        self.publish_after = 1
        self.assertTrue(self.wait(10)["acquired"])

    def test_incomplete_line_times_out_at_the_deadline(self):
        self.path.write_text(line(probe())[:-1])
        self.refused("Native baseline probe timed out", lambda: self.wait(3), RuntimeError)
        self.assertEqual(len(self.sleeps), 3)

    def test_exited_producer(self):
        self.exit = 0
        self.refused(
            "Core exited before the baseline probe completed", lambda: self.wait(3), RuntimeError
        )


def stream(**changes):
    keys = {1: {"usage": 44, "down": True}, 2: {"usage": 41, "down": False}}
    result = {
        "baseline": {
            "complete": True,
            "boundary": 1,
            "devices": {5: {"keyboard": True, "keys": keys}},
        },
        "records": [],
    }
    result.update(changes)
    return result


class StreamHeldMutationTests(Case):
    def check(self, value):
        return baseline.require_stream_held_baseline(value, 5)

    def changed(self, **changes):
        value = stream()
        value["baseline"].update(changes)
        return value

    def test_boundary(self):
        self.assertEqual(self.check(stream()), 1)
        self.refused(
            "Invalid capture integer: held stream boundary",
            lambda: self.check(self.changed(boundary=0)),
        )

    def test_refusals(self):
        idle = "Held stream did not complete an idle initial baseline"
        for value in (self.changed(complete=1), stream(records=[1]), {}):
            self.refused(idle, lambda: self.check(value))
        keyboard = "Held stream omitted the fixture keyboard"
        for devices in ({}, {5: {"keyboard": 1, "keys": {}}}):
            self.refused(keyboard, lambda: self.check(self.changed(devices=devices)))
        held = "Transferred baseline did not retain exactly the held Space"
        for keys in (
            {},
            {1: {"usage": 41, "down": True}},
            {1: {"usage": 44, "down": True}, 2: {"usage": 41, "down": True}},
        ):
            devices = {5: {"keyboard": True, "keys": keys}}
            self.refused(held, lambda: self.check(self.changed(devices=devices)))


def native(**changes):
    result = {
        "baseline_mode": True,
        "baseline_down_observed": True,
        "space_pair_observed": True,
        "metadata_restored": True,
        "metadata_work_completed": True,
        "transport_error": False,
        "reports_queued": 4,
        "baseline_events": ["noise", {"type": 10, "keycode": 49}],
        "events": [{"type": 10, "keycode": 49}, {"type": 11, "keycode": 49}],
        "baseline_release_at": "60",
    }
    result.update(changes)
    return result


def acquired(**changes):
    result = {"acquired": True, "held": {41: 0, 44: 1}, "probe": probe()}
    result.update(changes)
    return result


class NativeMutationTests(Case):
    def refuses(self, message, value=None, held=None):
        self.refused(
            message,
            lambda: baseline.validate_baseline_native(value or native(), held or acquired()),
        )

    def test_release_boundary(self):
        self.assertEqual(baseline.validate_baseline_native(native(), acquired()), 60)

    def test_lowest_release_boundary(self):
        instant = sample(started="1", finished="1", status=1)
        early = probe([element(updated=instant)])
        self.assertEqual(
            baseline.validate_baseline_native(
                native(baseline_release_at="1"), acquired(probe=early)
            ),
            1,
        )

    def test_lifecycle_flags(self):
        for field in list(native())[:5]:
            with self.subTest(field):
                self.refuses(
                    "Native held fixture did not complete its owned lifecycle",
                    native(**{field: 1}),
                )

    def test_delivery(self):
        message = "Held fixture report delivery failed"
        self.refuses(message, native(transport_error=None))
        self.refuses(message, native(reports_queued=5))
        self.refuses("Invalid capture integer: baseline reports", native(reports_queued=None))

    def test_inherited_and_fresh_events(self):
        for events in (
            None,
            [],
            [{"type": 11, "keycode": 49}],
            [{"type": 10, "keycode": 48}],
            ["x"],
        ):
            with self.subTest(events):
                self.refuses(
                    "Missing independently observed initial held Space",
                    native(baseline_events=events),
                )
        for events in (None, [{"type": 10, "keycode": 49}]):
            self.refuses(
                "Fresh Space pair was lost or mixed with inherited output", native(events=events)
            )

    def test_probe_must_precede_release(self):
        self.refuses("Invalid capture integer: stream decimal", native(baseline_release_at="0"))
        message = "Probe did not acquire the controlled held Space"
        self.refuses(message, held=acquired(acquired=False))
        self.refuses(message, held=acquired(held={41: 1, 44: 1}))
        self.refuses(
            "Fixture released Space before the acquisition completed",
            native(baseline_release_at="59"),
        )


class CaptureBoundaryMutationTests(Case):
    def validate(self, *edges, released=10):
        rows = [
            {"usage": usage, "value": value, "timestamp": at, "has_usage": usage is not None}
            for usage, value, at in edges
        ]
        with patch.object(baseline, "read_capture", return_value=("capture", rows)):
            return baseline.validate_baseline_capture("o", 5, released)

    def test_release_then_fresh_press(self):
        fresh = ((44, 0, 10), (44, 1, 11), (44, 0, 12))
        self.assertEqual(self.validate(*fresh), "capture")
        self.assertEqual(self.validate((44, 1, 9), *fresh), "capture")
        message = "Raw held fixture did not preserve release and the fresh physical press"
        self.refused(message, lambda: self.validate((44, 0, 9), *fresh))
        self.refused(message, lambda: self.validate(*fresh[:2]))
        self.refused(message, lambda: self.validate(*fresh, released=11))
        self.refused(
            "Invalid capture integer: baseline release boundary",
            lambda: self.validate(*fresh, released=0),
        )
        anonymous = ((None, 1, 9),)
        self.refused(message, lambda: self.validate(*anonymous, *fresh))
        self.assertEqual(self.validate((44, 0, 1), (44, 1, 2), (44, 0, 3), released=1), "capture")

    def test_row_without_usage_is_not_a_space_edge(self):
        row = {"usage": 44, "value": 1, "timestamp": 1, "has_usage": False}
        rows = [row] + [
            {"usage": 44, "value": value, "timestamp": 20, "has_usage": True} for value in (0, 1, 0)
        ]
        with patch.object(baseline, "read_capture", return_value=("capture", rows)):
            self.refused(
                "Raw held fixture did not preserve release and the fresh physical press",
                lambda: baseline.validate_baseline_capture("o", 5, 10),
            )


if __name__ == "__main__":
    unittest.main()
