# packages/services/ai/tests/common/unit/python/test_managed_ollama_pull_owner_mutation.py
"""One authenticated pull against a scripted daemon and a scripted clock.

The daemon signs its receipts from the wire format, records the argument list
of every native call and counts the reads, so what is sent, when it stops
reading and what stays owed are all observed from outside the owner.
"""

import hashlib
import hmac
import importlib.util
import json
from pathlib import Path
import re
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[4] / "src/common/adapters/python/managed_ollama_pull.py"
SPEC = importlib.util.spec_from_file_location("ollama_pull_owner_under_test", SOURCE)
PULL = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PULL)
Refusal = PULL.POLICY.RuntimeRefusal

ADMISSION = "/api/ergopti-native-http-admission"
EXECUTABLE = "/opt/ergopti/ollama"
IDLE = 17
LIMIT = 4096
TOKEN = "0f" * 32
SESSION = {
    "version": 1,
    "token": TOKEN,
    "source_commit": "a1" * 20,
    "binary_sha256": "b2" * 32,
    "asset_sha256": "c3" * 32,
    "device": "16777220",
    "inode": "42",
    "port": "11434",
}
LISTENER = {"pid": 321, "device": "16777220", "inode": "42"}


class Response:
    """One native response: chunks, then an optional failure, then the end."""

    def __init__(self, chunks, headers=(), status=200, listener=LISTENER, failure=None):
        self.chunks, self.headers, self.status = list(chunks), headers, status
        self.listener, self.failure = listener, failure
        self.reads = self.closed = 0

    def __enter__(self):
        return self

    def __exit__(self, *details):
        self.closed += 1

    def read(self):
        self.reads += 1
        if self.chunks:
            return self.chunks.pop(0)
        if self.failure is not None:
            raise self.failure
        return b""


class Daemon:
    """Both native ports; receipts are signed for the challenge just received."""

    def __init__(self):
        self.discovered, self.requests, self.responses = [], [], []
        self.pull = Response([b'{"status":"success"}\n'])
        self.receipt = {}
        self.listener = LISTENER

    def discover(self, *arguments):
        self.discovered.append(arguments)
        return self.listener

    def open_request(self, *arguments):
        self.requests.append(arguments)
        if arguments[5] == "POST":
            response = self.pull
        else:
            response = self.sign(dict(arguments[7]))
        if isinstance(response, BaseException):
            raise response
        self.responses.append(response)
        return response

    def document(self, headers):
        value = {
            "version": 1,
            "capability": "ERGOPTI_OLLAMA_NATIVE_HTTP_V1",
            "pid": 321,
            **{name: SESSION[name] for name in SESSION if name not in ("version", "token")},
            "lease_id": hashlib.sha256(TOKEN.encode()).hexdigest(),
        }
        if "X-Ergopti-Native-Operation" in headers:
            value.update(
                operation_id=headers["X-Ergopti-Native-Operation"],
                operation_state="active",
                native_helpers=0,
                background_downloads=0,
            )
        return value

    def sign(self, headers):
        options = dict(self.receipt)
        state = options.pop("state", None)
        value = self.document(headers)
        if state is not None:
            value["operation_state"] = state
        payload = json.dumps(value).encode()
        challenge = headers["X-Ergopti-Native-Challenge"].encode()
        proof = hmac.new(
            TOKEN.encode(),
            b"ERGOPTI_NATIVE_RESPONSE_V1\n" + challenge + b"\n" + payload,
            hashlib.sha256,
        ).hexdigest()
        self.size = len(payload)
        chunks = [payload[:10], payload[10:], *options.pop("extra", ())]
        return Response(chunks, [("X-Ergopti-Native-Proof", proof)], **options)


def clock(*readings):
    """A monotonic clock that returns each reading once."""
    return patch.object(
        PULL, "time", SimpleNamespace(monotonic=lambda values=iter(readings): next(values))
    )


class OwnerCase(unittest.TestCase):
    def setUp(self):
        self.daemon = Daemon()

    def owner(self, maximum_bytes=LIMIT):
        return PULL.PullOwner(SESSION, EXECUTABLE, self.daemon, IDLE, maximum_bytes)

    def admitted(self, maximum_bytes=LIMIT):
        owner = self.owner()
        owner.admit(30)
        owner.maximum_bytes = maximum_bytes
        self.daemon.requests.clear()
        self.daemon.responses.clear()
        return owner

    def refuse(self, reason, function, *arguments, **options):
        with self.assertRaises(Refusal) as caught:
            function(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)


class ConstructionTests(OwnerCase):
    def test_a_new_owner_owes_nothing(self):
        owner = self.owner(1)
        self.assertEqual(
            (owner.admitted, owner.submitted, owner.request_finished, owner.retired, owner.success),
            (False, False, False, False, False),
        )
        self.assertFalse(owner.pending)
        self.assertIsNone(owner.listener)
        self.assertEqual(owner.outcome, "not_started")
        self.assertEqual(owner.session, SESSION)
        self.assertIsNot(owner.session, SESSION)

    def test_every_owner_has_its_own_operation(self):
        operations = {self.owner().operation for _ in range(8)}
        self.assertEqual(len(operations), 8)
        for operation in operations:
            self.assertIsNotNone(re.fullmatch(r"[a-f0-9]{32}", operation))

    def test_an_invalid_session_or_byte_limit_is_refused(self):
        for maximum_bytes in (0, -1, True, 1.0, None):
            with self.subTest(maximum_bytes=maximum_bytes):
                self.refuse("protocol", self.owner, maximum_bytes)
        self.refuse(
            "session",
            PULL.PullOwner,
            {**SESSION, "port": "80"},
            EXECUTABLE,
            self.daemon,
            IDLE,
            LIMIT,
        )


class AdmissionTests(OwnerCase):
    """The listener is found first, then proves its lease, on one deadline."""

    def test_the_listener_is_discovered_then_authenticated(self):
        owner = self.owner()
        # Deadline, left after the discovery, receipt deadline, left to send.
        with clock(100, 103, 104, 106):
            owner.admit(10)
        self.assertEqual(self.daemon.discovered, [(EXECUTABLE, "16777220", "42", 11434, 10, IDLE)])
        (request,) = self.daemon.requests
        headers = request[7]
        self.assertEqual(
            request,
            (
                EXECUTABLE,
                "16777220",
                "42",
                11434,
                LISTENER,
                "GET",
                ADMISSION,
                headers,
                "",
                5,
                IDLE,
            ),
        )
        self.assertNotIn("X-Ergopti-Native-Operation", dict(headers))
        self.assertTrue(owner.admitted)
        self.assertFalse(owner.pending)
        self.assertEqual(owner.listener, LISTENER)
        self.assertEqual([response.closed for response in self.daemon.responses], [1])

    def test_an_exhausted_deadline_sends_nothing(self):
        for readings in ((100, 110), (100, 111), (100, 101, 102, 111), (100, 101, 102, 112)):
            with self.subTest(readings=readings):
                self.daemon = Daemon()
                owner = self.owner()
                with clock(*readings):
                    self.refuse("deadline", owner.admit, 10)
                self.assertEqual(self.daemon.requests, [])
                self.assertFalse(owner.admitted)

    def test_the_last_half_second_is_still_used(self):
        owner = self.owner()
        with clock(100, 109.5, 109.5, 109.5):
            owner.admit(10)
        self.assertEqual(self.daemon.requests[0][9], 0.5)
        self.assertTrue(owner.admitted)

    def test_an_owner_is_admitted_once(self):
        discovered = self.owner()
        discovered.listener = LISTENER
        submitted = self.owner()
        submitted.submitted = True
        admitted = self.owner()
        admitted.admitted = True
        for owner in (discovered, submitted, admitted):
            self.refuse("state", owner.admit, 30)
        self.assertEqual(self.daemon.discovered, [])

    def test_a_receipt_from_another_state_or_socket_is_refused(self):
        for name, receipt in (
            ("status", {"status": 503}),
            ("listener", {"listener": {**LISTENER, "start_seconds": "2"}}),
        ):
            with self.subTest(name=name):
                self.daemon = Daemon()
                self.daemon.receipt = receipt
                owner = self.owner()
                self.refuse("session", owner.admit, 30)
                self.assertFalse(owner.admitted)
                self.assertEqual(self.daemon.responses[0].closed, 1)

    def test_an_unsuccessful_status_is_refused_unread(self):
        self.daemon.receipt = {"status": 503}
        self.refuse("session", self.owner().admit, 30)
        self.assertEqual(self.daemon.responses[0].reads, 0)

    def test_the_receipt_is_bounded_while_it_is_read(self):
        self.owner().admit(30)
        size = self.daemon.size
        self.owner(size).admit(30)
        self.daemon.responses.clear()
        self.refuse("protocol", self.owner(size - 1).admit, 30)
        self.assertEqual(self.daemon.responses[0].reads, 2, "the oversized chunk is the last read")


class PullTests(OwnerCase):
    """The progress stream, row by row."""

    def pull(self, *chunks, maximum_bytes=LIMIT, model="llama3", **options):
        self.daemon.pull = Response(chunks, **options)
        self.rows = []
        self.puller = self.admitted(maximum_bytes)
        return self.puller.pull(model, self.rows.append)

    def refuse_pull(self, reason, *chunks, **options):
        self.refuse(reason, self.pull, *chunks, **options)
        self.assertTrue(self.puller.pending, "a refused stream still owes its retirement")
        self.assertTrue(self.puller.request_finished)
        self.assertFalse(self.puller.success)
        self.assertEqual(self.daemon.pull.closed, 1)

    def test_the_request_is_the_exact_signed_pull(self):
        owner = self.admitted()
        with clock(100, 104):
            self.assertIs(owner.pull("hf.co/Org/Model_1:Q4-K", lambda row: None, 10), True)
        (request,) = self.daemon.requests
        headers = request[7]
        body = '{"model":"hf.co/Org/Model_1:Q4-K","stream":true}'
        self.assertEqual(
            request,
            (
                EXECUTABLE,
                "16777220",
                "42",
                11434,
                LISTENER,
                "POST",
                "/api/pull",
                headers,
                body,
                6,
                IDLE,
            ),
        )
        self.assertEqual(
            dict(headers)["X-Ergopti-Native-Body-SHA256"],
            hashlib.sha256(body.encode()).hexdigest(),
        )
        self.assertEqual(dict(headers)["X-Ergopti-Native-Operation"], owner.operation)

    def test_a_pull_without_a_timeout_has_no_absolute_deadline(self):
        owner = self.admitted()
        # The clock has no reading to give: asking for one fails the test.
        with clock():
            owner.pull("llama3", lambda row: None)
        self.assertIsNone(self.daemon.requests[0][9])

    def test_rows_split_over_chunks_are_emitted_in_order(self):
        result = self.pull(
            b'{"status":"pulling","digest":"d","total":9,"completed":0}\n{"sta',
            b'tus":"verify"}\n{"status":"success"}',
            b"\n",
        )
        self.assertIs(result, True)
        self.assertEqual(
            self.rows,
            [
                {"status": "pulling", "digest": "d", "total": 9, "completed": 0},
                {"status": "verify"},
                {"status": "success"},
            ],
        )
        self.assertTrue(self.puller.success)
        self.assertEqual(self.puller.outcome, "success")
        self.assertTrue(self.puller.request_finished)
        self.assertTrue(self.puller.pending, "only the retirement releases the operation")
        self.assertEqual(self.daemon.pull.closed, 1)

    def test_a_row_is_emitted_before_the_next_read(self):
        reads = []
        self.daemon.pull = Response([b'{"status":"a"}\n', b'{"status":"success"}\n'])
        self.admitted().pull("llama3", lambda row: reads.append(self.daemon.pull.reads))
        self.assertEqual(reads, [1, 2])

    def test_the_outcome_tells_an_error_from_an_unfinished_stream(self):
        success, error = b'{"status":"success"}\n', b'{"error":"no space"}\n'
        other = b'{"status":"verify"}\n'
        for chunks, outcome in (
            ((success, other), "success"),
            ((error,), "error_row"),
            ((error, other), "error_row"),
            ((success, error), "error_row"),
            ((error, success), "error_row"),
            ((other,), "stream_ended_without_success"),
            ((), "stream_ended_without_success"),
        ):
            with self.subTest(chunks=chunks):
                result = self.pull(*chunks)
                self.assertIs(result, outcome == "success")
                self.assertIs(self.puller.success, outcome == "success")
                self.assertEqual(self.puller.outcome, outcome)

    def test_a_row_is_bounded_whether_it_ended_or_not(self):
        row = b'{"status":"success"}'
        size = len(row)
        self.assertIs(self.pull(row + b"\n", maximum_bytes=size), True)
        self.assertIs(self.pull(row, b"\n", maximum_bytes=size), True)
        self.refuse_pull("protocol", b'{"status":"successs"}\n', maximum_bytes=size)
        self.assertEqual(self.rows, [])
        self.refuse_pull("protocol", b" " + row, b"\n", maximum_bytes=size)
        self.assertEqual(self.daemon.pull.reads, 1, "nothing is read after an oversized row")

    def test_a_malformed_stream_is_refused_after_its_valid_rows(self):
        good = b'{"status":"success"}\n'
        for chunks in ((good, b"\n"), (good, b'{"status":"x"}'), (good, b" ")):
            with self.subTest(chunks=chunks):
                self.refuse_pull("protocol", *chunks)
                self.assertEqual(self.rows, [{"status": "success"}])
        self.refuse_pull("metadata", good, b"[]\n")

    def test_a_refused_status_is_not_read(self):
        self.refuse_pull("pull", b'{"status":"success"}\n', status=404)
        self.assertEqual(self.daemon.pull.reads, 0)

    def test_a_stream_from_another_listener_is_refused(self):
        self.refuse_pull("protocol", b'{"status":"success"}\n', listener={**LISTENER, "pid": 5})

    def test_an_interrupted_pull_still_owes_its_retirement(self):
        for failure in (OSError("lost"), KeyboardInterrupt()):
            for response in (failure, Response([], failure=failure)):
                with self.subTest(failure=failure, response=response):
                    owner = self.admitted()
                    self.daemon.pull = response
                    with self.assertRaises(type(failure)):
                        owner.pull("llama3", lambda row: None)
                    self.assertTrue(owner.request_finished)
                    self.assertTrue(owner.pending)

    def test_the_operation_is_owed_before_the_request_is_sent(self):
        owner = self.admitted()
        states = []
        real = self.daemon.open_request

        def observe(*arguments):
            states.append((owner.pending, owner.request_finished))
            return real(*arguments)

        with patch.object(self.daemon, "open_request", observe):
            owner.pull("llama3", lambda row: None)
        self.assertEqual(states, [(True, False)])

    def test_a_pull_needs_an_admitted_unused_owner_and_a_receiver(self):
        self.refuse("state", self.owner().pull, "llama3", lambda row: None)
        self.refuse("state", self.admitted().pull, "llama3", None)
        owner = self.admitted()
        owner.pull("llama3", lambda row: None)
        self.refuse("state", owner.pull, "llama3", lambda row: None)
        self.assertEqual(len(self.daemon.requests), 1)

    def test_a_model_name_is_bounded_and_closed(self):
        owner = self.admitted(6)
        self.daemon.pull = Response([])
        owner.pull("llama3", lambda row: None)
        self.assertEqual(len(self.daemon.requests), 1)
        for model in (
            "llama33",
            "",
            None,
            b"llama3",
            ".llama",
            "-lama",
            "la ma",
            "lama\n",
            "l\u00e9ma",
            "la?ma",
        ):
            with self.subTest(model=model):
                owner = self.admitted(6)
                self.refuse("model", owner.pull, model, lambda row: None)
                self.assertFalse(owner.pending, "nothing was sent")
                self.assertEqual(self.daemon.requests, [])

    def test_each_progress_field_accepts_exactly_its_type_and_range(self):
        for row in (
            {"status": ""},
            {"status": "x", "digest": "sha256:1"},
            {"status": "x", "total": 0, "completed": 0},
            {"status": "x", "total": 2**63 - 1, "completed": 2**63 - 1},
            {"error": "x", "total": 1},
        ):
            with self.subTest(row=row):
                self.pull(json.dumps(row).encode() + b"\n")
                self.assertEqual(self.rows, [row])
        for row in (
            {},
            {"digest": "x"},
            {"status": "x", "error": "y"},
            {"status": "x", "extra": 1},
            {"status": 1},
            {"error": 1},
            {"status": "x", "digest": 1},
            {"status": "x", "total": -1},
            {"status": "x", "total": 2**63},
            {"status": "x", "total": True},
            {"status": "x", "total": 1.0},
            {"status": "x", "completed": -1},
            {"status": "x", "completed": 2**63},
            {"status": "x", "completed": "1"},
        ):
            with self.subTest(row=row):
                self.refuse_pull("protocol", json.dumps(row).encode() + b"\n")
                self.assertEqual(self.rows, [])


class RetirementTests(OwnerCase):
    """Only the daemon's own receipt releases the operation."""

    def pulled(self):
        owner = self.admitted()
        owner.pull("llama3", lambda row: None)
        self.daemon.requests.clear()
        return owner

    def test_the_operation_stays_owed_until_the_daemon_retires_it(self):
        owner = self.pulled()
        with clock(100, 104):
            self.assertIs(owner.retirement(10), False)
        self.assertTrue(owner.pending)
        self.daemon.receipt = {"state": "retired"}
        self.assertIs(owner.retirement(10), True)
        self.assertFalse(owner.pending)
        first = self.daemon.requests[0]
        self.assertEqual((first[5], first[6], first[8], first[9]), ("GET", ADMISSION, "", 6))
        self.assertEqual(dict(first[7])["X-Ergopti-Native-Operation"], owner.operation)
        self.refuse("state", owner.retirement, 10)
        self.assertEqual(len(self.daemon.requests), 2)

    def test_an_operation_the_daemon_does_not_know_is_refused(self):
        owner = self.pulled()
        self.daemon.receipt = {"state": "unknown"}
        self.refuse("session", owner.retirement, 10)
        self.assertTrue(owner.pending)

    def test_an_unsent_or_unfinished_operation_is_not_polled(self):
        self.refuse("state", self.admitted().retirement, 10)
        sending = self.admitted()
        sending.submitted = True
        self.refuse("state", sending.retirement, 10)
        unsent = self.admitted()
        unsent.request_finished = True
        self.refuse("state", unsent.retirement, 10)
        self.assertEqual(self.daemon.requests, [])


if __name__ == "__main__":
    unittest.main()
