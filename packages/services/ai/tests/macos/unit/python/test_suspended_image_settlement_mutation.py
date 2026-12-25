# ai/tests/macos/unit/python/test_suspended_image_settlement_mutation.py
"""The guardian owner: bounded pipes and proven physical retirement."""

import os
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from suspended_image_cases import CLOSED, RELAY, RETIRED, ROUTE, OwnerCase
    from suspended_image_host import GUARDIAN_PID, Host
finally:
    sys.path.pop(0)


# ========================
# ======= 1/ Pipes =======
# ========================
# ========================


class Pipes(OwnerCase):
    def test_diagnostics_are_drained_but_kept_to_65536_bytes(self):
        owner = self.host.started()
        for _ in range(17):
            os.write(self.host.stderr, b"x" * 4096)
            owner._pump(1003.0)
        os.write(self.host.stderr, b"y")
        owner._pump(1003.0)
        self.assertEqual(owner._buffers["stderr"], b"x" * 65536)
        self.assertTrue(owner.settle())

    def test_an_unfinished_receipt_is_bounded_at_4096_bytes(self):
        owner = self.host.started()
        os.write(self.host.stdout, b"x" * 4096)
        owner._pump(1003.0)
        self.assertFalse(owner.public_receipt()["protocol_debt"])
        os.write(self.host.stdout, b"x")
        error = self.refuses("protocol", owner._pump, 1003.0)
        self.assertTrue(owner.public_receipt()["protocol_debt"])
        self.assertIs(self.refuses("protocol", owner._wait, lambda: False, 1003.0), error)

    def test_split_receipts_are_joined(self):
        owner = self.host.started()
        for part in (b"V1 PEN", b"DING 0\nV1 OUTGOING_", b"CLOSED 3\n"):
            os.write(self.host.stdout, part)
            owner._pump(1003.0)
        self.assertEqual(owner.public_receipt()["outgoing_close_errno"], 3)

    def test_a_spurious_wakeup_is_ignored(self):
        owner = self.host.started()
        self.host.say(CLOSED)
        os.write(self.host.stderr, b"kept")
        actual = {"left": 1}

        def read(descriptor, size):
            self.assertEqual(size, 4096)
            if actual["left"]:
                actual["left"] = 0
                raise BlockingIOError
            return os.read(descriptor, size)

        self.host.os.read = read
        owner._pump(1003.0)
        kept = (owner._outgoing_closed is not None) + (owner._buffers["stderr"] == b"kept")
        self.assertEqual(kept, 1)
        owner._pump(1003.0)
        self.assertEqual(owner._outgoing_closed, 0)
        self.assertEqual(owner._buffers["stderr"], b"kept")

    def test_waiting_is_refused_at_the_deadline(self):
        owner = self.host.started()
        self.host.select_timeouts.clear()
        self.refuses("deadline", owner._pump, self.host.now)
        self.assertEqual(self.host.select_timeouts, [])


# =============================
# =============================
# ======= 2/ Settlement =======
# =============================
# =============================


class FailingStream:
    """A pipe whose close succeeds in the system, then reports a failure."""

    def __init__(self, stream, error):
        self.stream, self.error = stream, error
        self.fileno = stream.fileno

    def close(self):
        self.stream.close()
        raise self.error


class Settlement(OwnerCase):
    def test_a_clean_retirement_closes_everything_after_the_reap(self):
        owner = self.host.started()
        self.assertTrue(owner.settle())
        self.assertEqual(self.host.writes[-1], b"CANCEL\n")
        self.assertEqual(self.host.wait_timeouts, [15.0])
        self.assertTrue(all(stream.closed for stream in self.host.process.streams))
        self.assertEqual(self.host.selector_closes, 1)
        receipt = owner.public_receipt()
        self.assertEqual(
            receipt,
            {
                "image_ready": True,
                "active": True,
                "physically_retired": True,
                "native_retired": True,
                "refused": None,
                "outgoing_close_errno": 0,
                "owned_close_errnos": [0, 0, 0],
                "guardian_status": 0,
                "protocol_debt": False,
            },
        )
        self.assertTrue(owner.settle())
        self.assertEqual(len(self.host.wait_timeouts), 1)

    def test_an_owner_that_never_spawned_settles_at_once(self):
        owner = self.host.build(outgoing=False)
        self.assertTrue(owner.settle())
        self.assertTrue(owner.physically_retired)
        self.assertEqual(owner._default_guardian.events[1:], [("close", True)])
        self.assertEqual(self.host.selector_closes, 1)
        self.assertEqual(self.host.writes, [])

    def test_unspawned_close_failures_remain_debt(self):
        owner = self.host.build()
        self.host.selector_close_error = KeyboardInterrupt()
        self.assertIs(owner.settle(), False)
        self.assertFalse(owner.physically_retired)
        self.assertIs(owner.settle(), False)
        self.assertEqual(self.host.selector_closes, 1)
        self.host.selector_close_error = None
        owner = self.host.build(outgoing=False)
        owner._default_guardian.close_error = KeyboardInterrupt()
        self.assertIs(owner.settle(), False)
        self.assertFalse(owner.physically_retired)

    def test_an_interrupted_spawn_is_never_declared_retired(self):
        self.host.spawn_error = KeyboardInterrupt()
        with self.assertRaises(KeyboardInterrupt):
            self.host.started()
        owner = self.host.owner
        self.assertIsNotNone(owner.process)
        self.assertIs(owner.settle(), False)
        self.assertFalse(owner.physically_retired)
        owner.process = None
        self.assertIs(owner.settle(), False)

    def test_a_silent_guardian_keeps_its_owner_until_it_answers(self):
        owner = self.host.started()
        self.host.replies[b"CANCEL"] = lambda: None
        self.host.now = 1001.0
        self.assertIs(owner.settle(timeout=0.125), False)
        self.assertAlmostEqual(self.host.now, 1001.125)
        self.assertEqual(self.host.wait_timeouts, [])
        self.assertTrue(self.host.process.streams[0].closed)
        self.assertFalse(self.host.process.streams[1].closed)
        self.assertFalse(owner.physically_retired)
        self.host.say(CLOSED, RETIRED)
        self.host.end()
        self.assertTrue(owner.settle(timeout=1))
        self.assertEqual(self.host.writes.count(b"CANCEL\n"), 1)

    def test_default_timeout_is_fifteen_seconds(self):
        owner = self.host.started()
        self.host.replies[b"CANCEL"] = lambda: None
        self.assertIs(owner.settle(), False)
        self.assertAlmostEqual(self.host.now, 1015.0)

    def test_a_guardian_not_yet_reaped_keeps_its_owner(self):
        owner = self.host.started()
        self.host.exit_status = None
        self.assertIs(owner.settle(timeout=4), False)
        self.assertFalse(owner.physically_retired)
        self.assertEqual((self.host.wait_timeouts, self.host.selector_closes), ([4.0], 0))
        self.host.exit_status = 0
        self.assertTrue(owner.settle(timeout=4))

    def test_reap_timeout_never_becomes_negative(self):
        owner = self.host.started()
        # One wait reads the receipts, the next sees the end after the deadline.
        self.host.select_cost = 3
        self.assertTrue(owner.settle(timeout=5))
        self.assertEqual(self.host.wait_timeouts, [0])

    def test_a_guardian_that_stopped_reading_can_still_retire(self):
        for error in (BrokenPipeError(), OSError(5, "input/output")):
            self.host = Host(self)
            owner = self.host.started()
            self.host.write_script = [error]
            self.host.say(CLOSED, RETIRED)
            self.host.end()
            self.assertTrue(owner.settle())
            self.assertTrue(self.host.process.streams[0].closed)

    def test_admission_refusal_retires_physically_without_success(self):
        for status, retired in ((0, True), (74, False)):
            self.host = Host(self)
            owner = self.host.build()
            self.host.script(closing=())
            self.host.replies["request"] = lambda: self.host.say("REFUSED 116")
            self.refuses("admission", owner.start)
            self.host.exit_status = status
            self.assertIs(owner.settle(), False)
            self.assertIs(owner.physically_retired, retired)
            self.assertEqual(str(owner._failure), "admission")
            self.assertIs(owner.settle(), False)

    def test_unproven_exits_are_never_physical_retirement(self):
        cases = (
            ((CLOSED,), 0),
            ((CLOSED, RETIRED), 1),
            ((CLOSED, RETIRED), 75),
            ((CLOSED, RETIRED), -9),
        )
        for closing, status in cases:
            with self.subTest(closing=closing, status=status):
                self.host = Host(self)
                owner = self.host.started(closing=closing)
                self.host.exit_status = status
                self.assertIs(owner.settle(), False)
                self.assertFalse(owner.physically_retired)
                self.assertFalse(owner._guardian_retirement_proven)
                self.assertTrue(self.host.process.streams[1].closed)
                # Everything is closed by now: one more attempt is no close failure.
                self.assertIs(owner.settle(), False)
                self.assertIsNone(owner._close_debt)

    def test_a_malformed_receipt_blocks_an_otherwise_complete_retirement(self):
        owner = self.host.started(closing=("GARBAGE 0", CLOSED, RETIRED))
        self.assertIs(owner.settle(), False)
        self.assertIs(owner.settle(), False)
        self.assertFalse(owner.physically_retired)
        self.assertTrue(owner.public_receipt()["protocol_debt"])

    def test_debt_blocks_a_retirement_proven_by_the_receipt(self):
        owner = self.host.started()
        owner._protocol_debt = True
        self.assertIs(owner.settle(), False)
        self.assertFalse(owner.physically_retired)

    def test_an_unfinished_final_receipt_is_a_protocol_failure(self):
        owner = self.host.started()

        def cancel():
            self.host.say(CLOSED, RETIRED)
            os.write(self.host.stdout, b"V1")
            self.host.end()

        self.host.replies[b"CANCEL"] = cancel
        self.assertIs(owner.settle(), False)
        self.assertEqual(str(owner._failure), "protocol")
        self.assertEqual(self.host.wait_timeouts, [])

    def test_physical_retirement_with_a_failed_close_is_not_success(self):
        cases = (
            (CLOSED, RETIRED, 74, {}),
            ("OUTGOING_CLOSED 5", RETIRED, 0, {}),
            (CLOSED, "RETIRED 0 1 1 0 0 0 9", 0, {}),
            ("RELAY_CLOSED 5", RETIRED, 0, RELAY),
            ("BOOTSTRAP_CLOSED 5", RETIRED, 0, {"bootstrap": True}),
        )
        for line, final, status, options in cases:
            with self.subTest(line=line, final=final, status=status):
                self.host = Host(self)
                options = dict(options)
                if options.pop("bootstrap", False):
                    options["bootstrap"] = self.bootstrap()
                closing = (line, final) if line.startswith("OUTGOING") else (CLOSED, line, final)
                before = (ROUTE,) if RELAY.items() <= options.items() else ()
                owner = self.host.started(before=before, closing=closing, **options)
                self.host.exit_status = status
                self.assertIs(owner.settle(), False)
                self.assertTrue(owner.physically_retired)
                self.assertEqual(str(owner._failure), "cleanup")
                self.assertIs(owner.settle(), False)

    def test_clean_optional_closures_and_failed_logs_still_succeed(self):
        closing = (CLOSED, "RELAY_CLOSED 0", "BOOTSTRAP_CLOSED 0", "LOGS_CLOSED 28", RETIRED)
        owner = self.host.started(
            before=(ROUTE,),
            closing=closing,
            bootstrap=self.bootstrap(),
            log_directory="/logs",
            **RELAY,
        )
        self.assertTrue(owner.settle())
        self.assertEqual(owner.public_receipt()["log_write_errno"], 28)

    def test_default_guardian_closes_only_after_the_proven_reap(self):
        for closing, status in (((CLOSED, RETIRED), 0), ((CLOSED,), 0)):
            self.host = Host(self)
            owner = self.host.started(outgoing=False, closing=closing)
            owner._default_guardian.events[1:] = []
            self.host.exit_status = status
            proven = closing[-1] == RETIRED
            self.assertIs(owner.settle(), proven)
            closes = [("close", True)] if proven else []
            self.assertEqual(owner._default_guardian.events[1:], closes)
        self.host = Host(self)
        owner = self.host.started(outgoing=False)
        owner._default_guardian.close_error = KeyboardInterrupt()
        self.assertIs(owner.settle(), False)
        self.assertFalse(owner.physically_retired)

    def test_every_stream_close_failure_is_retained_and_the_rest_still_close(self):
        for name in ("stdin", "stdout", "stderr"):
            with self.subTest(stream=name):
                self.host = Host(self)
                owner = self.host.started()
                stream = getattr(self.host.process, name)
                error = KeyboardInterrupt(name)
                setattr(owner.process, name, FailingStream(stream, error))
                self.host.selector_close_error = OSError("later")
                self.assertIs(owner.settle(), False)
                self.assertFalse(owner.physically_retired)
                self.assertFalse(owner._guardian_retirement_proven)
                self.assertIs(owner._close_debt, error)
                self.assertTrue(all(stream.closed for stream in self.host.process.streams))
                self.assertEqual(self.host.selector_closes, 1)

    def test_first_close_failure_wins_over_every_later_one(self):
        owner = self.host.build(outgoing=False)
        first = KeyboardInterrupt("guardian")
        owner._default_guardian.close_error = first
        self.host.selector_close_error = OSError("selector")
        self.assertIs(owner.settle(), False)
        self.assertIs(owner._close_debt, first)
        owner._default_guardian.close_error = OSError("again")
        self.assertIs(owner.settle(), False)
        self.assertIs(owner._close_debt, first)

    def test_first_stream_failure_wins_over_the_next_stream(self):
        owner = self.host.started()
        errors = {name: OSError(name) for name in ("stdout", "stderr")}
        for name, error in errors.items():
            stream = getattr(self.host.process, name)
            setattr(owner.process, name, FailingStream(stream, error))
        self.assertIs(owner.settle(), False)
        self.assertIs(owner._close_debt, errors["stdout"])

    def test_receipt_reports_the_guardian_exit_status(self):
        owner = self.host.started()
        self.assertEqual(self.host.process.pid, GUARDIAN_PID)
        self.assertIsNone(owner.public_receipt()["guardian_status"])
        self.host.exit_status = 74
        owner.settle()
        self.assertEqual(owner.public_receipt()["guardian_status"], 74)


if __name__ == "__main__":
    unittest.main()
