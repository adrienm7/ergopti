#!/usr/bin/env python3
# tools/diagnostics/macos/processes/tests/macos_owned_process_lifecycle_mutation_test.py
"""Pin settlement, acquisition, publication and guardian rules with a fake kernel."""

import json
import os
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from macos_owned_process_mutation_test import (
    SOURCE,
    owner,
)


class Clock:
    def __init__(self):
        self.now, self.naps = 0.0, []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.naps.append(seconds)
        self.now += seconds


class Group(unittest.TestCase):
    def setUp(self):
        self.waits = []
        self.process = SimpleNamespace(
            pid=50, returncode=None, wait=lambda timeout: self.waits.append(timeout)
        )
        self.native = SimpleNamespace(
            observe_exit=lambda process: "done", live_members=lambda *_: []
        )
        self.group = owner.OwnedProcessGroup(self.process, self.native)

    def test_initial_receipt(self):
        self.assertEqual(
            self.group.receipt(),
            {
                "worker_pid": 50,
                "group_id": 50,
                "closed": False,
                "reservation_lost": False,
                "signals": [],
                "live_group_members": [],
                "escaped_sessions_managed": False,
            },
        )
        self.assertIs(self.group.reap_started, False)

    def test_observation_failures_revoke_the_reservation_except_interruption(self):
        for failure, lost in ((owner.OwnedProcessInterrupted(), False), (KeyError(), True)):

            def observe(process, failure=failure):
                raise failure

            self.native.observe_exit = observe
            with self.assertRaises(type(failure)):
                self.group.observe_exit()
            self.assertIs(self.group.reservation_lost, lost)
        for name in ("reap_started", "reservation_lost"):
            group = owner.OwnedProcessGroup(self.process, self.native)
            setattr(group, name, True)
            with self.assertRaisesRegex(owner.OwnedProcessError, "^Child reservation cannot"):
                group.observe_exit()

    def test_wait_for_exit_polls_until_the_deadline(self):
        clock = Clock()
        answers = iter([None, None, "exit"])
        self.native.observe_exit = lambda process: next(answers)
        with mock.patch.object(owner, "time", clock):
            self.group.wait_for_exit(1)
        self.assertEqual(clock.naps, [0.02, 0.02])
        self.native.observe_exit = lambda process: None
        clock = Clock()
        with (
            mock.patch.object(owner, "time", clock),
            self.assertRaises(subprocess.TimeoutExpired) as caught,
        ):
            self.group.wait_for_exit(0.04)
        self.assertEqual(
            (caught.exception.cmd, caught.exception.timeout), ("owned native child", 0.04)
        )
        self.assertEqual(clock.naps, [0.02, 0.02])

    def test_closed_only_after_exit_with_no_live_member(self):
        self.native.observe_exit = lambda process: None
        self.assertIs(self.group.closed_before_reap(), False)
        self.native.observe_exit = lambda process: "exit"
        asked = []
        self.native.live_members = lambda *arguments: asked.append(arguments) or [7]
        self.assertIs(self.group.closed_before_reap(), False)
        self.assertEqual((asked, self.group.last_live_members), ([(50, 50)], [7]))

    def settle(self, live_until, killpg=None, **options):
        clock, sent = Clock(), []

        def live(*_):
            return [] if len(sent) >= live_until else [7]

        def record(group, sig):
            sent.append((group, sig))
            if killpg:
                raise killpg

        self.native.live_members = live
        with mock.patch.object(owner, "time", clock), mock.patch.object(owner.os, "killpg", record):
            result = self.group.settle(**options)
        return result, sent, clock

    def test_an_already_closed_group_is_reaped_without_signals(self):
        result, sent, clock = self.settle(0)
        self.assertEqual((result, sent, clock.naps, self.waits), (True, [], [], [1]))
        self.assertIs(self.group.reaped, True)
        self.assertIs(self.group.reap_started, True)
        self.assertIs(self.group.settle(), True)
        self.assertEqual(self.waits, [1])

    def test_terminate_then_kill(self):
        result, sent, clock = self.settle(2, timeout=0.04)
        self.assertTrue(result)
        self.assertEqual(sent, [(50, signal.SIGTERM), (50, signal.SIGKILL)])
        self.assertEqual(self.group.signals, [signal.SIGTERM, signal.SIGKILL])
        self.assertEqual(clock.naps, [0.02, 0.02])

    def test_a_group_that_never_closes_is_not_reaped(self):
        result, sent, clock = self.settle(9)
        self.assertIs(result, False)
        self.assertEqual(len(sent), 2)
        self.assertEqual(self.waits, [])
        self.assertAlmostEqual(clock.now, 2.0, delta=0.05)

    def test_a_vanished_group_records_no_signal(self):
        result, sent, _ = self.settle(1, killpg=ProcessLookupError(), timeout=0)
        self.assertTrue(result)
        self.assertEqual(self.group.signals, [])

    def test_lost_or_started_reaping_never_settles(self):
        for name in ("reap_started", "reservation_lost"):
            group = owner.OwnedProcessGroup(self.process, self.native)
            setattr(group, name, True)
            self.assertIs(group.settle(), False)


class Acquisition(unittest.TestCase):
    def setUp(self):
        self.installed = {signal.SIGTERM: "term", signal.SIGINT: "int"}
        self.events = []
        self.popen_error = None
        self.restore_errors = 0

    def set_handler(self, number, handler):
        if not callable(handler) or handler.__name__ != "deferred":
            if self.restore_errors:
                self.restore_errors -= 1
                raise ValueError("restore")
        self.installed[number] = handler
        self.events.append(("handler", number, getattr(handler, "__name__", handler)))

    def popen(self, arguments, **options):
        self.spawned = (arguments, options)
        if self.popen_error:
            raise self.popen_error
        return SimpleNamespace(pid=50, returncode=None)

    def acquire(self, register=lambda group: None, **options):
        with (
            mock.patch.object(owner.signal, "getsignal", self.installed.__getitem__),
            mock.patch.object(owner.signal, "signal", self.set_handler),
            mock.patch.object(owner.subprocess, "Popen", self.popen),
            mock.patch.object(owner.os, "kill", lambda *a: self.events.append(("kill", *a))),
        ):
            return owner.acquire_owned(["x"], "native", register, **options)

    def test_spawns_a_new_session_and_restores_handlers(self):
        registered = []
        group = self.acquire(registered.append, cwd="/")
        self.assertEqual(registered, [group])
        self.assertEqual(group.native, "native")
        self.assertEqual(
            self.spawned,
            (["x"], {"start_new_session": True, "cwd": "/", "stdin": subprocess.DEVNULL}),
        )
        self.assertEqual(self.installed, {signal.SIGTERM: "term", signal.SIGINT: "int"})

    def interrupted(self, handlers):
        self.installed.update(handlers)

        def register(group):
            for number in (signal.SIGTERM, signal.SIGINT):
                self.installed[number](number, "frame")
            self.events.append(("registered",))

        self.acquire(register)
        return self.events[self.events.index(("registered",)) + 3 :]

    def test_pending_signals_reach_the_original_owner_afterwards(self):
        seen = []
        self.assertEqual(
            self.interrupted(
                {
                    signal.SIGTERM: lambda *a: seen.append(a),
                    signal.SIGINT: signal.SIG_DFL,
                }
            ),
            [("kill", os.getpid(), signal.SIGINT)],
        )
        self.assertEqual(seen, [(signal.SIGTERM, "frame")])

    def test_ignored_signals_stay_ignored(self):
        self.assertEqual(
            self.interrupted({signal.SIGTERM: signal.SIG_IGN, signal.SIGINT: signal.SIG_IGN}), []
        )

    def test_failures_propagate_after_cleanup(self):
        self.popen_error = OSError("spawn")
        with self.assertRaisesRegex(OSError, "spawn"):
            self.acquire()
        self.popen_error = None
        settled = []

        def register(group):
            group.settle = lambda: settled.append(1)
            raise KeyError("register")

        self.restore_errors = 1
        with self.assertRaises(KeyError):
            self.acquire(register)
        self.assertEqual(settled, [1])

    def test_a_restore_failure_alone_is_raised(self):
        self.restore_errors = 1
        with self.assertRaisesRegex(ValueError, "restore"):
            self.acquire()


class Publication(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def test_sorted_private_exclusive_and_no_leftover(self):
        path = self.root / "r.json"
        synced = []
        with mock.patch.object(owner.os, "fsync", synced.append):
            owner.exclusive_receipt(str(path), {"b": 1, "a": 2})
        self.assertEqual(path.read_bytes(), b'{"a": 2, "b": 1}\n')
        self.assertEqual(len(synced), 1)
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        with self.assertRaises(FileExistsError):
            owner.exclusive_receipt(path, {})
        self.assertEqual(os.listdir(self.root), ["r.json"])

    def test_the_stage_lives_beside_the_receipt(self):
        with mock.patch.object(owner.tempfile, "mkstemp", wraps=tempfile.mkstemp) as stage:
            owner.exclusive_receipt(self.root / "r", {})
        stage.assert_called_once_with(prefix=".owned-process-", dir=self.root)


class Guardian(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.root.chmod(0o700)
        self.receipt = self.root / "receipt.json"
        self.installed = {signal.SIGTERM: "term", signal.SIGINT: "int"}
        self.history = []
        self.closed = True
        self.wait_error = None
        self.settle_error = None
        self.restore_error = False
        self.returncode = -9

    def set_handler(self, number, handler):
        previous = self.installed[number]
        if self.restore_error and handler == "term":
            raise ValueError("restore")
        self.installed[number] = handler
        self.history.append((number, handler))
        return previous

    def acquire(self, arguments, native, register):
        self.acquired = (arguments, native)

        def wait(timeout):
            self.timeout = timeout
            if self.wait_error == "signal":
                self.installed[signal.SIGTERM](signal.SIGTERM, None)
            if self.wait_error:
                raise KeyError("wait")

        def settle():
            self.at_settle = dict(self.installed)
            if self.settle_error:
                raise self.settle_error
            return self.closed

        register(
            SimpleNamespace(
                process=SimpleNamespace(pid=50, returncode=self.returncode),
                wait_for_exit=wait,
                settle=settle,
            )
        )

    def run_guardian(self, timeout=2, arguments=("a",)):
        with (
            mock.patch.object(owner, "NativeProcessGroups", lambda: "native"),
            mock.patch.object(owner, "acquire_owned", self.acquire),
            mock.patch.object(owner.signal, "signal", self.set_handler),
        ):
            return owner.run_guardian(str(self.receipt), timeout, list(arguments))

    def published(self, status):
        self.assertEqual(
            json.loads(self.receipt.read_bytes()),
            {
                "schema": 1,
                "guardian_pid": os.getpid(),
                "worker_pid": 50,
                "group_id": 50,
                "closed": True,
                "exit_status": status,
            },
        )

    def test_publishes_the_worker_status(self):
        self.assertEqual(self.run_guardian(), -9)
        self.assertEqual(self.acquired, (["a"], "native"))
        self.assertEqual(self.timeout, 2)
        self.published(-9)
        self.assertEqual(
            self.at_settle, {signal.SIGTERM: signal.SIG_IGN, signal.SIGINT: signal.SIG_IGN}
        )
        self.assertEqual(self.installed, {signal.SIGTERM: "term", signal.SIGINT: "int"})

    def test_a_failed_wait_publishes_124_and_raises(self):
        for failure in (True, "signal"):
            self.wait_error = failure
            with self.assertRaisesRegex(
                owner.OwnedProcessError, "^Owned guardian operation failed before its deadline"
            ) as caught:
                self.run_guardian()
            self.published(124)
            self.receipt.unlink()
        self.assertIsInstance(caught.exception.__cause__, owner.OwnedProcessInterrupted)
        self.assertEqual(str(caught.exception.__cause__), "Owned native guardian interrupted")

    def test_unretired_group_keeps_its_debt(self):
        self.closed = False
        with self.assertRaisesRegex(
            owner.OwnedProcessError, "^Owned guardian retains inherited-PGID retirement debt$"
        ):
            self.run_guardian()
        self.assertFalse(self.receipt.exists())

    def test_cleanup_and_restoration_failures(self):
        self.settle_error = OSError("settle")
        message = "^Owned guardian terminal publication or retirement failed$"
        with self.assertRaisesRegex(owner.OwnedProcessError, message) as caught:
            self.run_guardian()
        self.assertIs(caught.exception.__cause__, self.settle_error)
        self.settle_error, self.restore_error = None, True
        with self.assertRaisesRegex(owner.OwnedProcessError, message):
            self.run_guardian()

    def test_preconditions(self):
        def refused(message, **options):
            with self.assertRaisesRegex(owner.OwnedProcessError, "^" + message + "$"):
                self.run_guardian(**options)

        positive = "Guardian requires a positive deadline and exact child arguments"
        refused(positive, timeout=0)
        refused(positive, arguments=())
        self.run_guardian(timeout=0.5)
        available = "Terminal receipt path is not exclusively available"
        refused(available)
        self.receipt.unlink()
        self.receipt.symlink_to(self.root / "nowhere")
        refused(available)
        self.receipt.unlink()
        self.receipt = self.root / "missing/receipt.json"
        refused(available)
        self.receipt = self.root / "receipt.json"
        for mode in (0o755, 0o500):
            self.root.chmod(mode)
            refused("Guardian receipt directory is not private")
        self.root.chmod(0o1700)
        self.run_guardian()


class Relay(unittest.TestCase):
    def relay(self, status):
        events = []
        with (
            mock.patch.object(owner.signal, "signal", lambda *a: events.append(("signal", *a))),
            mock.patch.object(owner.os, "kill", lambda *a: events.append(("kill", *a))),
        ):
            owner.relay_worker_signal(status)
        return events

    def test_only_a_negative_status_is_relayed(self):
        for status in (0, 1):
            with self.assertRaisesRegex(owner.OwnedProcessError, "^Only a signaled worker"):
                self.relay(status)
        self.assertEqual(
            self.relay(-1),
            [("signal", 1, signal.SIG_DFL), ("kill", os.getpid(), 1)],
        )
        for number in (signal.SIGKILL, signal.SIGSTOP):
            self.assertEqual(self.relay(-number), [("kill", os.getpid(), number)])


class CommandLine(unittest.TestCase):
    def run_script(self, *arguments):
        return subprocess.run(
            [sys.executable, str(SOURCE), *arguments], capture_output=True, text=True, check=False
        )

    def test_refusal_exits_124_with_the_reason(self):
        with tempfile.TemporaryDirectory() as folder:
            os.chmod(folder, 0o755)
            result = self.run_script("run", folder + "/r", "1", "--", "true")
        self.assertEqual(result.returncode, 124)
        self.assertEqual(
            result.stderr,
            "Native owned process failed: Guardian receipt directory is not private\n",
        )

    def test_only_the_run_operation_exists(self):
        result = self.run_script("other", "r", "1")
        self.assertEqual(result.returncode, 2)
        self.assertIn("invalid choice", result.stderr)

    def guardian_main(self, returns, *arguments):
        """Run the script body with the guardian and relay replaced."""
        program = (
            "import json, runpy, sys\n"
            "source = open(sys.argv[1]).read()\n"
            "source = source.replace('if __name__ == \"__main__\":', "
            "'def run_guardian(*a):\\n    print(json.dumps(a))\\n    return ' + sys.argv[2] + "
            '\'\\ndef relay_worker_signal(s):\\n    print("relay", s)\\n'
            'if __name__ == "__main__":\')\n'
            "sys.argv = [sys.argv[1], *sys.argv[3:]]\n"
            "exec(compile(source, 'guardian', 'exec'), {'__name__': '__main__'})\n"
        )
        return subprocess.run(
            [
                sys.executable,
                "-c",
                "import json\n" + program,
                str(SOURCE),
                str(returns),
                *arguments,
            ],
            capture_output=True,
            text=True,
            check=False,
        )

    def test_arguments_status_and_signal_relay(self):
        result = self.guardian_main(3, "run", "r", "1.5", "--", "a", "--", "b")
        self.assertEqual(result.returncode, 3, result.stderr)
        self.assertEqual(json.loads(result.stdout), ["r", 1.5, ["a", "--", "b"]])
        result = self.guardian_main(0, "run", "r", "1", "a", "b")
        self.assertEqual(json.loads(result.stdout), ["r", 1.0, ["a", "b"]])
        result = self.guardian_main(-9, "run", "r", "1", "a")
        self.assertIn("relay -9", result.stdout)
        result = self.guardian_main(0, "run", "r", "1", "a")
        self.assertNotIn("relay", result.stdout)


if __name__ == "__main__":
    unittest.main()
