"""Pin every refusal of the stream reader, successor and interruption checks."""

import json
import unittest
from unittest.mock import patch

import hs274_stream as stream

IDENTITY = {
    "version": 1,
    "coverage": "fixture_only",
    "incarnation": "12345678-1234-1234-1234-123456789abc",
    "lease": "9",
}


def opened(boundary="100", **changes):
    value = dict(IDENTITY, kind="opened", baseline={"version": 2, "boundary": boundary, "rows": 1})
    value.update(changes)
    return value


def ready_frames():
    marker = {
        "kind": "device",
        "device": "1",
        "keyboard": False,
        "keyboard_type": "none",
        "elements": 0,
    }
    page = dict(
        IDENTITY,
        kind="baseline",
        boundary="100",
        offset=0,
        next=1,
        total=1,
        complete=True,
        rows=[marker],
    )
    return [opened(), page, dict(IDENTITY, kind="baseline_ready")]


def record(sequence="1", **changes):
    value = {
        "sequence": sequence,
        "device": "5",
        "timestamp": "0",
        "value": "1",
        "has_page": True,
        "has_usage": True,
        "page": 7,
        "usage": 44,
        "has_cookie": True,
        "cookie": 3,
    }
    value.update(changes)
    return value


def batch(*records, **changes):
    return dict(IDENTITY, kind="batch", records=list(records), **changes)


def text(*frames):
    return "".join(json.dumps(frame) + "\n" for frame in frames)


class StreamCase(unittest.TestCase):
    def refused(self, message, call):
        with self.assertRaisesRegex(ValueError, "^" + message + "$"):
            call()

    def rejects(self, message, *frames, **options):
        self.refused(message, lambda: stream.read_stream(text(*frames), **options))


class ReadStreamMutationTests(StreamCase):
    def test_decodes_records(self):
        result = stream.read_stream(
            text(*ready_frames(), batch(record(value=str(-(1 << 63)))), batch(record("2")))
        )
        self.assertEqual(result["opened"], opened())
        self.assertTrue(result["baseline"]["complete"])
        self.assertEqual(
            result["records"][0],
            record(sequence=1, device=5, timestamp=0, value=-(1 << 63)),
        )
        self.assertEqual(result["records"][1]["sequence"], 2)

    def test_historical_stream_has_no_baseline(self):
        legacy = dict(IDENTITY, kind="opened")
        result = stream.read_stream(
            text(legacy, batch(record(value=str((1 << 63) - 1)))), historical_baseline=True
        )
        self.assertEqual(set(result), {"opened", "records"})
        self.rejects("Current stream requires a version-2 baseline", legacy)
        self.rejects(
            "Unannounced stream baseline",
            legacy,
            dict(IDENTITY, kind="baseline_ready"),
            historical_baseline=True,
        )
        self.rejects("Invalid historical replay mode", legacy, historical_baseline=1)

    def test_partial_and_truncated(self):
        complete = text(*ready_frames())
        self.assertIsNone(stream.read_stream('{"trunc', partial=True))
        partial = stream.read_stream(complete + '{"trunc', partial=True)
        self.assertEqual(partial["records"], [])
        for output in ("", complete[:-1]):
            self.refused("Missing or truncated stream receipt", lambda: stream.read_stream(output))
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            stream.read_stream('{"version":1,"version":1}\n')

    def test_handshake(self):
        message = "Missing stream handshake"
        for value in (
            5,
            [*IDENTITY, "kind"],
            sorted(opened()),
            {key: item for key, item in opened().items() if key != "lease"},
            opened(extra=1),
            opened(kind="batch"),
        ):
            with self.subTest(value):
                self.rejects(message, value)
        for changes in ({"version": True}, {"version": 2}, {"coverage": "all"}):
            with self.subTest(changes):
                self.rejects("Unexpected stream protocol or coverage", opened(**changes))
        self.rejects("Invalid producer incarnation", opened(incarnation=1))
        upper = IDENTITY["incarnation"].upper()
        for value in (upper, "00000000-0000-0000-0000-000000000000"):
            self.rejects("Noncanonical producer incarnation", opened(incarnation=value))
        self.rejects("Invalid capture integer: stream decimal", opened(lease="0"))

    def test_following_frames(self):
        head = ready_frames()
        for frame in (
            [],
            [*IDENTITY, "kind"],
            {"kind": "batch"},
            batch(record(), extra=None) | {"kind": 1},
        ):
            with self.subTest(frame):
                self.rejects("Invalid stream frame", *head, frame)
        for changes in ({"lease": "10"}, {"version": True}, {"coverage": "x"}):
            with self.subTest(changes):
                self.rejects("Stream session identity changed", *head, batch(record()) | changes)
        self.rejects("Raw input preceded baseline completion", opened(), batch(record()))
        for frame in (batch(record(), extra=1), dict(batch(record()), kind="lost")):
            self.rejects("Unexpected stream frame or lost coverage", *head, frame)
        for rows in ([], "x"):
            frame = dict(IDENTITY, kind="batch", records=rows)
            self.rejects("Empty or invalid published batch", *head, frame)

    def test_record_fields(self):
        head = ready_frames()
        for row in (1, record(extra=1)):
            self.rejects("Invalid stream record fields", *head, batch(row))
        for message, changes in (
            ("stream decimal", {"sequence": "0"}),
            ("stream decimal", {"device": "0"}),
            ("stream decimal", {"value": str(1 << 63)}),
            ("stream decimal", {"value": str(-(1 << 63) - 1)}),
            ("page", {"page": 1 << 31}),
            ("page", {"page": -(1 << 31) - 1}),
            ("usage", {"usage": "1"}),
        ):
            with self.subTest(changes):
                self.rejects("Invalid capture integer: " + message, *head, batch(record(**changes)))
        for changes in ({"page": -(1 << 31)}, {"usage": (1 << 31) - 1}):
            stream.read_stream(text(*head, batch(record(**changes))))
        self.rejects("Absent native cookie has a value", *head, batch(record(has_cookie=False)))
        for field in ("has_page", "has_usage"):
            self.rejects("Invalid stream usage presence flag", *head, batch(record(**{field: 1})))
        self.rejects(
            "Stream sequence is missing, duplicated or reordered", *head, batch(record("2"))
        )


class SuccessorMutationTests(StreamCase):
    def test_next_lease_with_new_boundary(self):
        self.assertIsNone(stream.validate_successor(opened(), opened("101", lease="10")))
        legacy = dict(IDENTITY, kind="opened")
        self.refused(
            "Successor capture requires a sampled baseline",
            lambda: stream.validate_successor(legacy, legacy, historical_baseline=True),
        )
        identity = "Successor capture changed producer identity or skipped a lease"
        other = "22345678-1234-1234-1234-123456789abc"
        for changes in ({"lease": "9"}, {"lease": "11"}, {"lease": "10", "incarnation": other}):
            with self.subTest(changes):
                self.refused(
                    identity,
                    lambda: stream.validate_successor(opened(), opened("101", **changes)),
                )
        for boundary in ("100", "99"):
            self.refused(
                "Successor capture did not advance its acquisition boundary",
                lambda: stream.validate_successor(opened(), opened(boundary, lease="10")),
            )


class DefaultMutationTests(StreamCase):
    """Legacy receipts are never admitted unless replay is requested."""

    def test_every_entry_point_requires_a_baseline_by_default(self):
        legacy = dict(IDENTITY, kind="opened", lease="1")
        message = "Current stream requires a version-2 baseline"
        terminal = dict(IDENTITY, kind="lost", reason="interrupted", lease="1")
        for call in (
            lambda: stream.validate_successor(legacy, legacy),
            lambda: stream.validate_stream(text(legacy), {"records": []}),
            lambda: stream.validate_interruption(text(legacy, terminal), legacy),
        ):
            self.refused(message, call)

    def test_first_lease_has_a_successor(self):
        stream.validate_successor(opened(lease="1"), opened("101", lease="2"))

    def test_empty_drain_reference_is_refused(self):
        with patch.object(stream.Path, "read_text", return_value='{"records": []}'):
            self.refused("Missing native fixture drain reference", lambda: stream.fixture_drain(1))


class FixtureMutationTests(StreamCase):
    def test_records_are_projected_per_device(self):
        rows = [{"device": 1, "sequence": 1}, {"device": 2, "sequence": 2}]
        rows.append({"device": 2, "sequence": 3})
        self.assertEqual(
            stream.fixture_records(rows, 2),
            [{"device": 2, "sequence": 1}, {"device": 2, "sequence": 2}],
        )

    def test_stream_must_match_the_independent_capture(self):
        output = text(*ready_frames(), batch(record()))
        row = record(sequence=1, device=5, timestamp=0, value=1)
        result = stream.validate_stream(output, {"records": [row]})
        self.assertEqual(result["records"], [row])
        one = "Independent capture must identify one nonempty fixture"
        for records in ([], [row, dict(row, device=6)]):
            self.refused(one, lambda: stream.validate_stream(output, {"records": records}))
        self.refused(
            "Stream differs from independent native capture",
            lambda: stream.validate_stream(output, {"records": [dict(row, value=0)]}),
        )

    def test_drain(self):
        for held in (False, True):
            name = "hs274-native-cookie-held.json" if held else "hs274-native-capture.json"
            data = json.loads(
                (stream.Path(stream.__file__).parents[2] / "fixtures" / name).read_text()
            )
            reference = data["capture"]["records"] if held else data["records"]
            complete = stream.fixture_drain(7, held=held)
            rows = [dict(row, device=7, timestamp=-1, cookie=-1) for row in reference]
            with self.subTest(held=held):
                self.assertFalse(complete({"records": rows[:-1]}))
                self.assertTrue(complete({"records": rows}))
                self.refused(
                    "Native fixture emitted additional records before drain",
                    lambda: complete({"records": rows + rows[:1]}),
                )
                self.refused(
                    "Native fixture stream differs from its drain reference",
                    lambda: complete({"records": [dict(rows[0], value=12345)]}),
                )


class InterruptionMutationTests(StreamCase):
    def terminal(self, **changes):
        value = dict(IDENTITY, kind="lost", reason="interrupted")
        value.update(changes)
        return value

    def test_single_terminal_loss(self):
        output = text(*ready_frames(), self.terminal())
        self.assertEqual(
            stream.validate_interruption(output, opened()),
            {"opened": opened(), "terminal": self.terminal()},
        )
        legacy = dict(IDENTITY, kind="opened")
        stream.validate_interruption(
            text(legacy, self.terminal()), legacy, historical_baseline=True
        )

    def test_refusals(self):
        check = stream.validate_interruption
        frames = "Missing or unexpected interruption frames"
        for output in (text(opened()), text(*ready_frames(), self.terminal())[:-1]):
            self.refused(frames, lambda: check(output, opened()))
        idle = "Interruption did not follow a completed idle baseline"
        for prefix in ([*ready_frames(), batch(record())], [opened()]):
            output = text(*prefix, self.terminal())
            self.refused(idle, lambda: check(output, opened()))
        output = text(*ready_frames(), self.terminal())
        self.refused(
            "Interruption belongs to another capture session",
            lambda: check(output, opened(lease="10")),
        )
        missing = {key: item for key, item in self.terminal().items() if key != "reason"}
        for terminal in (
            list(self.terminal()),
            self.terminal(extra=1),
            missing,
            self.terminal(reason="other"),
            self.terminal(version=True),
            self.terminal(kind="batch"),
        ):
            with self.subTest(terminal):
                self.refused(
                    "Capture did not report the expected monitor interruption",
                    lambda: check(text(*ready_frames(), terminal), opened()),
                )


if __name__ == "__main__":
    unittest.main()
