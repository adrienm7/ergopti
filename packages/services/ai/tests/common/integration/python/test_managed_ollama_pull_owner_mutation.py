# packages/services/ai/tests/common/integration/python/test_managed_ollama_pull_owner_mutation.py

"""Pin the pull owner: construction, admission and retirement."""

import re
import unittest

from pull_owner_support import (
    ADMISSION,
    EXECUTABLE,
    IDLE,
    LIMIT,
    LISTENER,
    PULL,
    SESSION,
    Daemon,
    OwnerCase,
    clock,
)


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
