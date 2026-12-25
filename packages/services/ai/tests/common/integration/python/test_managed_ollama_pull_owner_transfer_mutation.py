# packages/services/ai/tests/common/integration/python/test_managed_ollama_pull_owner_transfer_mutation.py

"""Pin the transfer the pull owner drives."""

import hashlib
import json
import unittest
from unittest.mock import patch

from pull_owner_support import EXECUTABLE, IDLE, LIMIT, LISTENER, OwnerCase, Response, clock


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


if __name__ == "__main__":
    unittest.main()
