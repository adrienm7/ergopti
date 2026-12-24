# packages/services/ai/tests/macos/unit/python/serve/test_managed_ollama_serve_retirement_mutation.py

"""Pin the serve owner's wait and its one-way retirement."""

import math
import os
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

from managed_ollama_serve_fixture import NOW, ServeCase, subject


class FakeOperation:
    """The part of the image owner that waiting and retiring look at."""

    def __init__(self, journal=None):
        self.journal = [] if journal is None else journal
        self.physically_retired = False
        self.settled = True
        self._retired = self._refused = None
        self._failure = None
        self._eof = set()
        self.log_write_errno = None
        self.receipt = {"refused": 116, "guardian_status": 74}
        self.steps = []
        self.pumped = []

    def settle(self, timeout=15):
        self.journal.append(("settle", timeout))
        if isinstance(self.settled, BaseException):
            raise self.settled
        self.physically_retired = True
        return self.settled

    def public_receipt(self):
        return self.receipt

    def _pump(self, deadline):
        self.pumped.append(deadline)
        self.steps.pop(0)()


def refusing(error):
    def step():
        raise error

    return step


# =============================
# =============================
# ======= 1/ Retirement =======
# =============================
# =============================


class Retirement(ServeCase):
    def stub(self, **owners):
        """An owner whose parts record the order they are given back in."""
        owner = self.owner()
        self.journal = []
        owner.operation = FakeOperation(self.journal)
        for name in ("authority", "bootstrap", "session", "alias"):

            def retire(name=name):
                self.journal.append(name)
                if name in owners:
                    raise owners[name]

            setattr(owner, name, SimpleNamespace(retire=retire, _created=set(), _fds={}))
        owner.source_fd = os.open(self.binary, os.O_RDONLY)
        return owner

    def assert_closed(self, descriptor):
        with self.assertRaises(OSError):
            os.fstat(descriptor)

    def test_a_retired_owner_gives_everything_back(self):
        owner = self.owner().prepare().start()
        descriptor = owner.source_fd
        self.assertIs(owner.retire(5), True)
        self.assert_closed(descriptor)
        self.assertEqual([file.name for file in self.target.iterdir()], ["ollama"])
        self.assertEqual(list(owner.session.directory.iterdir()), [])
        with self.refuses("state"):
            owner.start()

    def test_the_guardian_settles_first_under_the_one_retirement_clock(self):
        owner = self.stub()
        self.assertIs(owner.retire(7), True)
        self.assertEqual(
            self.journal, [("settle", 7.0), "authority", "bootstrap", "session", "alias"]
        )
        # A second call cannot renew the clock and never waits a negative time
        for elapsed, left in ((3, 4.0), (9, 0)):
            self.clock.now = NOW + elapsed
            self.journal.clear()
            self.assertIs(owner.retire("ignored"), True)
            self.assertEqual(self.journal[0], ("settle", left))

    def test_an_owner_holding_nothing_retires(self):
        owner = self.owner()
        self.assertIs(owner.retire(1), True)
        self.assertEqual(owner._retirement_deadline, NOW + 1)

    def test_the_first_retirement_needs_a_positive_time(self):
        for timeout in (0, -1, math.nan, math.inf, True, "5", None):
            owner = self.owner()
            with self.subTest(timeout=timeout), self.refuses("protocol"):
                owner.retire(timeout)
            self.assertIsNone(owner._retirement_deadline)
        self.assertTrue(self.owner().retire(0.5))

    def test_the_caller_is_released_once(self):
        owner = self.owner()
        owner._caller_input = Mock()
        owner.retire(5)
        owner.retire(5)
        owner._caller_input.detach.assert_called_once_with()

    def test_a_live_guardian_keeps_every_name_and_the_source(self):
        failure = OSError("settle")
        for settled, debt in ((False, None), (failure, failure)):
            owner = self.stub()
            owner.operation.settled = settled
            # A settlement that raised proves nothing, whatever the flag says
            owner.operation.physically_retired = debt is not None
            if debt is None:
                owner.operation.settle = lambda timeout: self.journal.append("pending")
            with self.subTest(settled=settled):
                self.assertIs(owner.retire(5), False)
                self.assertEqual(len(self.journal), 1)
                self.assertIs(owner._cleanup_debt, debt)
                self.assertIsNotNone(os.fstat(owner.source_fd))

    def test_a_guardian_that_refused_names_its_status(self):
        for settled in (False, 1):
            owner = self.stub()
            owner.operation.settled = settled
            owner.operation._failure = KeyError()
            with self.subTest(settled=settled):
                self.assertIs(owner.retire(5), False)
                debt = owner._cleanup_debt
                self.assertIsInstance(debt, subject.ServeRefusal)
                self.assertEqual(str(debt), "cleanup")
                self.assertIs(debt.primary, owner.operation._failure)
                self.assertEqual(debt.facts, {"guardian_refused": 116, "guardian_status": 74})
                # The guardian is gone: the names and the source are given back
                self.assertEqual(self.journal[1:], ["authority", "bootstrap", "session", "alias"])
                self.assertIsNone(owner.source_fd)

    def test_the_first_debt_is_never_replaced(self):
        first = ValueError("first")
        failing = {name: OSError(name) for name in ("authority", "bootstrap", "session", "alias")}
        owner = self.stub(**failing)
        self.assertIs(owner.retire(5), False)
        self.assertIs(owner._cleanup_debt, failing["authority"])
        self.assertEqual(self.journal[1:], list(failing))
        for settled in (False, OSError("settle")):
            owner = self.stub()
            owner.operation.settled = settled
            owner._cleanup_debt = first
            with self.subTest(settled=settled):
                self.assertIs(owner.retire(5), False)
                self.assertIs(owner._cleanup_debt, first)

    def test_a_held_alias_keeps_the_source(self):
        for name, value in (("_created", {"image"}), ("_fds", {"image": 1})):
            owner = self.stub()
            setattr(owner.alias, name, value)
            descriptor = owner.source_fd
            with self.subTest(held=name):
                self.assertIs(owner.retire(5), False)
                self.assertIsNotNone(os.fstat(descriptor))
                self.assertEqual(owner.source_fd, descriptor)
                self.assertIsNone(owner._cleanup_debt)
                setattr(owner.alias, name, type(value)())
                self.assertIs(owner.retire(5), True)
                self.assert_closed(descriptor)

    def test_the_source_is_closed_without_an_alias_and_only_once(self):
        first, failure = ValueError("first"), OSError("close")
        for debt in (None, first):
            owner = self.stub()
            owner.alias = None
            owner._cleanup_debt = debt
            descriptor = owner.source_fd
            with (
                self.subTest(debt=debt),
                patch.object(os, "close", side_effect=failure) as close,
            ):
                self.assertIs(owner.retire(5), False)
                self.assertIs(owner.retire(5), False)
                close.assert_called_once_with(descriptor)
            self.assertIs(owner._cleanup_debt, debt or failure)
            self.assertIsNone(owner.source_fd)
            os.close(descriptor)

    def test_an_open_helper_is_closed_before_the_guardian_is_asked(self):
        owner = self.stub()
        owner._api_ready = True
        close = Mock(side_effect=lambda: owner._api_responses[1].update(closed=True))
        done = Mock()
        owner._api_responses = [{"closed": True, "close": done}, {"closed": False, "close": close}]
        self.assertIs(owner.retire(5), True)
        close.assert_called_once_with()
        done.assert_not_called()
        self.assertIs(owner._api_ready, False)

    def test_a_helper_of_uncertain_state_blocks_the_retirement(self):
        first, failure = ValueError("first"), OSError("close")
        for debt, error in ((None, None), (None, failure), (first, failure)):
            owner = self.stub()
            owner._cleanup_debt = debt
            owner._api_responses = [{"closed": False, "close": Mock(side_effect=error)}]
            with self.subTest(debt=debt, error=error):
                self.assertIs(owner.retire(5), False)
                self.assertEqual(self.journal, [])
                self.assertIs(owner._cleanup_debt, debt or error)

    def test_an_acquisition_in_progress_blocks_the_retirement(self):
        owner = self.stub()
        owner._api_acquiring = True
        self.assertIs(owner.retire(5), False)
        self.assertEqual(self.journal, [])


# ==========================
# ==========================
# ======= 2/ Waiting =======
# ==========================
# ==========================


class Waiting(ServeCase):
    def waiting(self, *steps, **options):
        owner = self.owner(**options)
        owner.operation = FakeOperation()
        owner.operation.steps = list(steps)
        return owner

    def finish(self, owner, status=0):
        return lambda: setattr(owner.operation, "_retired", (status, (0, 0, 0)))

    def test_the_status_of_the_daemon_is_returned_after_its_retirement(self):
        owner = self.waiting()
        owner.operation.steps = [lambda: None, self.finish(owner, 143)]
        self.assertEqual(owner.wait(7), 143)
        self.assertEqual(owner.operation.pumped, [NOW + 1, NOW + 1])
        self.assertEqual(owner.operation.journal, [("settle", 7.0)])

    def test_a_quiet_second_is_no_failure(self):
        owner = self.waiting()
        quiet = refusing(subject.OWNER.ImageRefusal("deadline"))
        owner.operation.steps = [quiet, quiet, self.finish(owner, 5)]
        self.assertEqual(owner.wait(7), 5)

    def test_another_refusal_of_the_guardian_ends_the_wait(self):
        failure = subject.OWNER.ImageRefusal("protocol")
        owner = self.waiting(refusing(failure))
        with self.assertRaises(subject.OWNER.ImageRefusal) as caught:
            owner.wait(7)
        self.assertIs(caught.exception, failure)
        self.assertEqual(owner.operation.journal, [])

    def test_a_refused_or_cancelled_daemon_reports_the_refusal_status(self):
        owner = self.waiting()
        owner.operation._refused = 116
        self.assertEqual(owner.wait(7), 78)
        self.assertEqual(owner.operation.journal, [("settle", 7.0)])
        cancelled = self.waiting()
        cancelled.operation.steps = [lambda: setattr(cancelled, "cancelled", True)]
        self.assertEqual(cancelled.wait(7), 78)

    def test_the_caller_is_asked_before_each_pump(self):
        owner = self.waiting()
        owner._caller_input = Mock(**{"probe.side_effect": subject.ServeRefusal("cancelled")})
        with self.refuses("cancelled"):
            owner.wait(7)
        self.assertEqual(owner.operation.pumped, [])

    def test_a_silent_end_of_the_guardian_is_a_protocol_error(self):
        owner = self.waiting()
        owner.operation.steps = [lambda: owner.operation._eof.add("stdout")]
        with self.refuses("protocol"):
            owner.wait(7)
        owner = self.waiting()

        def both():
            owner.operation._eof.add("stdout")
            self.finish(owner, 6)()

        owner.operation.steps = [both]
        self.assertEqual(owner.wait(7), 6)
        owner = self.waiting()
        owner.operation.steps = [
            lambda: owner.operation._eof.add("stderr"),
            self.finish(owner, 4),
        ]
        self.assertEqual(owner.wait(7), 4)

    def test_an_unfinished_retirement_hides_the_status(self):
        owner = self.waiting(log_directory="/logs")
        owner.operation._retired = (0, ())
        owner.operation.settled = False
        self.assertEqual(owner.wait(7), 78)

    def test_only_a_requested_log_can_fail_the_wait(self):
        for options, errno, refused in (
            ({"log_directory": "/logs"}, 28, True),
            ({"log_directory": "/logs"}, None, True),
            ({"log_directory": "/logs"}, 0, False),
            ({}, None, False),
        ):
            owner = self.waiting(**options)
            owner.operation._retired = (3, ())
            owner.operation.log_write_errno = errno
            with self.subTest(options=options, errno=errno):
                if refused:
                    with self.refuses("logging"):
                        owner.wait(7)
                    self.assertTrue(owner.operation.physically_retired)
                else:
                    self.assertEqual(owner.wait(7), 3)


if __name__ == "__main__":
    unittest.main()
