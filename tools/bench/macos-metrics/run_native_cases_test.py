#!/usr/bin/env python3
# tools/bench/macos-metrics/run_native_cases_test.py
"""Which processes the macOS metrics supervisor owns and may signal.

The native library is faked, so no process of this machine is signaled.
"""

from __future__ import annotations

import ctypes
import signal
import sys
import types
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import run_cases_test as base  # noqa: E402

run, EXE = base.run, base.EXE


class Function:
    def __init__(self, body):
        self.body, self.argtypes, self.restype = body, None, None

    def __call__(self, *args):
        return self.body(*args)


def library(paths, size=None, used=None):
    """libproc with the given pid to path table."""
    calls = []

    def listpids(kind, flags, buffer, length):
        calls.append((kind, flags, buffer is None, length))
        if buffer is None:
            return len(paths) * 4 if size is None else size
        for index, pid in enumerate(paths):
            buffer[index] = pid
        return len(paths) * 4 if used is None else used

    def pidpath(pid, buffer, length):
        calls.append(("path", pid, length))
        if paths.get(pid) is None:
            return 0
        buffer.value = paths[pid].encode()
        return len(paths[pid])

    return types.SimpleNamespace(
        proc_listpids=Function(listpids), proc_pidpath=Function(pidpath), calls=calls
    )


def native(paths, **options):
    lib = library(paths, **options)
    asked = []
    with mock.patch.object(run.ctypes, "CDLL", lambda *a, **k: asked.append((a, k)) or lib):
        processes = run.NativeProcesses()
    return processes, lib, asked


class NativeTests(unittest.TestCase):
    def test_the_system_library_is_bound_with_its_c_types(self):
        _, lib, asked = native({})
        self.assertEqual(asked, [(("/usr/lib/libproc.dylib",), {"use_errno": True})])
        u, p, i = ctypes.c_uint, ctypes.c_void_p, ctypes.c_int
        self.assertEqual(lib.proc_listpids.argtypes, [u, u, p, i])
        self.assertEqual(lib.proc_pidpath.argtypes, [i, p, u])
        self.assertEqual((lib.proc_listpids.restype, lib.proc_pidpath.restype), (i, i))

    def test_the_path_of_a_process_or_none(self):
        processes, lib, _ = native({7: "/a/b"})
        self.assertEqual(processes.path(7), "/a/b")
        self.assertEqual(lib.calls[-1], ("path", 7, 4096))
        self.assertIsNone(processes.path(8))
        lib.proc_pidpath.body = lambda pid, buffer, length: -1
        self.assertIsNone(processes.path(7))
        lib.proc_pidpath.body = lambda pid, buffer, length: 1
        self.assertEqual(processes.path(7), "")

    def test_only_the_processes_of_the_copied_executable_match(self):
        table = {5: str(EXE), 6: "/other", 0: str(EXE), 9: str(EXE)}
        processes, lib, _ = native(table)
        self.assertEqual(processes.matching(EXE), [5, 9])
        self.assertEqual(lib.calls[0], (1, 0, True, 0))
        kind, flags, empty, length = lib.calls[1]
        self.assertEqual((kind, flags, empty, length), (1, 0, False, (4 + 1024) * 4))

    def test_the_first_process_of_the_system_is_a_process_too(self):
        processes, _, _ = native({1: str(EXE)})
        self.assertEqual(processes.matching(EXE), [1])

    def test_only_the_entries_the_system_filled_are_read(self):
        processes, _, _ = native({5: str(EXE), 9: str(EXE)}, used=4)
        self.assertEqual(processes.matching(EXE), [5])

    def test_a_failed_enumeration_is_refused(self):
        for options, message in (
            ({"size": 0}, "native process enumeration failed$"),
            ({"size": -1}, "native process enumeration failed$"),
            ({"used": 0}, "failed or overflowed"),
            ({"used": -4}, "failed or overflowed"),
            ({"used": 3}, "failed or overflowed"),
            ({"used": (1 + 1024) * 4}, "failed or overflowed"),
        ):
            processes, _, _ = native({5: str(EXE)}, **options)
            with self.assertRaisesRegex(RuntimeError, message):
                processes.matching(EXE)

    def test_one_pid_slot_is_enough_to_enumerate(self):
        processes, _, _ = native({5: str(EXE)}, size=1, used=1 * 4)
        self.assertEqual(processes.matching(EXE), [5])

    def test_a_signal_reaches_only_the_still_matching_process(self):
        processes, _, _ = native({5: str(EXE), 6: "/other"})
        sent = []
        with mock.patch.object(run.os, "kill", lambda pid, kind: sent.append((pid, kind))):
            processes.signal(5, EXE, signal.SIGTERM)
            processes.signal(6, EXE, signal.SIGKILL)
        self.assertEqual(sent, [(5, signal.SIGTERM)])

    def test_a_process_that_left_first_is_not_an_error(self):
        processes, _, _ = native({5: str(EXE)})
        with mock.patch.object(run.os, "kill", side_effect=ProcessLookupError):
            processes.signal(5, EXE, signal.SIGTERM)
        with mock.patch.object(run.os, "kill", side_effect=PermissionError):
            with self.assertRaises(PermissionError):
                processes.signal(5, EXE, signal.SIGTERM)


if __name__ == "__main__":
    unittest.main()
