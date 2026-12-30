#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_sparkle_archive_fixture_census_mutation_test.py
"""Pin the native process census and the fixture entry point."""

import contextlib
import ctypes
import errno
import io
import os
import subprocess
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from macos_sparkle_archive_fixture_mutation_test import (
    DIAGNOSTICS_ON,
    HELPER,
    fixture,
)


class Census(unittest.TestCase):
    def setUp(self):
        self.paths = {}
        self.inventory = ""
        self.alive = {}
        self.diagnostic = {"bsd_bytes": 136, "bsd_errno": 0, "bsd_state": "zombie"}

    def census(self, roots=("/private/r",), platform="darwin"):
        def proc_pidpath(pid, buffer, size):
            self.assertEqual((size, ctypes.get_errno()), (4096, 0))
            path = self.paths.get(pid)
            if path is None:
                ctypes.set_errno(3)
                return 0
            buffer.value = path.encode()
            return len(path)

        def kill(pid, sent):
            self.assertEqual(sent, 0)
            answers = self.alive[pid]
            if answers.pop(0) is False:
                raise ProcessLookupError

        library = SimpleNamespace(proc_pidpath=proc_pidpath)
        with (
            mock.patch.object(fixture.sys, "platform", platform),
            mock.patch.object(fixture, "private_directory", lambda root: Path(root)),
            mock.patch.object(fixture.ctypes, "CDLL", return_value=library) as load,
            mock.patch.object(
                fixture.subprocess,
                "run",
                return_value=SimpleNamespace(stdout=self.inventory),
            ) as run,
            mock.patch.object(fixture.os, "geteuid", lambda: 50),
            mock.patch.object(fixture.os, "kill", kill),
            mock.patch.object(fixture, "bsd_diagnostic", lambda *a: self.diagnostic),
        ):
            result = fixture.census(list(roots))
        load.assert_called_once_with("/usr/lib/libproc.dylib", use_errno=True)
        run.assert_called_once_with(
            ["/bin/ps", "-axo", "pid=,uid="],
            check=True,
            capture_output=True,
            text=True,
            timeout=5,
        )
        self.assertEqual(
            library.proc_pidpath.argtypes, [ctypes.c_int, ctypes.c_void_p, ctypes.c_uint32]
        )
        self.assertIs(library.proc_pidpath.restype, ctypes.c_int)
        return result

    def test_owned_executables_under_a_root_sorted_by_pid(self):
        self.inventory = "9 50\n3 50\n4 51\n5 50\n"
        self.paths = {9: "/private/r/b", 3: "/private/r/a", 5: "/private/rx/c"}
        self.assertEqual(
            self.census(),
            [
                {"pid": 3, "executable": "/private/r/a"},
                {"pid": 9, "executable": "/private/r/b"},
            ],
        )

    def test_exited_processes_are_skipped(self):
        self.inventory = "3 50\n"
        self.alive = {3: [False]}
        self.assertEqual(self.census(), [])
        self.alive = {3: [True, False]}
        self.diagnostic = {"bsd_bytes": 0, "bsd_errno": errno.ESRCH, "bsd_state": "unavailable"}
        self.assertEqual(self.census(), [])

    def test_a_live_unreadable_process_refuses(self):
        self.inventory = "3 50\n"
        cases = (
            ({"bsd_bytes": 136, "bsd_errno": 0, "bsd_state": "zombie"}, [True]),
            ({"bsd_bytes": 0, "bsd_errno": errno.ESRCH, "bsd_state": "unavailable"}, [True, True]),
            ({"bsd_bytes": 1, "bsd_errno": errno.ESRCH, "bsd_state": "unavailable"}, [True, False]),
            ({"bsd_bytes": 0, "bsd_errno": errno.EPERM, "bsd_state": "unavailable"}, [True, False]),
        )
        for diagnostic, answers in cases:
            self.diagnostic, self.alive = diagnostic, {3: list(answers)}
            with self.assertRaises(fixture.NativeCensusRefusal) as caught:
                self.census()
            self.assertEqual(caught.exception.packet["path_errno"], 3)
            self.assertEqual(caught.exception.packet["bsd_state"], diagnostic["bsd_state"])

    def test_failure_stages(self):
        for inventory in ("3\n", "a 50\n", "3 b\n", "1 2 3\n"):
            self.inventory = inventory
            with self.assertRaisesRegex(
                RuntimeError, "^Native Sparkle process inventory refused$"
            ) as caught:
                self.census()
            self.assertEqual(caught.exception._sparkle_census_stage, "inventory")
        with self.assertRaisesRegex(
            RuntimeError, "^Native Sparkle process observation requires macOS$"
        ):
            self.census(platform="linux")

        def stage(patches):
            with contextlib.ExitStack() as stack:
                stack.enter_context(mock.patch.object(fixture.sys, "platform", "darwin"))
                for patch in patches:
                    stack.enter_context(patch)
                with self.assertRaises(OSError) as caught:
                    fixture.census(["/r"])
            return caught.exception._sparkle_census_stage

        admitted = mock.patch.object(fixture, "private_directory", lambda root: Path(root))
        self.assertEqual(
            stage([mock.patch.object(fixture, "private_directory", side_effect=OSError)]),
            "private-root",
        )
        self.assertEqual(
            stage([admitted, mock.patch.object(fixture.ctypes, "CDLL", side_effect=OSError)]),
            "library",
        )
        library = SimpleNamespace(proc_pidpath=SimpleNamespace())
        loaded = mock.patch.object(fixture.ctypes, "CDLL", return_value=library)
        self.assertEqual(
            stage(
                [
                    admitted,
                    loaded,
                    mock.patch.object(fixture.subprocess, "run", side_effect=OSError),
                ]
            ),
            "inventory",
        )

        def broken(*_):
            raise OSError

        library = SimpleNamespace(proc_pidpath=broken)
        library.proc_pidpath = broken
        self.assertEqual(
            stage(
                [
                    admitted,
                    mock.patch.object(fixture.ctypes, "CDLL", return_value=library),
                    mock.patch.object(
                        fixture.subprocess,
                        "run",
                        return_value=SimpleNamespace(stdout=f"1 {os.geteuid()}\n"),
                    ),
                ]
            ),
            "unexpected",
        )


class Entry(unittest.TestCase):
    def setUp(self):
        self.addCleanup(setattr, fixture, "SERVER_DIAGNOSTIC_PHASE", "entry")

    def test_dispatch(self):
        with mock.patch.object(fixture, "serve") as serve:
            fixture.main(["serve", "r", "n"])
        serve.assert_called_once_with("r", "n")
        output = io.StringIO()
        with (
            mock.patch.object(fixture, "census", return_value=[{"b": 1, "a": 2}]) as census,
            contextlib.redirect_stdout(output),
        ):
            fixture.main(["census", "r"])
            fixture.main(["census", "r", "s"])
        self.assertEqual(census.call_args_list, [mock.call(["r"]), mock.call(["r", "s"])])
        self.assertEqual(output.getvalue(), '[{"a": 2, "b": 1}]\n' * 2)
        with mock.patch.object(fixture, "serve") as serve:
            for arguments in (
                [],
                ["serve", "r"],
                ["serve", "r", "n", "x"],
                ["census"],
                ["x", "a", "b"],
            ):
                with self.assertRaisesRegex(RuntimeError, "^Private Sparkle operation refused$"):
                    fixture.main(arguments)
        serve.assert_not_called()

    def run_entry(self, failure, arguments=("census", "r"), environment={}):
        output, errors = io.StringIO(), io.StringIO()
        fixture.SERVER_DIAGNOSTIC_PHASE = "request-loop"
        with (
            mock.patch.object(fixture, "main", side_effect=failure),
            mock.patch.dict(os.environ, environment, clear=True),
            mock.patch.object(fixture.os, "getpid", lambda: 7),
            contextlib.redirect_stdout(output),
            contextlib.redirect_stderr(errors),
        ):
            code = fixture.entrypoint(list(arguments))
        return code, output.getvalue(), errors.getvalue()

    def test_success_and_refusals(self):
        self.assertEqual(self.run_entry(None), (0, "", ""))
        self.assertEqual(fixture.SERVER_DIAGNOSTIC_PHASE, "entry")
        refused = "Private Sparkle fixture refused.\n"
        with mock.patch.object(fixture.os, "getpid", lambda: 7):
            census = fixture.NativeCensusRefusal(5)
        self.assertEqual(
            self.run_entry(census),
            (
                1,
                '{"code": "path-unavailable", "helper_pid": 7, "path_errno": 5, "schema": 1}\n',
                refused,
            ),
        )
        self.assertEqual(self.run_entry(KeyError()), (1, "", refused))
        failure = OSError()
        failure._sparkle_census_stage = "library"
        self.assertEqual(
            self.run_entry(failure),
            (
                1,
                '{"code": "stage-refused", "helper_pid": 7, "schema": 3, "stage": "library"}\n',
                refused,
            ),
        )
        code, _, errors = self.run_entry(OSError(), ("serve", "r", "n"), DIAGNOSTICS_ON)
        self.assertEqual(code, 1)
        self.assertEqual(
            errors.splitlines(),
            [
                'Sparkle server progress: {"phase": "entry", "pid": 7, "schema": 1}',
                "Private Sparkle fixture refused.",
                'Sparkle server diagnostic: {"exception_type": "OSError", "phase": "entry", '
                '"pid": 7, "schema": 1}',
            ],
        )
        _, _, errors = self.run_entry(None, ("census", "r"), DIAGNOSTICS_ON)
        self.assertEqual(errors, "")
        _, _, errors = self.run_entry(None, ("serve", "r"), DIAGNOSTICS_ON)
        self.assertEqual(errors, "")

    def packet(self, stage, reason=None, pid=7):
        failure = OSError()
        failure._sparkle_census_stage = stage
        if reason is not None:
            failure._sparkle_directory_reason = reason
        with mock.patch.object(fixture.os, "getpid", lambda: pid):
            return fixture.census_stage_packet(failure)

    def test_stage_packets(self):
        self.assertEqual(
            fixture.CENSUS_FAILURE_STAGES,
            frozenset(["private-root", "library", "inventory", "unexpected"]),
        )
        self.assertEqual(
            fixture.DIRECTORY_FAILURE_REASONS,
            frozenset(
                [
                    "metadata",
                    "missing",
                    "not-absolute",
                    "not-directory",
                    "mode",
                    "owner",
                    "canonical",
                ]
            ),
        )
        self.assertEqual(
            self.packet("private-root", "mode"),
            {"schema": 4, "code": "directory-refused", "helper_pid": 7, "reason": "mode"},
        )
        generic = {"schema": 3, "code": "stage-refused", "helper_pid": 7}
        for reason in (None, "other", 1):
            self.assertEqual(
                self.packet("private-root", reason), {**generic, "stage": "private-root"}
            )
        self.assertEqual(self.packet("library", "mode"), {**generic, "stage": "library"})
        for stage in (None, "other", 1):
            self.assertIsNone(self.packet(stage))
        self.assertEqual(self.packet("library", pid=1)["helper_pid"], 1)
        self.assertEqual(self.packet("library", pid=2147483647)["helper_pid"], 2147483647)
        for pid in (0, 2147483648, True):
            self.assertIsNone(self.packet("library", pid=pid))
        with mock.patch.object(fixture.os, "getpid", side_effect=OSError):
            self.assertIsNone(fixture.census_stage_packet(OSError()))

    def test_script_exit_status(self):
        result = subprocess.run(
            [sys.executable, str(HELPER), "nothing"], capture_output=True, check=False
        )
        self.assertEqual(
            (result.returncode, result.stdout, result.stderr),
            (1, b"", b"Private Sparkle fixture refused.\n"),
        )


if __name__ == "__main__":
    unittest.main()
