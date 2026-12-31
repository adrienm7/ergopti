# tools/diagnostics/hs274/session/tests/remap/hs274_remap_waits_test.py
"""Readiness, stream acknowledgment, drain and native output verdicts of the harness."""

import importlib.util
import json
from pathlib import Path
import signal
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
SPEC = importlib.util.spec_from_file_location(
    "hs274_remap_waits_under_test", Path(__file__).parents[2] / "hs274-remap.py"
)
remap = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(remap)


class Clock(unittest.TestCase):
    """Time advances only when the code under test sleeps."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.now, self.sleeps = 100.0, []

        def sleep(seconds):
            self.sleeps.append(seconds)
            self.now += seconds

        for name, value in (("monotonic", lambda: self.now), ("sleep", sleep)):
            patcher = patch.object(remap.time, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)


def process(poll=None):
    written = []
    stdin = SimpleNamespace(write=written.append, flush=lambda: written.append("flush"))
    return SimpleNamespace(poll=lambda: poll, stdin=stdin, capture_ack=None, written=written)


class Ready(Clock):
    def test_receipt_is_read_once_complete(self):
        path = self.root / "ready"
        path.write_text('{"a"')

        def complete(seconds):
            self.now += seconds
            self.sleeps.append(seconds)
            path.write_text('{"a": 1}')

        with patch.object(remap.time, "sleep", complete):
            self.assertEqual(remap.wait_ready(path, process(), 5), {"a": 1})
        self.assertEqual(self.sleeps, [0.1])

    def test_exited_fixture_and_timeout_are_refused(self):
        with self.assertRaisesRegex(RuntimeError, "^Input fixture exited before readiness$"):
            remap.wait_ready(self.root / "ready", process(poll=0), 5)
        with self.assertRaisesRegex(RuntimeError, "^Input fixture readiness timed out$"):
            remap.wait_ready(self.root / "ready", process(), 1)
        self.assertAlmostEqual(self.now, 101.0, delta=0.11)


def stream(records=(), baseline=None):
    value = {
        "opened": {"incarnation": "i", "lease": "2"},
        "records": [{"sequence": n} for n in records],
    }
    if baseline is not None:
        value["baseline"] = baseline
    return value


class Stream(Clock):
    def wait(self, client, frames, predicate=lambda value: True, seconds=1, **options):
        path = self.root / "stream"
        path.write_text("text")
        frames = iter(frames)
        last = [None]

        def read(text, partial):
            self.assertEqual((text, partial), ("text", True))
            last[0] = next(frames, last[0])
            return last[0]

        with patch.object(remap, "read_stream", read):
            return remap.wait_stream(path, client, predicate, seconds, **options)

    def sent(self, client):
        rows = [json.loads(item) for item in client.written if item != "flush"]
        self.assertEqual(len(rows) * 2, len(client.written))
        return rows

    def receipt(self, **extra):
        return {"version": 1, "incarnation": "i", "lease": "2", **extra}

    def test_acknowledges_the_last_sequence_once(self):
        client = process()
        value = stream((3, 4))
        result = self.wait(client, [None, value, value], lambda _: self.now > 100.15)
        self.assertEqual(result, value)
        self.assertEqual(self.sent(client), [self.receipt(ack="4")])
        self.assertEqual(
            client.written[0], b'{"version":1,"incarnation":"i","lease":"2","ack":"4"}\n'
        )
        self.assertEqual(client.capture_ack, self.receipt(ack="4"))

    def test_an_empty_stream_acknowledges_zero(self):
        client = process()
        self.wait(client, [stream()])
        self.assertEqual(self.sent(client), [self.receipt(ack="0")])

    def test_pages_of_a_baseline_are_acknowledged_until_complete(self):
        client = process()
        partial = stream(baseline={"received_rows": 3, "complete": False})
        whole = stream(baseline={"received_rows": 5, "complete": True})
        seen = []
        result = self.wait(client, [partial, whole], lambda value: seen.append(value) or True)
        self.assertEqual(result, whole)
        self.assertEqual(seen, [whole])
        self.assertEqual(self.sent(client), [self.receipt(baseline_ack="3")])

    def test_baseline_with_records_or_no_rows_keeps_the_record_ack(self):
        for baseline in (
            {"received_rows": 3, "complete": True},
            {"received_rows": 0, "complete": True},
        ):
            records = (7,) if baseline["received_rows"] else ()
            client = process()
            self.wait(client, [stream(records, baseline)])
            self.assertEqual(self.sent(client), [self.receipt(ack="7" if records else "0")])

    def test_a_native_consumer_owns_the_acknowledgements(self):
        client = process()
        self.wait(client, [stream((1,))], acknowledge=False)
        self.assertEqual(client.written, [])

    def test_exited_client_and_timeout_are_refused(self):
        with self.assertRaisesRegex(
            RuntimeError, "^Physical stream client exited during observation$"
        ):
            self.wait(process(poll=1), [stream()])
        with self.assertRaisesRegex(RuntimeError, "^Physical stream observation timed out$"):
            self.wait(process(), [stream()], lambda _: False)


class Drain(Clock):
    def finish(self, returncode=128 + signal.SIGTERM, poll=None, **options):
        self.events = []
        client = SimpleNamespace(returncode=returncode)
        scope = SimpleNamespace(close=lambda: self.events.append("closed"))
        producer = SimpleNamespace(poll=lambda: poll)
        drained = self.root / "drained"

        def wait_stream(*args, **kwargs):
            self.events.append(("wait", args[1], args[2], args[3], kwargs))

        def release():
            self.events.append("released")
            self.assertFalse(drained.exists())
            return "successor"

        with (
            patch.object(remap, "wait_stream", wait_stream),
            patch.object(remap, "fixture_drain", lambda device, held: ("drain", device, held)),
            patch.object(
                remap,
                "modifier_drain",
                lambda device, **kwargs: ("modifiers", device, kwargs),
            ),
        ):
            result = remap.finish_fixture_stream(
                "path", client, producer, scope, drained, 41, release, **options
            )
        self.drained = drained
        return result, client

    def test_client_stops_before_the_fixture_is_released(self):
        result, client = self.finish()
        self.assertEqual(result, "successor")
        self.assertEqual(
            self.events,
            [
                ("wait", client, ("drain", 41, False), 10, {"acknowledge": True}),
                "closed",
                "released",
            ],
        )
        self.assertEqual(self.drained.read_text(), "drained\n")

    def test_drain_follows_the_scenario(self):
        _, client = self.finish(held=True, acknowledge=False)
        self.assertEqual(self.events[0][2], ("drain", 41, True))
        self.assertEqual(self.events[0][4], {"acknowledge": False})
        self.drained.unlink()
        self.finish(modifiers=True, combinations=True)
        self.assertEqual(
            self.events[0][2], ("modifiers", 41, {"overlap": False, "combinations": True})
        )
        self.drained.unlink()
        self.finish(modifiers=True, overlap=True)
        self.assertEqual(
            self.events[0][2], ("modifiers", 41, {"overlap": True, "combinations": False})
        )

    def test_an_exited_fixture_or_ungraceful_client_blocks_the_release(self):
        for options, message in (
            ({"poll": 0}, "Input fixture exited before stream drain"),
            ({"returncode": 1}, "Physical stream client did not stop before fixture release"),
        ):
            with self.assertRaises(RuntimeError) as caught:
                self.finish(**options)
            self.assertEqual(str(caught.exception), message)
            self.assertNotIn("released", self.events)
            self.assertFalse((self.root / "drained").exists())


def rows(*pairs):
    return [{"type": kind, "keycode": code} for kind, code in pairs]


def native(events=None, ignored=False, **changes):
    code = 53 if ignored else 49
    value = {
        "events": events or rows((10, code), (11, code), (10, 49), (11, 49)),
        "space_pair_observed": True,
        "ignored_mode": ignored,
        "escape_as_space": not ignored,
        "escape_passthrough": ignored,
    }
    value.update(changes)
    return value


class NativeOutput(unittest.TestCase):
    def test_managed_and_ignored_outputs_pass(self):
        remap.validate_native_output(native(), False)
        remap.validate_native_output(native(ignored=True), True)

    def refused(self, message, value, ignored=False, **options):
        with self.assertRaises(ValueError) as caught:
            remap.validate_native_output(value, ignored, **options)
        self.assertEqual(str(caught.exception), message)

    def test_wrong_events_mode_or_provenance_are_refused(self):
        differs = "Native Escape/Space output differs from the selected fixture mode"
        self.refused(differs, native(ignored=True))
        self.refused(differs, native(events=rows((10, 49))))
        self.refused(differs, native(space_pair_observed=1))
        self.refused(
            "Native fixture did not acknowledge the ignored-device mode",
            native(ignored_mode=True),
        )
        provenance = "Native Escape provenance contradicts the selected fixture mode"
        self.refused(provenance, native(escape_as_space=False))
        self.refused(provenance, native(escape_passthrough=True))
        self.refused(provenance, native(ignored=True, escape_as_space=True), True)
        self.refused(provenance, native(ignored=True, escape_passthrough=False), True)

    def modifier_events(self, extra=()):
        codes = (59, 56, 58, 55, 62, 60, 61, 54)
        tail = ((10, 49), (11, 49), (10, 49), (11, 49))
        return rows(*[(12, code) for code in codes for _ in range(2)], *extra, *tail)

    def test_modifier_scenarios_require_their_prefix_and_flags(self):
        combination = ((12, 56), (10, 49), (11, 49), (12, 56)) * 2
        overlap = ((12, 56), (12, 60), (12, 56), (12, 60))
        for options, extra in (
            ({}, ()),
            ({"combinations": True}, combination),
            ({"overlap": True}, overlap),
        ):
            value = native(self.modifier_events(extra))
            with patch.object(remap, "validate_modifier_output") as flags:
                remap.validate_native_output(value, False, modifiers=True, **options)
            flags.assert_called_once_with(
                value,
                overlap=options.get("overlap", False),
                combinations=options.get("combinations", False),
            )

    def test_repeat_scenario_delegates_the_event_order(self):
        with patch.object(remap, "validate_repeat_output") as repeat:
            value = native(events=rows((10, 49)))
            remap.validate_native_output(value, False, repeat=True)
        repeat.assert_called_once_with(value)
        with patch.object(remap, "validate_repeat_output"):
            self.refused(
                "Native Escape/Space output differs from the selected fixture mode",
                native(space_pair_observed=False),
                repeat=True,
            )


if __name__ == "__main__":
    unittest.main()
