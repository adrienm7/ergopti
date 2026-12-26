# tools/diagnostics/macos/processes/tests/macos_owned_process_test.py
"""Independent ownership models; these do not qualify actual macOS syscalls."""

import ctypes
import errno
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import macos_owned_process as owner


class OwnedProcessControls(unittest.TestCase):
    def setUp(self):
        self.kill_signal = patch.object(owner.signal, "SIGKILL", 9, create=True)
        self.kill_signal.start()
        self.addCleanup(self.kill_signal.stop)
        for name, value in (("SIG_BLOCK", 0), ("SIG_SETMASK", 2)):
            option = patch.object(owner.signal, name, value, create=True)
            option.start()
            self.addCleanup(option.stop)
        masking = patch.object(owner.signal, "pthread_sigmask", return_value=set(), create=True)
        masking.start()
        self.addCleanup(masking.stop)

    def process(self, events):
        class Child:
            pid = 73136
            returncode = None

            def wait(self, **_options):
                events.append("reap")
                self.returncode = 0
                return 0

        return Child()

    def test_explicit_owned_stdin_is_preserved_for_private_fixture_input(self):
        native = Mock()
        native.observe_exit.return_value = object()
        native.live_members.return_value = []
        registered = []
        group = owner.acquire_owned(
            [sys.executable, "-c", "import sys; sys.stdout.buffer.write(sys.stdin.buffer.read())"],
            native,
            registered.append,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        try:
            self.assertEqual(registered, [group])
            group.process.stdin.write(b"actual bounded private pipe bytes")
            group.process.stdin.close()
            # This fixture proves real Popen input dispatch, not Darwin WNOWAIT.
            group.process.wait(timeout=10)
            self.assertEqual(group.process.stdout.read(), b"actual bounded private pipe bytes")
        finally:
            if group.process.poll() is None:
                group.process.kill()
                group.process.wait()
            for stream in (group.process.stdin, group.process.stdout, group.process.stderr):
                stream.close()

    def test_default_devnull_and_explicit_devnull_are_both_admitted(self):
        for supplied in ({}, {"stdin": subprocess.DEVNULL}):
            with self.subTest(supplied=supplied):
                native = Mock()
                native.observe_exit.return_value = object()
                native.live_members.return_value = []
                registered = []
                group = owner.acquire_owned(
                    [sys.executable, "-c", "import sys; print(len(sys.stdin.buffer.read()))"],
                    native,
                    registered.append,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    **supplied,
                )
                try:
                    self.assertEqual(registered, [group])
                    # Real child dispatch/EOF; native group syscall qualification
                    # remains under the separate original ownership controls.
                    self.assertEqual(group.process.wait(timeout=10), 0)
                    self.assertEqual(group.process.stdout.read().strip(), b"0")
                    self.assertIsNone(group.process.stdin)
                finally:
                    if group.process.poll() is None:
                        group.process.kill()
                        group.process.wait()
                    group.process.stdout.close()
                    group.process.stderr.close()

    def test_cancellation_inside_native_observation_preserves_reserved_group_cleanup(self):
        process = Mock(pid=73136, returncode=None)
        native = Mock()
        native.observe_exit.side_effect = [owner.OwnedProcessInterrupted("cancel"), object()]
        native.live_members.return_value = []
        group = owner.OwnedProcessGroup(process, native)
        with self.assertRaisesRegex(owner.OwnedProcessInterrupted, "cancel"):
            group.observe_exit()
        self.assertFalse(group.reservation_lost)
        with patch.object(owner.os, "killpg", create=True) as signalling:
            self.assertTrue(group.settle())
        signalling.assert_not_called()
        process.wait.assert_called_once_with(timeout=1)
        self.assertTrue(group.reaped)

    def test_uncatchable_worker_signal_relays_without_an_invalid_handler_change(self):
        with (
            patch.object(owner.signal, "SIGSTOP", 17, create=True),
            patch.object(owner.signal, "signal") as handlers,
            patch.object(owner.os, "getpid", return_value=501),
            patch.object(owner.os, "kill") as killed,
        ):
            owner.relay_worker_signal(-owner.signal.SIGKILL)
            owner.relay_worker_signal(-owner.signal.SIGSTOP)
        handlers.assert_not_called()
        self.assertEqual([call.args for call in killed.call_args_list], [(501, 9), (501, 17)])

    def test_catchable_worker_signal_restores_default_before_signaling_only_the_guardian(self):
        events = []
        with (
            patch.object(owner.signal, "SIGSTOP", 17, create=True),
            patch.object(
                owner.signal, "signal", side_effect=lambda *args: events.append(("handler", *args))
            ),
            patch.object(owner.os, "getpid", return_value=501),
            patch.object(
                owner.os, "kill", side_effect=lambda *args: events.append(("signal", *args))
            ),
        ):
            owner.relay_worker_signal(-owner.signal.SIGTERM)
        self.assertEqual(
            events,
            [
                ("handler", owner.signal.SIGTERM, owner.signal.SIG_DFL),
                ("signal", 501, owner.signal.SIGTERM),
            ],
        )

    def test_normal_worker_exit_cannot_request_any_signal_relay(self):
        with patch.object(owner.os, "kill") as killed:
            for status in (0, 1, 255):
                with self.subTest(status=status), self.assertRaises(owner.OwnedProcessError):
                    owner.relay_worker_signal(status)
        killed.assert_not_called()

    def test_pending_acquisition_interrupt_is_delivered_only_after_worker_is_registered(self):
        events = []
        child = self.process(events)
        native = Mock()
        native.observe_exit.return_value = object()
        native.live_members.return_value = []
        registered = []
        handlers = {}

        def interrupted(_signal, _frame):
            self.assertEqual(len(registered), 1)
            raise owner.OwnedProcessError("pending interruption delivered")

        def install(signum, handler):
            handlers[signum] = handler

        def spawn(*_arguments, **options):
            self.assertTrue(options["start_new_session"])
            handlers[owner.signal.SIGTERM](owner.signal.SIGTERM, None)
            return child

        with (
            patch.object(owner.subprocess, "Popen", side_effect=spawn),
            patch.object(owner.signal, "getsignal", return_value=interrupted),
            patch.object(owner.signal, "signal", side_effect=install),
            patch.object(owner.signal, "pthread_sigmask", create=True) as mask,
        ):
            with self.assertRaisesRegex(owner.OwnedProcessError, "pending interruption"):
                owner.acquire_owned(["owned"], native, registered.append)
        mask.assert_not_called()
        self.assertIs(registered[0].process, child)
        self.assertTrue(registered[0].settle())
        self.assertEqual(events, ["reap"])
        self.assertIs(handlers[owner.signal.SIGTERM], interrupted)
        self.assertIs(handlers[owner.signal.SIGINT], interrupted)

    def test_original_early_reap_cannot_signal_a_recycled_foreign_group(self):
        events = []
        child = self.process(events)
        child.returncode = 0  # The original Popen.wait path already released this PID.
        native = owner.NativeProcessGroups.__new__(owner.NativeProcessGroups)
        group = owner.OwnedProcessGroup(child, native)
        with patch.object(owner.os, "killpg", create=True) as signals:
            with self.assertRaisesRegex(owner.OwnedProcessError, "reaped before"):
                group.settle()
        signals.assert_not_called()
        self.assertTrue(group.reservation_lost)
        self.assertEqual(events, [])

    def test_exit_census_then_exactly_one_reap_never_signals_after_reap(self):
        events = []
        child = self.process(events)
        native = Mock()
        native.observe_exit.side_effect = lambda _child: events.append("reserved-exit") or object()
        native.live_members.side_effect = lambda *_arguments: events.append("census-empty") or []
        group = owner.OwnedProcessGroup(child, native)
        with patch.object(owner.os, "killpg", create=True) as signals:
            group.wait_for_exit(1)
            self.assertTrue(group.settle())
            self.assertTrue(group.settle())
        self.assertEqual(events, ["reserved-exit", "reserved-exit", "census-empty", "reap"])
        signals.assert_not_called()
        self.assertTrue(group.reaped)

    def test_reserved_zombie_keeps_pid_owned_through_descendant_signal_and_census(self):
        events = []
        child = self.process(events)
        native = Mock()
        native.observe_exit.side_effect = lambda _child: events.append("reserved-exit") or object()
        native.live_members.side_effect = [[87236], []]
        group = owner.OwnedProcessGroup(child, native)
        with (
            patch.object(
                owner.os,
                "killpg",
                side_effect=lambda pid, sig: events.append((pid, sig)),
                create=True,
            ),
            patch.object(owner.time, "monotonic", side_effect=[0, 1, 2]),
        ):
            self.assertTrue(group.settle())
        self.assertEqual(group.signals, [owner.signal.SIGTERM])
        self.assertEqual(events[-2:], ["reserved-exit", "reap"])
        self.assertLess(events.index((73136, owner.signal.SIGTERM)), events.index("reap"))
        self.assertFalse(group.receipt()["escaped_sessions_managed"])

    def test_lost_waitable_reservation_refuses_every_future_group_signal(self):
        events = []
        child = self.process(events)
        native = Mock()
        native.observe_exit.side_effect = owner.OwnedProcessError("child reservation lost")
        group = owner.OwnedProcessGroup(child, native)
        with patch.object(owner.os, "killpg", create=True) as signals:
            with self.assertRaises(owner.OwnedProcessError):
                group.settle()
            self.assertFalse(group.settle())
        signals.assert_not_called()
        self.assertEqual(events, [])

    def test_reap_failure_never_reopens_signal_authority_or_reaps_twice(self):
        child = self.process([])
        child.wait = Mock(side_effect=RuntimeError("unknown reap result"))
        native = Mock()
        native.observe_exit.return_value = object()
        native.live_members.return_value = []
        group = owner.OwnedProcessGroup(child, native)
        with patch.object(owner.os, "killpg", create=True) as signals:
            with self.assertRaisesRegex(RuntimeError, "unknown reap"):
                group.settle()
            self.assertFalse(group.settle())
        child.wait.assert_called_once_with(timeout=1)
        signals.assert_not_called()
        self.assertTrue(group.reap_started)
        self.assertFalse(group.reaped)

    def test_native_wait_observes_same_terminal_twice_with_wnowait_before_any_reap(self):
        child = self.process([])
        native = owner.NativeProcessGroups.__new__(owner.NativeProcessGroups)
        observation = SimpleNamespace(si_pid=73136, si_code=11, si_status=7)
        with (
            patch.object(owner.os, "P_PID", 1, create=True),
            patch.object(owner.os, "WEXITED", 4, create=True),
            patch.object(owner.os, "WNOHANG", 1, create=True),
            patch.object(owner.os, "WNOWAIT", 32, create=True),
            patch.object(owner.os, "CLD_EXITED", 11, create=True),
            patch.object(owner.os, "CLD_KILLED", 12, create=True),
            patch.object(owner.os, "CLD_DUMPED", 13, create=True),
            patch.object(owner.os, "waitid", return_value=observation, create=True) as waiting,
        ):
            self.assertIs(native.observe_exit(child), observation)
        self.assertEqual(
            [call.args for call in waiting.call_args_list], [(1, 73136, 37), (1, 73136, 37)]
        )
        self.assertIsNone(child.returncode)

    def test_native_census_requires_reserved_zombie_and_reports_live_inherited_members(self):
        self.assertEqual(ctypes.sizeof(owner.ProcBSDInfo), 136)
        self.assertEqual(owner.ProcBSDInfo.pgid.offset, 100)
        native = owner.NativeProcessGroups.__new__(owner.NativeProcessGroups)

        def listed(kind, group, storage, size):
            self.assertEqual((kind, group), (2, 73136))
            if storage is None:
                return 8
            storage[0], storage[1] = 73136, 87236
            return 8

        def info(pid, kind, include_zombies, destination, size):
            self.assertEqual((kind, include_zombies, size), (3, 1, 136))
            record = ctypes.cast(destination, ctypes.POINTER(owner.ProcBSDInfo)).contents
            record.pid, record.pgid = pid, 73136
            record.status = 5 if pid == 73136 else 2
            record.ppid = owner.os.getpid()
            return 136

        native.library = SimpleNamespace(proc_listpids=listed, proc_pidinfo=info)
        self.assertEqual(native.live_members(73136, 73136), [87236])

    def test_native_census_unknown_or_truncated_buffer_cannot_authorize_reap(self):
        native = owner.NativeProcessGroups.__new__(owner.NativeProcessGroups)
        native.library = Mock()
        native.library.proc_listpids.side_effect = [4, 260]
        with self.assertRaisesRegex(owner.OwnedProcessError, "truncated"):
            native.live_members(73136, 73136)
        native.library.proc_pidinfo.assert_not_called()

    def test_native_identity_refusal_reports_only_bounded_scalar_cause(self):
        for pid, received, native_errno, reported_pid, reported_group, status in (
            (73136, 0, 5, 0, 0, 0),
            (87236, 136, 0, 0, 73136, 2),
            (87236, 12, 22, 87236, 0, 5),
        ):
            with self.subTest(reserved=pid == 73136, received=received):
                native = owner.NativeProcessGroups.__new__(owner.NativeProcessGroups)

                def listed(_kind, _group, storage, _size):
                    if storage is None:
                        return 4
                    storage[0] = pid
                    return 4

                def info(_pid, _kind, _zombies, destination, _size):
                    record = ctypes.cast(destination, ctypes.POINTER(owner.ProcBSDInfo)).contents
                    record.pid, record.pgid, record.status = reported_pid, reported_group, status
                    ctypes.set_errno(native_errno)
                    return received

                native.library = SimpleNamespace(proc_listpids=listed, proc_pidinfo=info)
                with self.assertRaises(owner.OwnedProcessError) as refused:
                    native.live_members(73136, 73136)
                self.assertEqual(
                    str(refused.exception),
                    "Native process-group member identity was unavailable "
                    f"(received_bytes={received}, errno={native_errno}, "
                    f"reserved={int(pid == 73136)}, bsd_pid_match={int(reported_pid == pid)}, "
                    f"bsd_pgid_match={int(reported_group == 73136)}, status={status})",
                )
                self.assertNotIn(str(pid), str(refused.exception))
                self.assertNotIn("/", str(refused.exception))

    def test_exclusive_terminal_publication_preserves_existing_user_bytes(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / "terminal.json"
            owner.exclusive_receipt(path, {"schema": 1, "closed": True})
            original = path.read_bytes()
            with self.assertRaises(FileExistsError):
                owner.exclusive_receipt(path, {"closed": False})
            self.assertEqual(path.read_bytes(), original)
            self.assertEqual(json.loads(original), {"schema": 1, "closed": True})
            self.assertEqual(list(path.parent.glob(".owned-process-*")), [])

    def test_guardian_cleanup_failure_restores_handlers_and_preserves_primary_deadline(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            root.chmod(0o700)
            original_stat = Path.stat

            def private_root_stat(path, *arguments, **options):
                if path == root:
                    return SimpleNamespace(st_mode=0o40700)
                return original_stat(path, *arguments, **options)

            group = Mock()
            group.wait_for_exit.side_effect = subprocess.TimeoutExpired("owned", 1)
            group.settle.side_effect = owner.OwnedProcessError("census refused")
            with (
                patch.object(owner.Path, "stat", private_root_stat),
                patch.object(owner, "NativeProcessGroups"),
                patch.object(owner.subprocess, "Popen"),
                patch.object(owner, "OwnedProcessGroup", return_value=group),
                patch.object(owner.signal, "signal", return_value=owner.signal.SIG_DFL) as handlers,
            ):
                with self.assertRaisesRegex(owner.OwnedProcessError, "deadline") as failure:
                    owner.run_guardian(root / "receipt.json", 1, ["owned"])
            self.assertIsInstance(failure.exception.__cause__, subprocess.TimeoutExpired)
            self.assertEqual(
                [call.args[1] for call in handlers.call_args_list[-2:]],
                [owner.signal.SIG_DFL, owner.signal.SIG_DFL],
            )
            self.assertFalse((root / "receipt.json").exists())


class PrivilegedLeaderControls(unittest.TestCase):
    def setUp(self):
        # These are recording waitid observations, not host process facts.
        # Keep their complete protocol local to each modeled case and restore it.
        constants = patch.multiple(
            owner.os,
            P_PID=1,
            WEXITED=4,
            WNOHANG=1,
            WNOWAIT=32,
            CLD_EXITED=11,
            CLD_KILLED=12,
            CLD_DUMPED=13,
            create=True,
        )
        constants.start()
        self.addCleanup(constants.stop)
        self.native = owner.NativeProcessGroups.__new__(owner.NativeProcessGroups)
        self.leader = 73136
        self.terminal = SimpleNamespace(
            si_pid=self.leader, si_code=owner.os.CLD_EXITED, si_status=0
        )
        self.waiting = patch.object(owner.os, "waitid", return_value=self.terminal, create=True)
        self.waiting_mock = self.waiting.start()
        self.addCleanup(self.waiting.stop)
        self.records = [(self.leader, 5), (87236, 2)]
        self.short_changes = {}
        self.full_received = 0
        self.full_errno = errno.EPERM
        self.short_received = 64
        self.calls = []

        def listed(kind, group, storage, _size):
            self.assertEqual((kind, group), (2, self.leader))
            if storage is not None:
                for index, (pid, _status) in enumerate(self.records):
                    storage[index] = pid
            return len(self.records) * ctypes.sizeof(ctypes.c_int)

        def identity(pid, kind, zombies, destination, size):
            self.calls.append((pid, kind, zombies, size))
            if kind == 3 and pid == self.leader:
                ctypes.set_errno(self.full_errno)
                return self.full_received
            expected = owner.ProcBSDShortInfo if kind == 13 else owner.ProcBSDInfo
            self.assertEqual(size, ctypes.sizeof(expected))
            self.assertEqual(zombies, 1)
            record = ctypes.cast(destination, ctypes.POINTER(expected)).contents
            record.pid, record.ppid, record.pgid = pid, owner.os.getpid(), self.leader
            record.status = dict(self.records)[pid]
            if kind == 13:
                for key, value in self.short_changes.items():
                    setattr(record, key, value)
                return self.short_received
            return size

        self.native.library = SimpleNamespace(proc_listpids=listed, proc_pidinfo=identity)

    def test_cross_uid_reserved_zombie_is_positively_identified_and_live_child_preserved(self):
        self.assertEqual(self.native.live_members(self.leader, self.leader), [87236])
        self.assertEqual(self.calls, [(73136, 3, 1, 136), (73136, 13, 1, 64), (87236, 3, 1, 136)])
        self.assertEqual(len(self.waiting_mock.call_args_list), 6)
        for call in self.waiting_mock.call_args_list:
            self.assertEqual(
                call.args,
                (
                    owner.os.P_PID,
                    self.leader,
                    owner.os.WEXITED | owner.os.WNOHANG | owner.os.WNOWAIT,
                ),
            )

    def test_unknown_member_eperm_never_uses_short_identity_or_wait_authority(self):
        self.records = [(87236, 2)]

        def denied(*_arguments):
            ctypes.set_errno(errno.EPERM)
            return 0

        self.native.library.proc_pidinfo = Mock(side_effect=denied)
        with self.assertRaisesRegex(owner.OwnedProcessError, "member identity"):
            self.native.live_members(self.leader, self.leader)
        self.assertEqual(self.native.library.proc_pidinfo.call_args.args[1], 3)
        self.waiting_mock.assert_not_called()

    def test_partial_full_record_with_eperm_cannot_admit_short_identity(self):
        self.full_received = 12
        with self.assertRaisesRegex(owner.OwnedProcessError, "member identity"):
            self.native.live_members(self.leader, self.leader)
        self.assertEqual(len(self.calls), 1)
        self.waiting_mock.assert_not_called()

    def test_other_full_identity_errors_are_never_treated_as_privileged(self):
        self.full_errno = errno.EIO
        with self.assertRaisesRegex(owner.OwnedProcessError, "member identity"):
            self.native.live_members(self.leader, self.leader)
        self.assertEqual(len(self.calls), 1)
        self.waiting_mock.assert_not_called()

    def test_every_exact_short_identity_fence_is_required(self):
        for field, value in (
            ("pid", 87236),
            ("ppid", owner.os.getpid() + 1),
            ("pgid", 87236),
            ("status", 2),
        ):
            with self.subTest(field=field):
                self.short_changes = {field: value}
                with self.assertRaisesRegex(
                    owner.OwnedProcessError, "identity was unavailable or changed"
                ):
                    self.native.live_members(self.leader, self.leader)

    def test_missing_or_short_public_record_refuses_retirement(self):
        for size in (0, 60, 136):
            with self.subTest(size=size):
                self.short_received = size
                with self.assertRaisesRegex(
                    owner.OwnedProcessError, "identity was unavailable or changed"
                ):
                    self.native.live_members(self.leader, self.leader)

    def test_lost_direct_child_reservation_refuses_before_short_query(self):
        self.waiting_mock.side_effect = ChildProcessError()
        with self.assertRaisesRegex(owner.OwnedProcessError, "reservation was lost"):
            self.native.live_members(self.leader, self.leader)
        self.assertEqual(len(self.calls), 1)

    def test_live_direct_child_does_not_authorize_zombie_identity(self):
        self.waiting_mock.return_value = None
        with self.assertRaisesRegex(owner.OwnedProcessError, "not our terminal child"):
            self.native.live_members(self.leader, self.leader)
        self.assertEqual(len(self.calls), 1)

    def test_terminal_changed_during_identity_query_refuses_retirement(self):
        changed = SimpleNamespace(si_pid=self.leader, si_code=owner.os.CLD_EXITED, si_status=7)
        self.waiting_mock.side_effect = [self.terminal, self.terminal, changed, changed]
        with self.assertRaisesRegex(owner.OwnedProcessError, "terminal observation changed"):
            self.native.live_members(self.leader, self.leader)

    def test_terminal_changed_during_remaining_member_census_refuses_retirement(self):
        changed = SimpleNamespace(si_pid=self.leader, si_code=owner.os.CLD_EXITED, si_status=7)
        self.waiting_mock.side_effect = [self.terminal] * 4 + [changed, changed]
        with self.assertRaisesRegex(owner.OwnedProcessError, "lost during group census"):
            self.native.live_members(self.leader, self.leader)

    def test_privileged_identity_requires_group_equal_exact_reserved_leader(self):
        with self.assertRaisesRegex(owner.OwnedProcessError, "exact reserved group leader"):
            self.native.privileged_terminal_identity(self.leader, 87236)
        self.waiting_mock.assert_not_called()


class PrivilegedLeaderFixtureLifetimeControls(unittest.TestCase):
    """Recording constants do not qualify or escape the modeled case lifetime."""

    def test_wait_observation_constants_restore_assigned_and_missing_host_values(self):
        expected = {
            "P_PID": 1,
            "WEXITED": 4,
            "WNOHANG": 1,
            "WNOWAIT": 32,
            "CLD_EXITED": 11,
            "CLD_KILLED": 12,
            "CLD_DUMPED": 13,
        }
        original = {
            name: (hasattr(owner.os, name), getattr(owner.os, name, None)) for name in expected
        }
        try:
            for assigned in (False, True):
                for throws in (False, True):
                    with self.subTest(assigned=assigned, throws=throws):
                        for name in expected:
                            if assigned:
                                setattr(owner.os, name, 791)
                            elif hasattr(owner.os, name):
                                delattr(owner.os, name)
                        case = PrivilegedLeaderControls(
                            "test_cross_uid_reserved_zombie_is_positively_identified_and_live_child_preserved"
                        )
                        observed_failure = None
                        try:
                            case.setUp()
                            self.assertEqual(
                                {name: getattr(owner.os, name) for name in expected}, expected
                            )
                            if throws:
                                raise RuntimeError("owned recording case failed")
                        except RuntimeError as failure:
                            observed_failure = failure
                        finally:
                            case.doCleanups()
                        self.assertEqual(observed_failure is not None, throws)
                        for name in expected:
                            self.assertEqual(hasattr(owner.os, name), assigned)
                            if assigned:
                                self.assertEqual(getattr(owner.os, name), 791)
        finally:
            for name, (present, value) in original.items():
                if present:
                    setattr(owner.os, name, value)
                elif hasattr(owner.os, name):
                    delattr(owner.os, name)


if __name__ == "__main__":
    unittest.main()
