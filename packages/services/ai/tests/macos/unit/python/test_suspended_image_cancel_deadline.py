# ai/tests/macos/unit/python/test_suspended_image_cancel_deadline.py
"""The guardian owner: a cancellation that cannot be sent in time keeps the debt.

Root cause: settle() asked for the cancellation outside its refusal handling, and
checked the deadline before the first write. An expired deadline, a full pipe or a
malformed line read meanwhile escaped as an exception, which the caller records as
a permanent cleanup failure instead of a retirement still to be proven.
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from suspended_image_cases import CLOSED, RETIRED, OwnerCase
    from suspended_image_host import Host
finally:
    sys.path.pop(0)


# ===============================
# ===============================
# ======= 1/ Cancellation =======
# ===============================
# ===============================


class CancelDeadline(OwnerCase):
    def silent(self):
        """A started owner whose guardian does not answer CANCEL yet."""
        owner = self.host.started()
        self.host.replies[b"CANCEL"] = lambda: None
        self.host.writes.clear()
        return owner

    def keeps_debt(self, owner):
        """The guardian saw its input end, and nothing claims it retired."""
        self.assertTrue(self.host.process.streams[0].closed)
        self.assertFalse(self.host.process.streams[1].closed)
        self.assertFalse(owner.physically_retired)
        self.assertFalse(owner._guardian_retirement_proven)
        self.assertEqual(self.host.selector_closes, 0)

    def retires_later(self, owner):
        self.host.say(CLOSED, RETIRED)
        self.host.end()
        self.assertIs(owner.settle(timeout=1), True)
        self.assertTrue(owner.physically_retired)

    def test_no_time_left_still_asks_and_keeps_the_debt(self):
        for timeout in (0, -1):
            with self.subTest(timeout=timeout):
                self.host = Host(self)
                owner = self.silent()
                self.assertIs(owner.settle(timeout=timeout), False)
                self.assertEqual(self.host.writes, [b"CANCEL\n"])
                self.keeps_debt(owner)
                self.assertIs(owner.settle(timeout=timeout), False)
                self.assertEqual(self.host.writes, [b"CANCEL\n"])
                self.retires_later(owner)

    def test_a_full_pipe_keeps_the_debt_until_the_deadline(self):
        for timeout in (0, 0.125):
            with self.subTest(timeout=timeout):
                self.host = Host(self)
                owner = self.silent()
                self.host.write_script = [BlockingIOError() for _ in range(20)]
                before = self.host.now
                self.assertIs(owner.settle(timeout=timeout), False)
                self.assertAlmostEqual(self.host.now, before + timeout)
                self.keeps_debt(owner)
                self.retires_later(owner)

    def test_a_partial_write_is_completed_without_repeating_a_byte(self):
        owner = self.host.started()
        self.host.writes.clear()
        self.host.write_script = [3, BlockingIOError()]
        self.assertIs(owner.settle(timeout=1), True)
        self.assertEqual(self.host.writes, [b"CANCEL\n", b"CEL\n", b"CEL\n"])

    def test_a_partial_write_without_time_left_keeps_the_debt(self):
        owner = self.silent()
        self.host.write_script = [3]
        self.assertIs(owner.settle(timeout=0), False)
        self.assertEqual(self.host.writes, [b"CANCEL\n"])
        self.keeps_debt(owner)
        self.retires_later(owner)

    def test_a_malformed_line_read_while_sending_is_never_a_success(self):
        owner = self.silent()
        self.host.write_script = [BlockingIOError(), BlockingIOError()]
        self.host.say("GARBAGE 0", CLOSED, RETIRED)
        self.host.end()
        self.assertIs(owner.settle(timeout=1), False)
        self.assertTrue(self.host.process.streams[0].closed)
        self.assertTrue(owner.public_receipt()["protocol_debt"])
        self.assertEqual(str(owner._failure), "protocol")
        self.assertIs(owner.settle(timeout=1), False)
        self.assertFalse(owner.physically_retired)
        self.assertFalse(owner._guardian_retirement_proven)

    def test_a_pipe_that_accepts_nothing_keeps_the_debt(self):
        owner = self.silent()
        self.host.write_script = [0, 0]
        self.assertIs(owner.settle(timeout=0.125), False)
        self.keeps_debt(owner)
        self.retires_later(owner)

    def test_an_expired_startup_still_sends_nothing(self):
        owner = self.silent()
        self.refuses("deadline", owner._send, b"ACTIVATE\n", self.host.now)
        self.assertEqual(self.host.writes, [])


if __name__ == "__main__":
    unittest.main()
