#!/usr/bin/env python3
# tools/diagnostics/macos/xctest/tests/vhd_daemon_report_xctest_receiver_run_mutation_test.py
"""Retirement and the whole receiving run of vhd_daemon_report_xctest_receiver.py.

Swift and the macOS process owner are fakes: no native receiving happens here.
"""

import hashlib
import json
import os
import signal
import subprocess
import threading
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import vhd_daemon_report_xctest_receiver as subject
from vhd_daemon_report_mutation_support import (
    CATALOGUE_BYTES,
    SHA,
    frame,
    temporary,
    transcript,
)


class Owner:
    def __init__(self, settles=(True,), process=None):
        self.answers = list(settles)
        self.reaped = False
        self.process = process
        self.timeouts = []

    def settle(self, timeout=1):
        self.timeouts.append(timeout)
        answer = self.answers.pop(0)
        if isinstance(answer, BaseException):
            raise answer
        if answer is True:
            self.reaped = True
        return answer


class Retirement(unittest.TestCase):
    def retire(self, owners, **options):
        output = temporary(self)
        with mock.patch.object(subject.time, "sleep") as sleep:
            clean = subject.retire_registered(owners, output, **options)
        return clean, sleep.call_args_list, output / "pending-retirement.json"

    def test_an_immediate_reap_is_clean_and_leaves_nothing(self):
        owner = Owner()
        clean, sleeps, debt = self.retire([owner])
        self.assertEqual((clean, sleeps, owner.timeouts), (True, [], [1]))
        self.assertFalse(debt.exists())

    def test_a_reaped_owner_is_not_settled_again(self):
        done = Owner(())
        done.reaped = True
        self.assertIs(self.retire([done, Owner()])[0], True)

    def test_a_previous_refusal_stays_refused(self):
        self.assertIs(self.retire([Owner()], previous_refusal=True)[0], False)

    def test_refusals_and_errors_are_retried_and_remembered(self):
        for first in (False, KeyboardInterrupt()):
            clean, sleeps, debt = self.retire([Owner((first, first, True))])
            self.assertFalse(clean)
            self.assertEqual(sleeps, [mock.call(0.05)] * 2)
            self.assertTrue(debt.read_text().endswith("}\n"))

    def test_an_interrupted_pause_or_unwritable_debt_is_a_refusal(self):
        output = temporary(self)

        class Late(Owner):
            def settle(self, timeout=1):
                self.timeouts.append(timeout)
                self.reaped = len(self.timeouts) == 2
                return True

        with mock.patch.object(subject.time, "sleep", side_effect=KeyboardInterrupt):
            self.assertIs(subject.retire_registered([Late()], output), False)
        with mock.patch.object(subject.time, "sleep"):
            self.assertIs(subject.retire_registered([Late()], output / "absent"), False)


class Interrupted(Exception):
    pass


class Receiving(unittest.TestCase):
    """The whole receiver with a fake SwiftPM child behind a real pipe."""

    def setUp(self):
        self.root = temporary(self)
        path = self.root / subject.CATALOGUE
        path.parent.mkdir(parents=True)
        path.write_bytes(CATALOGUE_BYTES)
        self.output = self.root / "out"
        self.spawn = {}
        self.signals = []

    def receive(self, *, log=None, returncode=0, exits_after=1, settles=(True,), after=None,
                environment=None, architecture="arm64", on_exit=None, keep_open=False,
                sources=None):  # fmt: skip
        reader, writer = os.pipe()
        data = transcript() if log is None else log
        handle = os.fdopen(writer, "wb")
        pipe = os.fdopen(reader, "rb")
        self.addCleanup(pipe.close)
        self.addCleanup(handle.close)
        process = SimpleNamespace(stdout=pipe, returncode=None)
        owner = Owner(settles, process)
        observed, threads = [], []

        def observe_exit():
            observed.append(1)
            if on_exit:
                on_exit()
            if len(observed) < exits_after or any(thread.is_alive() for thread in threads):
                return None
            for thread in threads:
                thread.join(0.2)
            if not keep_open and not any(thread.is_alive() for thread in threads):
                handle.close()
            process.returncode = returncode
            return returncode

        owner.observe_exit = observe_exit

        def acquire(command, native, register, **options):
            self.spawn.update(command=command, native=native, options=options)

            def write():
                handle.write(data)
                handle.flush()

            # More than one pipe buffer must be written while the receiver drains.
            if len(data) > 32768:
                writer_thread = threading.Thread(target=write, daemon=True)
                writer_thread.start()
                threads.append(writer_thread)
            else:
                write()
            register(owner)
            return owner

        ownership = SimpleNamespace(
            NativeProcessGroups=lambda: "native",
            OwnedProcessInterrupted=Interrupted,
            acquire_owned=acquire,
        )
        frames = iter(sources or [frame(), after or frame()])

        def source_frame(sha):
            value = next(frames)
            if isinstance(value, BaseException):
                raise value
            return value

        self.owner, self.pipe = owner, pipe
        with (
            mock.patch.object(subject, "ROOT", self.root),
            mock.patch.object(subject, "source_frame", source_frame),
            mock.patch.object(subject, "ownership_module", return_value=ownership),
            mock.patch.object(subject.sys, "platform", "darwin"),
            mock.patch.object(subject.platform, "machine", return_value=architecture),
            mock.patch.object(subject.time, "sleep"),
            mock.patch.dict(subject.os.environ, environment or {}, clear=True),
        ):
            return subject.receive(SHA, architecture, self.output)

    def test_a_complete_run_writes_its_evidence(self):
        handlers = {s: signal.getsignal(s) for s in (signal.SIGTERM, signal.SIGINT)}
        verdict = self.receive()
        self.assertTrue(verdict["passed"], verdict)
        self.assertEqual(verdict["log_bytes"], len(transcript()))
        self.assertEqual(verdict["log_sha256"], hashlib.sha256(transcript()).hexdigest())
        self.assertFalse(verdict["retirement_refused"])
        self.assertEqual((self.output / "xctest.log").read_bytes(), transcript())
        self.assertEqual(json.loads((self.output / "verdict.json").read_text()), verdict)
        for name in ("source-before.json", "source-after.json"):
            self.assertEqual(json.loads((self.output / name).read_text()), frame())
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o700)
        self.assertEqual(
            self.spawn["command"],
            [
                "/usr/bin/swift", "test", "--package-path", str(self.root / subject.PACKAGE),
                "--scratch-path", str(self.output / "swift-build"), "--configuration", "debug",
                "--arch", "arm64", "--filter", subject.FILTER,
            ],
        )  # fmt: skip
        self.assertEqual(self.spawn["native"], "native")
        self.assertEqual(
            self.spawn["options"],
            {"cwd": self.root, "stdout": subprocess.PIPE, "stderr": subprocess.STDOUT},
        )
        self.assertTrue(self.pipe.closed)
        self.assertEqual({s: signal.getsignal(s) for s in handlers}, handlers)

    def test_a_long_log_is_drained_while_running_and_after_exit(self):
        log = b"x" * 200000 + b"\n" + transcript()
        verdict = self.receive(log=log, exits_after=3)
        self.assertTrue(verdict["passed"], verdict)
        self.assertEqual((self.output / "xctest.log").read_bytes(), log)

    def test_a_failing_swift_status_is_reported(self):
        verdict = self.receive(returncode=1)
        self.assertEqual((verdict["passed"], verdict["swift_status"]), (False, 1))

    def test_a_pipe_left_open_is_not_a_complete_capture(self):
        verdict = self.receive(keep_open=True)
        self.assertIsNone(verdict["capture_status"])
        self.assertTrue(verdict["retired"])

    def test_the_execution_and_capture_bounds_are_enforced(self):
        with mock.patch.object(subject, "EXECUTION_SECONDS", -1):
            verdict = self.receive(exits_after=10**9, settles=(True,))
        self.assertIsNone(verdict["capture_status"])
        self.assertFalse(verdict["passed"])
        self.assertTrue(verdict["retired"])
        self.assertFalse(verdict["retirement_refused"])

    def test_an_oversized_capture_is_refused(self):
        with mock.patch.object(subject, "MAX_LOG_BYTES", 100):
            verdict = self.receive()
        self.assertIsNone(verdict["capture_status"])
        self.assertEqual(verdict["log_bytes"], 0)

    def test_a_first_settlement_that_refuses_or_raises_is_remembered(self):
        for first in (False, RuntimeError("x")):
            with self.subTest(first=first):
                self.output = self.root / f"out-{type(first).__name__}"
                verdict = self.receive(settles=(first, True))
                self.assertTrue(verdict["retired"])
                self.assertTrue(verdict["retirement_refused"])
                self.assertIsNone(verdict["capture_status"])

    def test_a_signal_during_the_run_interrupts_and_still_retires(self):
        for number in (signal.SIGTERM, signal.SIGINT):
            with self.subTest(number=number):
                self.output = self.root / f"out-{number}"
                previous = signal.getsignal(number)
                verdict = self.receive(
                    on_exit=lambda number=number: signal.raise_signal(number), exits_after=2
                )
                self.assertFalse(verdict["passed"])
                self.assertTrue(verdict["retired"])
                self.assertEqual(signal.getsignal(number), previous)

    def test_a_signal_during_retirement_is_ignored(self):
        original, seen = Owner.settle, []

        def settle(owner, timeout=1):
            seen.append((signal.getsignal(signal.SIGTERM), signal.getsignal(signal.SIGINT)))
            return original(owner, timeout)

        previous = signal.getsignal(signal.SIGTERM)
        with (
            mock.patch.object(subject, "EXECUTION_SECONDS", -1),
            mock.patch.object(Owner, "settle", settle),
        ):
            self.assertTrue(self.receive(exits_after=10**9)["retired"])
        self.assertEqual(seen, [(signal.SIG_IGN, signal.SIG_IGN)])
        self.assertEqual(signal.getsignal(signal.SIGTERM), previous)

    def test_a_source_that_cannot_be_read_again_refuses(self):
        for error in (OSError(), ValueError(), RuntimeError(), subprocess.SubprocessError()):
            self.output = self.root / f"out-{type(error).__name__}"
            verdict = self.receive(sources=[frame(), error])
            self.assertFalse(verdict["passed"])
            self.assertFalse((self.output / "source-after.json").exists())

    def test_the_prerequisites_are_refused_before_any_evidence(self):
        for environment in (
            {"GITHUB_SHA": "b" * 40},
            {"ERGOPTI_DEV_QUALIFICATION_PROFILE": "1"},
            {"SWIFT_EXEC": "x"},
            {"SWIFT_EXEC_MANIFEST": "x"},
            {"SWIFT_DRIVER_SWIFT_FRONTEND_EXEC": "x"},
            {"SWIFTPM_BUILD_DIR": "x"},
        ):
            with self.subTest(environment=environment), self.assertRaises(ValueError):
                self.receive(environment=environment)
            self.assertFalse(self.output.exists())
        self.assertTrue(self.receive(environment={"GITHUB_SHA": SHA, "SWIFT_EXEC": ""})["passed"])

    def test_platform_architecture_commit_and_output_are_checked(self):
        with mock.patch.object(subject.platform, "machine", return_value="arm64"):
            for platform, sha, architecture, output in (
                ("linux", SHA, "arm64", self.output),
                ("darwin", SHA, "x86_64", self.output),
                ("darwin", "short", "arm64", self.output),
                ("darwin", SHA, "arm64", Path("relative")),
            ):
                with (
                    mock.patch.object(subject.sys, "platform", platform),
                    mock.patch.object(subject, "source_frame", side_effect=AssertionError),
                    mock.patch.dict(subject.os.environ, {}, clear=True),
                    self.assertRaises(ValueError),
                ):
                    subject.receive(sha, architecture, output)
        self.output.mkdir()
        with self.assertRaises(FileExistsError):
            self.receive()

    def test_another_owner_of_the_output_is_refused(self):
        with (
            mock.patch.object(subject.os, "getuid", return_value=os.getuid() + 1),
            self.assertRaises(ValueError),
        ):
            self.receive()


if __name__ == "__main__":
    unittest.main()
