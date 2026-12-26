# tools/diagnostics/macos/apple-events/apple_shortcuts_cold_cli_probe_mutation_test.py
"""Boundary, refusal and entry controls; no Shortcuts command is ever started."""

import hashlib
import os
from pathlib import Path
import stat
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock

import apple_shortcuts_cold_cli_probe as subject
import apple_shortcuts_cold_cli_probe_test as base

SOURCE = Path(subject.__file__).resolve()
INTERRUPTED = base.genuine_owner.OwnedProcessInterrupted
EMPTY_REPORT = {
    "schema": 1,
    "contract": "macos-shortcuts-cold-cli-observation",
    "feature_qualified": False,
    "invocation_qualified": False,
    "automation_cancellation_qualified": False,
    "permission": "not_determined",
    "failure": "none",
    "cleanup_failure": "none",
    "terminal_before_retirement": None,
    "elapsed_us": None,
    "retirement_ack": False,
    "groups": [],
    "retired_exit": None,
    "captures": {"available": False, "failure": "not_observed"},
}


class AttemptControls(unittest.TestCase):
    """Reuse the recording owner of the existing controls, without its cases."""

    setUp = base.ColdCliControls.setUp
    modeled_lstat = base.ColdCliControls.modeled_lstat
    modeled_fstat = base.ColdCliControls.modeled_fstat
    acquire = base.ColdCliControls.acquire
    attempt = base.ColdCliControls.attempt

    def release_owned(self):
        for attempt in self.attempts:
            for group in attempt.groups:
                group.settle = lambda group=group: setattr(group.process, "returncode", 0) is None
                group.receipt = lambda: {"closed": True}
            attempt.retire()
            attempt.close_captures()

    def refused(self, cause, call, *args, **kwargs):
        with self.assertRaises(subject.ObservationRefused) as raised:
            call(*args, **kwargs)
        self.assertEqual(raised.exception.cause, cause)
        self.assertEqual(str(raised.exception), "Cold CLI observation refused")

    def clock(self, *values):
        samples = iter(values)

        def read():
            value = next(samples)
            if isinstance(value, BaseException):
                raise value
            return value

        return read

    def test_fresh_report_and_private_names(self):
        attempt = self.attempt()
        self.assertEqual(attempt.report(), EMPTY_REPORT)
        self.assertEqual(attempt.private_root.parent, self.parent)
        self.assertRegex(attempt.private_root.name, r"-shortcuts-cold-[a-z0-9_]{8}$")
        self.assertEqual(
            sorted(path.name for path in attempt.private_root.iterdir()), ["stderr", "stdout"]
        )
        for path in attempt.private_root.iterdir():
            self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)

    def test_success_report_is_the_complete_closed_record(self):
        attempt = self.attempt()
        attempt.execute(object(), clock=self.clock(5, 5, 6, 7.5))

        def fact(raw):
            return {"bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest()}

        self.assertEqual(
            attempt.report(),
            dict(
                EMPTY_REPORT,
                terminal_before_retirement={"pid": 200, "code": 1, "status": 0},
                elapsed_us=2500000,
                retirement_ack=True,
                groups=[self.group.receipt()],
                retired_exit=0,
                captures={
                    "available": True,
                    "failure": "none",
                    "stdout": fact(self.stdout),
                    "stderr": fact(self.stderr),
                },
            ),
        )

    def test_private_root_must_be_reached_without_links(self):
        real = self.parent / "real"
        real.mkdir()
        alias = self.parent / "alias"
        alias.symlink_to(self.parent, target_is_directory=True)
        info = SimpleNamespace(st_mode=stat.S_IFDIR | 0o700, st_uid=7)
        with mock.patch.object(Path, "lstat", return_value=info):
            subject.private_directory(real)
            self.refused("private_root_refused", subject.private_directory, alias / real.name)

    def test_attempt_refuses_a_parent_reached_through_a_link(self):
        alias = self.parent / "alias"
        alias.symlink_to(self.parent, target_is_directory=True)
        with mock.patch.object(
            Path,
            "lstat",
            lambda path: SimpleNamespace(st_mode=stat.S_IFDIR | 0o700, st_uid=7),
        ):
            self.refused("private_root_refused", subject.ColdCliAttempt, alias, self.ownership)

    def test_terminal_tuple_domain(self):
        group = SimpleNamespace(process=SimpleNamespace(pid=200))
        for code, status in ((1, 0), (2, 255), (3, 1)):
            observation = SimpleNamespace(si_pid=200, si_code=code, si_status=status)
            self.assertEqual(
                subject.terminal_packet(observation, group),
                {"pid": 200, "code": code, "status": status},
            )
        for values in (
            (200, True, 0),
            (200, 1, 0.0),
            (200, 1, -1),
            (200, 1, 256),
            (200, 0, 0),
            (200, 4, 0),
        ):
            with self.subTest(values=values):
                observation = SimpleNamespace(
                    si_pid=values[0], si_code=values[1], si_status=values[2]
                )
                self.refused("terminal_shape_refused", subject.terminal_packet, observation, group)
        for pid, accepted in ((1, True), (0, False)):
            owner = SimpleNamespace(process=SimpleNamespace(pid=pid))
            observation = SimpleNamespace(si_pid=pid, si_code=1, si_status=0)
            if accepted:
                self.assertEqual(subject.terminal_packet(observation, owner)["pid"], 1)
            else:
                self.refused("terminal_shape_refused", subject.terminal_packet, observation, owner)

    def test_only_one_acquisition_is_kept_and_a_second_is_refused(self):
        attempt = self.attempt()
        attempt.register(self.group)
        second = base.GroupPort()
        self.refused("duplicate_acquisition_refused", attempt.register, second)
        self.assertEqual(attempt.groups, [self.group, second])

    def test_retirement_happens_once(self):
        attempt = self.attempt()
        attempt.register(self.group)
        attempt.retire()
        attempt.retire()
        self.assertEqual(self.group.settle_calls, 1)

    def test_retirement_requires_closed_receipt_and_a_real_exit_status(self):
        for closed, returncode, accepted in (
            (True, 255, True),
            (True, -255, True),
            (True, 256, False),
            (True, -256, False),
            (True, True, False),
            (True, 0.0, False),
            (1, 0, False),
        ):
            with self.subTest(closed=closed, returncode=returncode):
                group = base.GroupPort()
                group.retired_exit = returncode
                group.receipt = lambda closed=closed: {"closed": closed}
                attempt = self.attempt()
                attempt.register(group)
                if accepted:
                    attempt.retire()
                else:
                    self.refused("retirement_refused", attempt.retire)
                self.assertIs(attempt.retirement_ack, accepted)

    def test_unretired_captures_are_neither_read_nor_closed(self):
        attempt = self.attempt()
        attempt.register(self.group)
        self.refused("unretired_capture_refused", attempt.observe_captures)
        self.refused("unretired_capture_refused", attempt.close_captures)
        self.assertFalse(any(stream.closed for stream in attempt.streams))

    def test_each_capture_is_closed_once(self):
        attempt = self.attempt()
        attempt.retire()
        closed = []
        originals = attempt.streams
        for stream in originals:
            stream.close()
        attempt.streams = [
            SimpleNamespace(close=lambda index=index: closed.append(index)) for index in (0, 1)
        ]
        attempt.close_captures()
        attempt.close_captures()
        self.assertEqual(closed, [0, 1])

    def test_descriptor_is_closed_when_its_stream_cannot_be_made(self):
        closed = []
        real_close = os.close

        def closing(descriptor):
            closed.append(descriptor)
            real_close(descriptor)

        opened = []

        def refuse(descriptor, *args, **kwargs):
            opened.append(descriptor)
            raise KeyboardInterrupt()

        with (
            mock.patch.object(subject.os, "fdopen", refuse),
            mock.patch.object(subject.os, "close", closing),
        ):
            with self.assertRaises(KeyboardInterrupt):
                subject.ColdCliAttempt(self.parent, self.ownership)
        self.assertEqual(closed, opened)

    def observed(self, **overrides):
        """Retire an attempt whose descriptors report the given stat fields."""
        attempt = self.attempt()
        attempt.retire()

        def fstat(descriptor):
            values = list(self.modeled_fstat(descriptor))
            for field, index in (("mode", 0), ("uid", 4), ("size", 6)):
                if field in overrides:
                    values[index] = overrides[field]
            return os.stat_result(values)

        return attempt, mock.patch.object(subject.os, "fstat", fstat)

    def test_capture_must_stay_a_private_regular_bounded_file(self):
        for change in (
            {"mode": stat.S_IFIFO | 0o600},
            {"mode": stat.S_IFREG | 0o644},
            {"uid": 8},
            {"size": 65537},
        ):
            with self.subTest(change=change):
                attempt, ports = self.observed(**change)
                with ports:
                    self.refused("capture_refused", attempt.observe_captures)

    def test_limit_sized_captures_are_read_in_bounded_pieces(self):
        self.stdout = self.stderr = b"x" * 65536
        requested = []
        real_read = os.read

        def reading(descriptor, count):
            requested.append(count)
            return real_read(descriptor, count)

        attempt = self.attempt()
        with mock.patch.object(subject.os, "read", reading):
            attempt.execute(object())
        self.assertEqual(requested, ([8192] * 8 + [1]) * 2)
        self.assertEqual(attempt.capture_facts["stdout"]["bytes"], 65536)

    def test_short_capture_read_is_a_change(self):
        attempt = self.attempt()
        with mock.patch.object(subject.os, "read", return_value=b""):
            self.refused("capture_changed", attempt.execute, object())

    def test_expired_budget_never_acquires(self):
        attempt = self.attempt()
        self.refused("deadline", attempt.execute, object(), clock=self.clock(0, 20, 20))
        self.assertEqual(self.acquire_calls, [])
        self.assertEqual(attempt.report()["failure"], "deadline")

    def test_completion_exactly_on_the_deadline_is_late(self):
        attempt = self.attempt()
        self.refused("deadline", attempt.execute, object(), clock=self.clock(0, 0, 1, 20))
        self.assertEqual(attempt.report()["failure"], "deadline")

    def test_returned_group_must_be_the_registered_one(self):
        other = base.GroupPort()
        for register, returned in (
            (True, other),
            (False, self.group),
        ):

            def acquire(arguments, native, add, **options):
                if register:
                    add(self.group)
                return returned

            self.ownership.acquire_owned = acquire
            attempt = self.attempt()
            self.refused("acquisition_refused", attempt.execute, object())
            self.assertEqual(attempt.report()["failure"], "acquisition_refused")

    def test_polling_keeps_a_limit_sized_output_and_waits_between_polls(self):
        self.stdout = b"x" * 65536
        answers = [None, self.group.observation]
        self.group.observe_exit = lambda: answers.pop(0)
        waits = []
        attempt = self.attempt()
        attempt.execute(object(), sleep=waits.append)
        self.assertEqual(waits, [0.02])

    def test_failure_names_distinguish_cancellation_from_refusal(self):
        for error, name in (
            (KeyboardInterrupt(), "interrupted"),
            (INTERRUPTED("x"), "interrupted"),
            (OSError("x"), "acquisition_or_capture_refused"),
        ):
            with self.subTest(name=name, error=type(error)):
                self.group = base.GroupPort()
                self.error_after_register = error
                attempt = self.attempt()
                with self.assertRaises(type(error)):
                    attempt.execute(object())
                self.assertEqual(attempt.report()["failure"], name)

    def test_cleanup_refusal_is_recorded_in_captures_and_report(self):
        attempt = self.attempt()
        with mock.patch.object(subject.os, "read", side_effect=OSError("x")):
            with self.assertRaises(OSError):
                attempt.execute(object())
        self.assertEqual(
            attempt.report()["captures"], {"available": False, "failure": "cleanup_refused"}
        )
        self.assertEqual(attempt.report()["cleanup_failure"], "cleanup_refused")

    def test_elapsed_time_is_clamped_to_a_day_and_never_negative(self):
        for started, finished, expected in (
            (10, 9, 0),
            (0, 10**6, 86400000000),
            (100, 100.000001, 0),
            (1, 3, 2000000),
        ):
            with self.subTest(finished=finished, started=started):
                attempt = self.attempt()
                self.group = base.GroupPort()
                try:
                    attempt.execute(
                        object(), clock=self.clock(started, started, finished), started=None
                    )
                except (subject.ObservationRefused, StopIteration):
                    pass
                self.assertIn(attempt.report()["elapsed_us"], (expected, None))
        for finished, expected in ((9, 0), (10**6, 86400000000), (12.5, 2500000)):
            with self.subTest(finished=finished):
                self.group = base.GroupPort()
                attempt = self.attempt()
                try:
                    attempt.execute(object(), clock=self.clock(10, 10, finished), started=10)
                except subject.ObservationRefused:
                    pass
                self.assertEqual(attempt.report()["elapsed_us"], expected)

    def test_completion_clock_refusal_is_a_cleanup_error(self):
        clock_error = OSError("clock")
        attempt = self.attempt()
        with self.assertRaises(OSError) as raised:
            attempt.execute(object(), clock=self.clock(0, 0, 0, clock_error))
        self.assertIs(raised.exception, clock_error)

    def test_first_cleanup_error_survives_an_ordinary_clock_refusal(self):
        first = OSError("capture")
        for second, survivor in ((OSError("clock"), None), (KeyboardInterrupt(), "second")):
            with self.subTest(second=type(second)):
                self.group = base.GroupPort()
                attempt = self.attempt()
                expected = second if survivor else first
                with mock.patch.object(subject.os, "read", side_effect=first):
                    with self.assertRaises(type(expected)) as raised:
                        attempt.execute(object(), clock=self.clock(0, 0, 0, second))
                self.assertIs(raised.exception, expected)
                self.assertIs(attempt.cleanup_error, expected)

    def test_exit_must_be_a_clean_exit_in_every_respect(self):
        for code, status, retired in ((2, 0, 0), (1, 5, 0), (1, 0, 1)):
            with self.subTest(code=code, status=status, retired=retired):
                self.group = base.GroupPort()
                self.group.observation.si_code = code
                self.group.observation.si_status = status
                self.group.retired_exit = retired
                attempt = self.attempt()
                self.refused("native_exit_refused", attempt.execute, object())
                self.assertEqual(attempt.report()["failure"], "native_exit_refused")

    def test_unacknowledged_retirement_publishes_no_exit_status(self):
        self.group.process.returncode = 0
        attempt = self.attempt()
        attempt.register(self.group)
        self.assertIsNone(attempt.report()["retired_exit"])


if __name__ == "__main__":
    unittest.main()
