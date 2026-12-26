#!/usr/bin/env python3
# tools/diagnostics/macos/processes/tests/macos_owned_process_mutation_test.py
"""Pin native ABI layout, census, settlement and guardian rules with a fake kernel.

libproc, waitid, killpg and Popen are fakes, so no signal reaches a process.
The XNU record offsets and constants are written from the Apple headers.
"""

import contextlib
import ctypes
import errno
import importlib.util
import os
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

SOURCE = Path(__file__).resolve().parents[1] / "macos_owned_process.py"
SPEC = importlib.util.spec_from_file_location("macos_owned_process", SOURCE)
owner = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(owner)

WAIT = os.WEXITED | os.WNOHANG | os.WNOWAIT


def exited(pid=50, code=os.CLD_EXITED, status=0):
    return SimpleNamespace(si_pid=pid, si_code=code, si_status=status)


class Layout(unittest.TestCase):
    def test_bsd_record_matches_proc_info(self):
        offsets = {
            "flags": 0, "status": 4, "xstatus": 8, "pid": 12, "ppid": 16, "uid": 20, "gid": 24,
            "ruid": 28, "rgid": 32, "svuid": 36, "svgid": 40, "reserved": 44, "comm": 48,
            "name": 64, "nfiles": 96, "pgid": 100, "pjobc": 104, "tdev": 108, "tpgid": 112,
            "nice": 116, "start_sec": 120, "start_usec": 128,
        }  # fmt: skip
        self.assertEqual(ctypes.sizeof(owner.ProcBSDInfo), 136)
        for name, offset in offsets.items():
            self.assertEqual(getattr(owner.ProcBSDInfo, name).offset, offset, name)
        self.assertEqual(owner.ProcBSDInfo.nice.size, 4)
        info = owner.ProcBSDInfo()
        info.nice = -1
        self.assertEqual(info.nice, -1)

    def test_short_record_matches_proc_info(self):
        offsets = {
            "pid": 0, "ppid": 4, "pgid": 8, "status": 12, "comm": 16, "flags": 32, "uid": 36,
            "gid": 40, "ruid": 44, "rgid": 48, "svuid": 52, "svgid": 56, "reserved": 60,
        }  # fmt: skip
        self.assertEqual(ctypes.sizeof(owner.ProcBSDShortInfo), 64)
        for name, offset in offsets.items():
            self.assertEqual(getattr(owner.ProcBSDShortInfo, name).offset, offset, name)

    def test_interruption_is_an_ownership_error(self):
        self.assertTrue(issubclass(owner.OwnedProcessInterrupted, owner.OwnedProcessError))
        with self.assertRaisesRegex(owner.OwnedProcessError, "^why$"):
            owner.require(False, "why")
        owner.require(True, "no")


class Admission(unittest.TestCase):
    def library(self):
        return SimpleNamespace(proc_listpids=SimpleNamespace(), proc_pidinfo=SimpleNamespace())

    def test_declares_both_libproc_signatures(self):
        library = self.library()
        with (
            mock.patch.object(owner.sys, "platform", "darwin"),
            mock.patch.object(owner.ctypes, "CDLL", return_value=library) as load,
        ):
            native = owner.NativeProcessGroups()
        load.assert_called_once_with("/usr/lib/libproc.dylib", use_errno=True)
        self.assertIs(native.library, library)
        self.assertEqual(
            library.proc_listpids.argtypes,
            [ctypes.c_uint32, ctypes.c_uint32, ctypes.c_void_p, ctypes.c_int],
        )
        self.assertEqual(
            library.proc_pidinfo.argtypes,
            [ctypes.c_int, ctypes.c_int, ctypes.c_uint64, ctypes.c_void_p, ctypes.c_int],
        )
        self.assertIs(library.proc_listpids.restype, ctypes.c_int)
        self.assertIs(library.proc_pidinfo.restype, ctypes.c_int)

    def refused(self, message, *patches):
        with contextlib.ExitStack() as stack:
            stack.enter_context(
                mock.patch.object(owner.ctypes, "CDLL", return_value=self.library())
            )
            for patch in patches:
                stack.enter_context(patch)
            with self.assertRaisesRegex(owner.OwnedProcessError, message):
                owner.NativeProcessGroups()

    def test_refuses_other_hosts_runtimes_and_abis(self):
        darwin = mock.patch.object(owner.sys, "platform", "darwin")
        self.refused(
            "^Native process-group ownership requires macOS$",
            mock.patch.object(owner.sys, "platform", "linux"),
        )
        names = ("waitid", "P_PID", "WEXITED", "WNOHANG", "WNOWAIT")
        for name in (*names, "CLD_EXITED", "CLD_KILLED", "CLD_DUMPED"):
            with self.subTest(name=name), mock.patch.object(owner.sys, "platform", "darwin"):
                saved = getattr(os, name)
                delattr(os, name)
                try:
                    self.refused("^This Python runtime does not expose native WNOWAIT ownership$")
                finally:
                    setattr(os, name, saved)
        sizeof = ctypes.sizeof
        for record, message in (
            (owner.ProcBSDInfo, "^Unsupported native PROC_PIDTBSDINFO ABI$"),
            (owner.ProcBSDShortInfo, "^Unsupported native PROC_PIDT_SHORTBSDINFO ABI$"),
        ):
            self.refused(
                message,
                darwin,
                mock.patch.object(
                    owner.ctypes,
                    "sizeof",
                    lambda kind, record=record: sizeof(kind) + (kind is record),
                ),
            )


def bare_native(**library):
    native = object.__new__(owner.NativeProcessGroups)
    native.library = SimpleNamespace(**library)
    return native


class Observation(unittest.TestCase):
    def observe(self, *answers):
        calls, remaining = [], list(answers)

        def waitid(*arguments):
            calls.append(arguments)
            answer = remaining.pop(0)
            if isinstance(answer, BaseException):
                raise answer
            return answer

        with mock.patch.object(owner.os, "waitid", waitid):
            result = bare_native().terminal_observation(50)
        self.assertEqual(calls, [(os.P_PID, 50, WAIT)] * len(calls))
        return result, len(calls)

    def test_running_child_is_absent_without_a_second_read(self):
        self.assertEqual(self.observe(None), (None, 1))
        self.assertEqual(self.observe(exited(pid=0)), (None, 1))

    def test_every_terminal_kind_is_read_twice(self):
        for code in (os.CLD_EXITED, os.CLD_KILLED, os.CLD_DUMPED):
            first = exited(code=code)
            self.assertEqual(self.observe(first, exited(code=code)), (first, 2))

    def test_refusals(self):
        with self.assertRaisesRegex(owner.OwnedProcessError, "^Direct child reservation was lost"):
            self.observe(ChildProcessError())
        for wrong in (exited(pid=51), exited(code=os.CLD_STOPPED)):
            with self.assertRaisesRegex(owner.OwnedProcessError, "^Unexpected native nonreaping"):
                self.observe(wrong, wrong)
        for repeated in (None, exited(pid=51), exited(code=os.CLD_KILLED), exited(status=1)):
            with self.assertRaisesRegex(
                owner.OwnedProcessError, "^Native WNOWAIT did not preserve"
            ):
                self.observe(exited(), repeated)

    def test_observe_exit_requires_an_unreaped_process(self):
        native = bare_native()
        native.terminal_observation = lambda pid: ("seen", pid)
        self.assertEqual(native.observe_exit(SimpleNamespace(returncode=None, pid=3)), ("seen", 3))
        with self.assertRaisesRegex(owner.OwnedProcessError, "^Leader was reaped"):
            native.observe_exit(SimpleNamespace(returncode=0, pid=3))


LEADER, CHILD, OTHER = 50, 60, 70


class Census(unittest.TestCase):
    """A scripted libproc: member records, errors and two listing passes."""

    def setUp(self):
        self.records = {
            LEADER: dict(pid=LEADER, pgid=LEADER, status=5, ppid=os.getpid()),
            CHILD: dict(pid=CHILD, pgid=LEADER, status=2, ppid=LEADER),
        }
        self.listed = [LEADER, 0, -1, CHILD]
        self.size = 16
        self.written = None
        self.errors = {}
        self.terminals = []
        self.calls = []

    def proc_listpids(self, kind, group, storage, size):
        self.calls.append((kind, group, size))
        if storage is None:
            return self.size
        for index, pid in enumerate(self.listed):
            storage[index] = pid
        return len(self.listed) * 4 if self.written is None else self.written(size)

    def proc_pidinfo(self, pid, flavor, argument, pointer, size):
        self.calls.append((pid, flavor, argument, size))
        self.assertEqual(ctypes.get_errno(), 0)
        info = pointer._obj
        if (pid, flavor) in self.errors:
            code, received = self.errors[(pid, flavor)]
            ctypes.set_errno(code)
            return received
        record = self.records[pid]
        for name, value in record.items():
            setattr(info, name, value)
        return ctypes.sizeof(info)

    def census(self):
        native = bare_native(proc_listpids=self.proc_listpids, proc_pidinfo=self.proc_pidinfo)
        terminals = list(self.terminals)
        native.held_terminal = lambda pid: terminals.pop(0)
        return native.live_members(LEADER, LEADER)

    def refused(self, message):
        with self.assertRaisesRegex(owner.OwnedProcessError, message):
            self.census()

    def test_lists_live_members_of_the_exact_group(self):
        self.assertEqual(self.census(), [CHILD])
        self.assertEqual(self.calls[0], (2, LEADER, 0))
        self.assertEqual(self.calls[1], (2, LEADER, (16 + 256) // 4 * 4))
        self.assertEqual(self.calls[2], (LEADER, 3, 1, 136))
        self.assertEqual(len(self.calls), 4)

    def test_capacity_rounds_up_to_whole_pids(self):
        for required, expected in ((1, 260), (4, 260), (5, 264)):
            self.size, self.calls = required, []
            self.census()
            self.assertEqual(self.calls[1][2], expected, required)

    def test_listing_size_bounds(self):
        for size in (0, -1, 1024 * 1024 + 1):
            self.size = size
            self.refused("^Native process-group census size was refused$")
        self.size = 1024 * 1024
        self.census()

    def test_listing_must_be_complete_whole_records(self):
        for written in (lambda s: 0, lambda s: s, lambda s: s + 4, lambda s: 6, lambda s: -4):
            self.written = written
            self.refused("^Native process-group census was truncated or unavailable$")

    def test_zombie_members_and_departed_or_moved_members_are_not_live(self):
        self.records[CHILD]["status"] = 5
        self.assertEqual(self.census(), [])
        self.records[CHILD].update(status=2, pgid=OTHER)
        self.assertEqual(self.census(), [])
        self.errors[(CHILD, 3)] = (errno.ESRCH, 0)
        self.assertEqual(self.census(), [])

    def test_member_identity_refusals_report_bounded_facts(self):
        self.errors[(CHILD, 3)] = (errno.EPERM, 0)
        self.refused(
            "^Native process-group member identity was unavailable \\(received_bytes=0, "
            "errno=1, reserved=0, bsd_pid_match=0, bsd_pgid_match=0, status=0\\)$"
        )
        self.errors[(CHILD, 3)] = (errno.ESRCH, 8)
        self.refused("received_bytes=8, errno=3")
        del self.errors[(CHILD, 3)]
        self.records[CHILD]["pid"] = OTHER
        self.refused("bsd_pid_match=0, bsd_pgid_match=1, status=2")

    def test_reserved_leader_must_be_our_zombie(self):
        for change in ({"status": 2}, {"ppid": 1}):
            saved = dict(self.records[LEADER])
            self.records[LEADER].update(change)
            self.refused("^Reserved group leader was not our native zombie$")
            self.records[LEADER] = saved
        self.listed = [CHILD]
        self.refused("^Native census did not prove the reserved zombie leader$")

    def privileged(self):
        self.errors[(LEADER, 3)] = (errno.EPERM, 0)
        self.records[LEADER] = dict(pid=LEADER, pgid=LEADER, status=5, ppid=os.getpid())
        self.terminals = [exited(), exited(), exited()]

    def test_privileged_leader_uses_the_short_record(self):
        self.privileged()
        self.assertEqual(self.census(), [CHILD])
        self.assertIn((LEADER, 13, 1, 64), self.calls)

    def test_privileged_leader_must_keep_its_terminal_observation(self):
        for index, message in ((1, "terminal observation changed"), (2, "was lost during")):
            for change in (dict(pid=1), dict(code=os.CLD_KILLED), dict(status=1)):
                self.privileged()
                self.terminals[index] = exited(**change)
                self.refused(message)

    def test_privileged_record_fences(self):
        for change in (dict(pid=1), dict(ppid=1), dict(pgid=1), dict(status=2)):
            self.privileged()
            self.records[LEADER].update(change)
            self.refused("^Reserved privileged leader identity was unavailable or changed$")
        self.privileged()
        self.errors[(LEADER, 13)] = (0, 63)
        self.refused("identity was unavailable or changed")
        native = bare_native()
        with self.assertRaisesRegex(owner.OwnedProcessError, "exact reserved group leader"):
            native.privileged_terminal_identity(1, 2)

    def test_held_terminal_needs_an_observation(self):
        native = bare_native()
        native.terminal_observation = lambda pid: None
        with self.assertRaisesRegex(
            owner.OwnedProcessError, "^Reserved privileged leader is not our terminal child$"
        ):
            native.held_terminal(1)


if __name__ == "__main__":
    unittest.main()
