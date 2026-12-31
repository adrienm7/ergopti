#!/usr/bin/env python3
# tools/diagnostics/macos/processes/tests/macos_owned_process_entry_mutation_test.py
"""Run the guardian command on a real owned child, with only libproc faked.

waitid, Popen and killpg stay real, so the guardian observes and reaps its own
child. The fake census names that child alone; no other process is signaled.
"""

import argparse
import ctypes
import json
import os
import runpy
import signal
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

SOURCE = Path(__file__).resolve().parents[1] / "macos_owned_process.py"


class FakeFunction:
    """A ctypes function: it accepts declared signatures and forwards calls."""

    def __init__(self, call):
        self.call = call

    def __call__(self, *arguments):
        return self.call(*arguments)


def reserved_leader_library():
    """A libproc whose group census holds only the reserved zombie leader."""
    group = []

    def proc_listpids(kind, group_id, storage, size):
        group[:] = [group_id]
        if storage is None:
            return 4
        storage[0] = group_id
        return 4

    def proc_pidinfo(pid, flavor, argument, pointer, size):
        info = pointer._obj
        info.pid, info.pgid, info.ppid, info.status = pid, group[0], os.getpid(), 5
        return ctypes.sizeof(info)

    return SimpleNamespace(
        proc_listpids=FakeFunction(proc_listpids), proc_pidinfo=FakeFunction(proc_pidinfo)
    )


class GuardianCommand(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.root.chmod(0o700)
        self.receipt = self.root / "receipt.json"
        self.report = self.root / "argv.json"
        self.killed = []

    def guardian(self, *worker):
        """Run the script as a command and return its exit status."""
        argv = [str(SOURCE), "run", str(self.receipt), "30", *worker]
        library = reserved_leader_library()
        with (
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(sys, "platform", "darwin"),
            mock.patch.object(ctypes, "CDLL", lambda *_, **__: library),
            mock.patch.object(os, "kill", lambda *a: self.killed.append(a)),
            self.assertRaises(SystemExit) as ended,
        ):
            runpy.run_path(str(SOURCE), run_name="__main__")
        return ended.exception.code

    def worker(self, ending):
        """A child that records its arguments, then ends as asked."""
        program = (
            "import json, os, signal, sys\n"
            f"with open({str(self.report)!r}, 'w') as stream:\n"
            "    json.dump(sys.argv[1:], stream)\n" + ending
        )
        return [sys.executable, "-c", program]

    def test_the_worker_runs_with_its_arguments_and_its_status_is_kept(self):
        for separator, ending, expected in ((["--"], "sys.exit(7)", 7), ([], "pass", 0)):
            with self.subTest(separator=separator):
                status = self.guardian(*separator, *self.worker(ending), "--", "b")
                self.assertEqual(status, expected)
                self.assertEqual(json.loads(self.report.read_bytes()), ["--", "b"])
                packet = json.loads(self.receipt.read_bytes())
                self.assertEqual((packet["closed"], packet["exit_status"]), (True, expected))
                with self.assertRaises(ChildProcessError):
                    os.waitpid(packet["worker_pid"], os.WNOHANG)
                self.receipt.unlink()
        self.assertEqual(self.killed, [])

    def test_a_separator_the_parser_leaves_is_not_run_as_the_worker(self):
        # Python releases differ on whether REMAINDER keeps the first "--".
        parsed = argparse.Namespace(
            operation="run",
            receipt=str(self.receipt),
            timeout=30.0,
            arguments=["--", *self.worker("sys.exit(5)"), "c"],
        )
        with mock.patch.object(argparse.ArgumentParser, "parse_args", lambda *_: parsed):
            self.assertEqual(self.guardian(), 5)
        self.assertEqual(json.loads(self.report.read_bytes()), ["c"])

    def test_a_signaled_worker_is_relayed_to_the_guardian_only(self):
        previous = signal.getsignal(signal.SIGUSR1)
        self.addCleanup(signal.signal, signal.SIGUSR1, previous)
        self.guardian(*self.worker("os.kill(os.getpid(), signal.SIGUSR1)"))
        self.assertEqual(self.killed, [(os.getpid(), signal.SIGUSR1)])


def load():
    """A fresh copy of the module under test."""
    return SimpleNamespace(**runpy.run_path(str(SOURCE)))


class Census(unittest.TestCase):
    def census(self, listed, written, required=16):
        """Run the census over scripted pid slots, all live members of group 50."""
        owner = load()
        offered = []

        def proc_listpids(kind, group, storage, size):
            if storage is None:
                return required
            offered.append(size)
            for index, pid in enumerate(listed):
                storage[index] = pid
            return written

        def proc_pidinfo(pid, flavor, argument, pointer, size):
            info = pointer._obj
            info.pid, info.pgid, info.ppid = pid, 50, os.getpid()
            info.status = 5 if pid == 50 else 2
            return ctypes.sizeof(info)

        native = object.__new__(owner.NativeProcessGroups)
        native.library = SimpleNamespace(proc_listpids=proc_listpids, proc_pidinfo=proc_pidinfo)
        return native.live_members(50, 50)

    def test_only_the_slots_the_kernel_reports_written_are_members(self):
        self.assertEqual(self.census([50, 60, 70], written=8), [60])

    def test_the_first_process_of_the_host_is_a_member_like_any_other(self):
        self.assertEqual(self.census([50, 1], written=8), [1])


class Settlement(unittest.TestCase):
    def test_a_reservation_lost_before_the_signal_signals_nothing(self):
        owner = load()
        answers = ["exited"]

        def observe(process):
            if answers:
                return answers.pop()
            raise LookupError("reservation lost")

        native = SimpleNamespace(observe_exit=observe, live_members=lambda *_: [7])
        group = owner.OwnedProcessGroup(SimpleNamespace(pid=50, returncode=None), native)
        sent = []
        with (
            mock.patch.object(os, "killpg", lambda *a: sent.append(a)),
            self.assertRaisesRegex(LookupError, "reservation lost"),
        ):
            group.settle(timeout=0)
        self.assertEqual((sent, group.reservation_lost), ([], True))


class Publication(unittest.TestCase):
    def test_the_whole_packet_is_written_before_it_is_made_durable(self):
        owner = load()
        durable = []
        with tempfile.TemporaryDirectory() as folder:
            with mock.patch.object(
                os, "fsync", lambda descriptor: durable.append(os.fstat(descriptor).st_size)
            ):
                owner.exclusive_receipt(Path(folder) / "r.json", {"closed": True})
            self.assertEqual(durable, [(Path(folder) / "r.json").stat().st_size])


if __name__ == "__main__":
    unittest.main()
