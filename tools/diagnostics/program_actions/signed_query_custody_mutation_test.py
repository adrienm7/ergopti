# tools/diagnostics/program_actions/signed_query_custody_mutation_test.py
"""Protocol bounds, envelope clauses and supervisor custody over controlled pipes."""

import base64
import io
import json
import os
import signal
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import run_signed_query_probe as subject

ID = "11111111-1111-1111-1111-111111111111"


def packet(**changes):
    value = {
        "version": 1,
        "nonce": 7,
        "operation": "discover",
        "status": "observed",
        "rows": [{"id": ID, "name": "n", "accepts_input": False}],
        "truncated": False,
    }
    value.update(changes)
    return value


def data(value):
    raw = value if type(value) is bytes else json.dumps(value).encode()
    return b"Q1 DATA " + base64.b64encode(raw) + b"\n"


def transcript(value=None):
    return b"Q1 HELD\n" + data(packet() if value is None else value) + b"Q1 RETIRED 0\n"


class Refusing(unittest.TestCase):
    def refuses(self, reason, function, *arguments, **options):
        with self.assertRaises(subject.Refused) as caught:
            function(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)


class Protocol(Refusing):
    def feed(self, raw):
        protocol = subject.QueryProtocol()
        protocol.feed(raw)
        return protocol

    def test_a_refusal_without_a_reason_is_native(self):
        self.refuses("native_refused", subject.require, False)

    def test_a_reply_at_the_byte_limit_is_read(self):
        protocol = subject.QueryProtocol()
        protocol.feed(b"x" * 90000)
        self.assertEqual(protocol.bytes, 90000)
        self.refuses("reply_limit", protocol.feed, b"x")
        self.refuses("reply_limit", subject.QueryProtocol().feed, bytearray(b"x"))

    def test_five_lines_are_admitted_and_a_sixth_refused(self):
        lines = b"Q1 HELD\nQ1 PENDING 1\n" + data(packet()) + b"Q1 RETIRED 0\n"
        protocol = self.feed(lines)
        self.assertEqual(protocol.status, 0)
        self.refuses("invalid_protocol", protocol.feed, b"Q1 HELD\n")
        self.refuses("invalid_protocol", self.feed, b"Q1 RETIRED 0\nQ1 PENDING 1\n")

    def test_events_are_named_once(self):
        protocol = subject.QueryProtocol()
        self.assertEqual(protocol.feed(b"Q1 HELD\nQ1 PENDING 0\n"), ["held", "pending"])
        self.refuses("invalid_protocol", protocol.feed, b"Q1 PENDING 1\n")

    def test_data_needs_a_held_owner_and_valid_base64(self):
        self.refuses("invalid_protocol", self.feed, data(packet()))
        self.refuses("invalid_protocol", self.feed, b"Q1 HELD\nQ1 DATA !!!!\n")
        self.refuses("reply_limit", self.feed, b"Q1 HELD\nQ1 DATA \n")
        largest = self.feed(b"Q1 HELD\n" + data(b"a" * 65536))
        self.assertEqual(len(largest.payload), 65536)
        self.refuses("reply_limit", self.feed, b"Q1 HELD\n" + data(b"a" * 65537))

    def test_receipt_numbers_are_bounded(self):
        self.assertEqual(self.feed(b"Q1 RETIRED 255\n").status, 255)
        self.refuses("invalid_protocol", self.feed, b"Q1 RETIRED 256\n")
        refused = self.feed(b"Q1 REFUSED 2147483647\n")
        self.assertIs(refused.receipt, True)
        self.assertIsNone(refused.status)
        self.refuses("invalid_protocol", self.feed, b"Q1 REFUSED 2147483648\n")
        self.refuses("invalid_protocol", self.feed, b"Q1 OTHER 1\n")

    def test_decode_needs_the_complete_retired_exchange(self):
        for raw in (
            b"Q1 HELD\n" + data(packet()),
            b"Q1 HELD\n" + data(packet()) + b"Q1 RETIRED 1\n",
            transcript() + b"x",
            b"Q1 RETIRED 0\n",
        ):
            self.refuses("query_refused", self.feed(raw).decode, "discover", 7)


class Envelope(Refusing):
    def decode(self, value, operation="discover", identifier=None):
        return self.protocol(value).decode(operation, 7, identifier)

    def protocol(self, value):
        protocol = subject.QueryProtocol()
        protocol.feed(transcript(value))
        return protocol

    def test_unreadable_payloads(self):
        for raw in (b"{", b"\xff", b'{"a":1,"a":1}'):
            self.refuses("invalid_reply", self.decode, raw)

    def test_each_identity_clause(self):
        for value in (
            [1],
            packet(version=True),
            packet(version=1.0),
            packet(version=2),
            packet(nonce=7.0),
            packet(nonce=8),
            packet(operation="revalidate"),
        ):
            self.refuses("invalid_reply", self.decode, value)

    def test_each_closed_refusal_reason(self):
        base = {"version": 1, "nonce": 7, "operation": "discover", "status": "refused"}
        for reason in (
            "automation_permission_refused",
            "native_refused",
            "missing",
            "catalogue_limit",
        ):
            self.refuses(reason, self.decode, dict(base, reason=reason))
        self.refuses("invalid_reply", self.decode, dict(base, reason="private"))
        self.refuses("invalid_reply", self.decode, dict(base, reason="missing", extra=1))

    def test_each_listing_clause(self):
        row = packet()["rows"][0]
        for value in (
            packet(status="other"),
            packet(rows={}),
            packet(truncated=0),
            packet(extra=1),
            packet(rows=[[]]),
            packet(rows=[dict(row, extra=1)]),
            packet(rows=[dict(row, id=1)]),
            packet(rows=[dict(row, id=ID + "0")]),
            packet(rows=[dict(row, name=1)]),
            packet(rows=[dict(row, accepts_input=0)]),
        ):
            self.refuses("invalid_reply", self.decode, value)

    def test_listing_bounds_are_inclusive(self):
        row = packet()["rows"][0]
        rows = [dict(row, id=ID[:-2] + "%02d" % n, name="n" * 4096) for n in range(15)]
        self.assertEqual(len(self.decode(packet(rows=rows))["rows"]), 15)
        rows = [dict(row, id=ID[:-2] + "%02d" % n, name="") for n in range(65)]
        self.assertEqual(len(self.decode(packet(rows=rows[:64]))["rows"]), 64)
        self.refuses("invalid_reply", self.decode, packet(rows=rows))

    def test_a_revalidation_answers_exactly_the_chosen_row(self):
        row = packet()["rows"][0]
        other = dict(row, id=ID.replace("1", "2"))
        for rows, truncated in (([row, other], False), ([], False), ([row], True)):
            value = packet(operation="revalidate", rows=rows, truncated=truncated)
            self.refuses("stale_discovery", self.decode, value, "revalidate", ID)


class Stdin(io.BytesIO):
    def close(self):
        self.ended = getattr(self, "ended", 0) + 1


class Custody(Refusing):
    """A supervisor whose streams are real pipes filled before it is watched."""

    def setUp(self):
        self.out = self.err = b""
        self.returncode = 0
        self.census = self.settled = True
        self.exits = True
        self.launches = []

    def popen(self, arguments, **options):
        streams = []
        for content in (self.out, self.err):
            reader, writer = os.pipe()
            os.write(writer, content)
            os.close(writer)
            streams.append(os.fdopen(reader, "rb", buffering=0))
        self.process = SimpleNamespace(
            stdin=Stdin(), stdout=streams[0], stderr=streams[1], returncode=None
        )
        self.launches.append((arguments, options))
        return self.process

    def owner(self):
        test = self

        class Group:
            def __init__(self, process, native):
                self.process = process

            def observe_exit(self):
                return 0 if test.exits else None

            def closed_before_reap(self):
                return test.census

            def settle(self, timeout):
                test.assertEqual(timeout, 0)
                self.process.returncode = test.returncode
                return test.settled

            def receipt(self):
                return {"closed": True}

        return subject.SignedQuery(
            Path("/helper"), SimpleNamespace(OwnedProcessGroup=Group), "native"
        )

    def query(self, *arguments, **options):
        self.backend = self.owner()
        with mock.patch.object(subject.subprocess, "Popen", self.popen):
            return self.backend.query(*arguments, **options)

    def test_an_observed_query_activates_and_records_its_custody(self):
        self.out = transcript()
        self.assertEqual(self.query("discover", 7), packet())
        arguments, options = self.launches[0]
        self.assertEqual(arguments, ["/helper", "--automation-query-worker", "discover", "7"])
        self.assertEqual(
            options,
            {
                "stdin": subprocess.PIPE,
                "stdout": subprocess.PIPE,
                "stderr": subprocess.PIPE,
                "start_new_session": True,
            },
        )
        self.assertEqual(self.process.stdin.getvalue(), b"ACTIVATE\n")
        self.assertEqual(self.process.stdin.ended, 1)
        self.assertIsNone(self.backend.group)
        self.assertTrue(self.process.stdout.closed and self.process.stderr.closed)
        self.assertEqual(
            self.backend.receipts,
            [
                {
                    "inner_retired": True,
                    "outer_owner": {"closed": True},
                    "cancel_requested": False,
                    "payload_bytes": len(json.dumps(packet()).encode()),
                    "protocol_bytes": len(self.out),
                }
            ],
        )

    def test_the_chosen_identifier_is_passed_to_the_helper(self):
        self.out = transcript(packet(operation="revalidate"))
        self.query("revalidate", 7, ID)
        self.assertEqual(self.launches[0][0][-1], ID)

    def test_a_canceled_or_pending_query_sends_no_activation(self):
        self.out = b"Q1 HELD\nQ1 RETIRED 15\n"
        self.assertIsNone(self.query("discover", 7, cancel_held=True))
        self.assertEqual(self.process.stdin.getvalue(), b"")
        self.assertIs(self.backend.receipts[0]["cancel_requested"], True)
        self.assertEqual(self.backend.receipts[0]["payload_bytes"], 0)
        self.out = b"Q1 PENDING 1\nQ1 HELD\nQ1 RETIRED 15\n"
        self.refuses("query_refused", self.query, "discover", 7)
        self.assertEqual(self.process.stdin.getvalue(), b"")

    def test_a_cancellation_that_produced_data_is_refused(self):
        self.out = transcript()
        self.refuses("cancellation_refused", self.query, "discover", 7, cancel_held=True)

    def test_native_error_output_is_refused_after_retirement(self):
        self.out, self.err = transcript(), b"private"
        self.refuses("native_stderr", self.query, "discover", 7)
        self.assertIsNone(self.backend.group)

    def test_each_retirement_clause_keeps_the_owner(self):
        for reason, change, out in (
            ("inner_custody_unknown", {}, b"Q1 HELD\n"),
            ("inner_custody_unknown", {}, transcript() + b"x"),
            ("cleanup_pending", {"census": False}, transcript()),
            ("cleanup_pending", {"settled": 1}, transcript()),
            ("inner_custody_unknown", {"returncode": 1}, transcript()),
        ):
            with self.subTest(reason=reason, change=change):
                self.setUp()
                self.out = out
                self.__dict__.update(change)
                self.refuses(reason, self.query, "discover", 7)
                self.assertIsNotNone(self.backend.group)
                self.assertEqual(self.process.stdin.ended, 1)

    def test_a_supervisor_that_never_leaves_is_left_owned_after_35_seconds(self):
        self.out, self.exits = transcript(), False
        clock = iter([100.0, 134.9])
        with mock.patch.object(subject.time, "monotonic", lambda: next(clock, 135.0)):
            self.refuses("cleanup_pending", self.query, "discover", 7)
        self.assertIsNotNone(self.backend.group)
        self.assertEqual(self.process.stdin.ended, 1)

    def test_one_query_at_a_time(self):
        backend = self.owner()
        backend.group = object()
        self.refuses("cleanup_pending", backend.query, "discover", 7)


class Interruption(Refusing):
    def setUp(self):
        for number in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, number, signal.getsignal(number))

    def acquire(self, number, handler):
        signal.signal(number, handler)
        process = SimpleNamespace(stdin=Stdin())

        def popen(arguments, **options):
            os.kill(os.getpid(), number)
            return process

        ownership = SimpleNamespace(OwnedProcessGroup=lambda p, n: SimpleNamespace(process=p))
        self.backend = subject.SignedQuery("/h", ownership, None)
        with mock.patch.object(subject.subprocess, "Popen", popen):
            self.backend.acquire(["x"])

    def test_a_deferred_signal_reaches_the_previous_handler_after_adoption(self):
        for number in (signal.SIGTERM, signal.SIGINT):
            seen = []

            def handler(signum, frame, seen=seen):
                seen.append((signum, self.backend.group is not None))

            self.acquire(number, handler)
            self.assertEqual(seen, [(number, True)])
            self.assertIs(signal.getsignal(number), handler)

    def test_a_default_signal_cancels_and_refuses(self):
        self.refuses("interrupted", self.acquire, signal.SIGTERM, signal.SIG_DFL)
        self.assertEqual(self.backend.group.process.stdin.ended, 1)

    def test_an_ignored_signal_stays_ignored(self):
        self.acquire(signal.SIGTERM, signal.SIG_IGN)
        self.assertIsNotNone(self.backend.group)


class Identity(Refusing):
    def test_one_regular_executable_without_substitution(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary).resolve() / "h"
            path.write_bytes(b"x")
            path.chmod(0o700)
            info = path.lstat()
            self.assertEqual(
                subject.identity(path),
                (info.st_dev, info.st_ino, info.st_uid, info.st_gid, info.st_mode,
                 info.st_size, info.st_mtime_ns, info.st_ctime_ns),
            )  # fmt: skip
            path.chmod(0o600)
            self.refuses("identity_refused", subject.identity, path)
            self.refuses("identity_refused", subject.identity, path.parent)


if __name__ == "__main__":
    unittest.main()
