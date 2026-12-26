#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_sparkle_archive_fixture_mutation_test.py
"""Pin the closed diagnostic vocabularies, the loopback server and the census.

libproc, ps and process probes are fakes; the server is real, bound to
127.0.0.1 on an ephemeral port, inside a temporary private directory.
"""

import contextlib
import ctypes
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

HELPER = Path(__file__).resolve().parents[1] / "macos_sparkle_archive_fixture.py"
SPEC = importlib.util.spec_from_file_location("sparkle_fixture_mutation", HELPER)
fixture = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(fixture)

NONCE = "0123456789abcdef" * 2
STARTUP = (
    "python-entry",
    "imports-ready",
    "cli-dispatch",
    "directory-admitted",
    "nonce-admitted",
    "socket-bound",
    "handlers-installed",
    "start-publishing",
    "start-published",
    "loop-entered",
    "retirement-begin",
    "retired-published",
)
PHASES = (
    "entry",
    "directory-admission",
    "nonce-admission",
    "socket-bind",
    "signal-registration",
    "readiness-publication",
    "request-loop",
    "server-retirement",
)
EXCEPTIONS = (
    "RuntimeError",
    "OSError",
    "PermissionError",
    "FileNotFoundError",
    "ValueError",
    "TypeError",
    "NameError",
    "ImportError",
    "ModuleNotFoundError",
    "OverflowError",
)
DIAGNOSTICS_ON = {"ERGOPTI_SPARKLE_SERVER_DIAGNOSTICS": "1"}


class Temporary(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.root.chmod(0o700)


class Startup(unittest.TestCase):
    def emit(self, phase, written=None):
        frames = []

        def write(descriptor, data):
            frames.append((descriptor, data))
            return len(data) if written is None else written

        with (
            mock.patch.object(fixture, "_STARTUP_DIAGNOSTICS", True),
            mock.patch.object(fixture.os, "write", write),
        ):
            fixture.startup_phase(phase)
        return frames

    def test_the_closed_frame_set(self):
        self.assertEqual(fixture._STARTUP_PHASES, frozenset(STARTUP))
        for phase in STARTUP:
            self.assertEqual(
                self.emit(phase), [(1, b"SPARKLE_STARTUP/1 " + phase.encode() + b"\n")]
            )

    def test_refusals(self):
        for phase in ("other", 1, None):
            with self.assertRaisesRegex(RuntimeError, "^Private Sparkle startup phase refused$"):
                self.emit(phase)
        with self.assertRaisesRegex(RuntimeError, "^Private Sparkle startup capture refused$"):
            self.emit("python-entry", written=1)

    def test_only_an_explicit_serve_child_emits(self):
        program = (
            "import importlib.util, sys\n"
            "path, sys.argv = sys.argv[1], ['x', *sys.argv[2:]]\n"
            "spec = importlib.util.spec_from_file_location('m', path)\n"
            "module = importlib.util.module_from_spec(spec)\n"
            "spec.loader.exec_module(module)\n"
        )
        frames = b"SPARKLE_STARTUP/1 python-entry\nSPARKLE_STARTUP/1 imports-ready\n"
        for value, arguments, expected in (
            ("1", ("serve", "r", "n"), frames),
            ("0", ("serve", "r", "n"), b""),
            ("1", ("census", "r", "n"), b""),
            ("1", ("serve", "r"), b""),
            ("1", ("serve", "r", "n", "x"), b""),
        ):
            result = subprocess.run(
                [sys.executable, "-c", program, str(HELPER), *arguments],
                capture_output=True,
                check=True,
                env={**os.environ, "ERGOPTI_SPARKLE_STARTUP_DIAGNOSTICS": value},
            )
            self.assertEqual(result.stdout, expected, (value, arguments))


class Progress(unittest.TestCase):
    def setUp(self):
        self.addCleanup(setattr, fixture, "SERVER_DIAGNOSTIC_PHASE", "entry")

    def test_closed_sets(self):
        self.assertEqual(fixture.SERVER_DIAGNOSTIC_PHASES, frozenset(PHASES))
        self.assertEqual(fixture.SERVER_DIAGNOSTIC_EXCEPTIONS, frozenset(EXCEPTIONS))
        with self.assertRaisesRegex(ValueError, "^Sparkle phase identity refused$"):
            fixture.server_phase("other")

    def phase(self, name, environment, pid=None):
        errors = io.StringIO()
        with (
            mock.patch.dict(os.environ, environment, clear=True),
            mock.patch.object(fixture.os, "getpid", lambda: pid or 7),
            contextlib.redirect_stderr(errors),
        ):
            fixture.server_phase(name)
        self.assertEqual(fixture.SERVER_DIAGNOSTIC_PHASE, name)
        return errors.getvalue()

    def test_progress_is_opt_in_and_bounded(self):
        self.assertEqual(self.phase("request-loop", {}), "")
        self.assertEqual(
            self.phase("request-loop", DIAGNOSTICS_ON),
            'Sparkle server progress: {"phase": "request-loop", "pid": 7, "schema": 1}\n',
        )
        overhead = len(json.dumps({"phase": "entry", "pid": 0, "schema": 1})) - 1
        longest = int("1" * (512 - overhead))
        self.assertNotEqual(self.phase("entry", DIAGNOSTICS_ON, longest), "")
        self.assertEqual(self.phase("entry", DIAGNOSTICS_ON, longest * 10), "")

    def test_a_failing_observer_is_silent(self):
        with mock.patch.object(fixture.json, "dumps", side_effect=OSError):
            self.assertEqual(self.phase("entry", DIAGNOSTICS_ON), "")

    def refusal(self, failure, arguments=("serve", "r", "n"), environment=DIAGNOSTICS_ON, pid=7):
        errors = io.StringIO()
        with (
            mock.patch.dict(os.environ, environment, clear=True),
            mock.patch.object(fixture.os, "getpid", lambda: pid),
            contextlib.redirect_stderr(errors),
        ):
            fixture.export_server_refusal(list(arguments), failure)
        return errors.getvalue()

    def packet(self, text):
        prefix = "Sparkle server diagnostic: "
        self.assertTrue(text.startswith(prefix), text)
        return json.loads(text[len(prefix) :])

    def test_refusal_export(self):
        fixture.SERVER_DIAGNOSTIC_PHASE = "socket-bind"
        self.assertEqual(
            self.refusal(OSError("secret")),
            'Sparkle server diagnostic: {"exception_type": "OSError", "phase": "socket-bind", '
            '"pid": 7, "schema": 1}\n',
        )
        self.assertEqual(self.packet(self.refusal(KeyError()))["exception_type"], "unclassified")
        fixture.SERVER_DIAGNOSTIC_PHASE = "secret"
        self.assertEqual(self.packet(self.refusal(OSError()))["phase"], "entry")

    def test_refusal_export_is_opt_in_for_serve_only(self):
        for arguments in (("serve", "r"), ("census", "r", "n"), ("serve", "r", "n", "x")):
            self.assertEqual(self.refusal(OSError(), arguments), "")
        self.assertEqual(self.refusal(OSError(), environment={}), "")

    def test_refusal_export_bound_and_failures(self):
        fixture.SERVER_DIAGNOSTIC_PHASE = "entry"
        shortest = self.refusal(OSError(), pid=1)[len("Sparkle server diagnostic: ") : -1]
        longest = int("1" * (512 - len(shortest) + 1))
        self.assertNotEqual(self.refusal(OSError(), pid=longest), "")
        self.assertEqual(self.refusal(OSError(), pid=longest * 10), "")
        with mock.patch.object(fixture.json, "dumps", side_effect=ValueError):
            self.assertEqual(self.refusal(OSError()), "")


class CensusRefusal(unittest.TestCase):
    def refusal(self, errno_value=5, bsd=None, pid=9):
        with mock.patch.object(fixture.os, "getpid", lambda: pid):
            return fixture.NativeCensusRefusal(errno_value, bsd)

    def test_packet_without_and_with_bsd_facts(self):
        value = self.refusal()
        self.assertEqual(str(value), "Native Sparkle process census is incomplete")
        self.assertEqual(
            value.packet,
            {"schema": 1, "code": "path-unavailable", "helper_pid": 9, "path_errno": 5},
        )
        facts = {"bsd_bytes": 136, "bsd_errno": 0, "bsd_state": "zombie"}
        value = self.refusal(bsd=dict(facts))
        self.assertEqual(
            value.packet,
            {"schema": 2, "code": "path-unavailable", "helper_pid": 9, "path_errno": 5, **facts},
        )

    def test_bounds(self):
        for good in ((0, 1), (4095, 2147483647)):
            self.refusal(good[0], pid=good[1])
        for bad, pid in ((-1, 9), (4096, 9), (True, 9), (5, 0), (5, 2147483648)):
            with self.assertRaisesRegex(RuntimeError, "^Native Sparkle diagnostic refused$"):
                self.refusal(bad, pid=pid)

    def test_bsd_facts_are_closed(self):
        base = {"bsd_bytes": 4095, "bsd_errno": 4095, "bsd_state": "unavailable"}
        self.refusal(bsd=base)
        self.refusal(bsd={**base, "bsd_bytes": 0, "bsd_errno": 0})
        bad = [
            [],
            {**base, "extra": 1},
            {"bsd_bytes": 0, "bsd_errno": 0},
            {**base, "bsd_state": "other"},
            {**base, "bsd_state": 1},
            {"bsd_bytes": 135, "bsd_errno": 0, "bsd_state": "sleeping"},
            {"bsd_bytes": 136, "bsd_errno": 1, "bsd_state": "sleeping"},
        ]
        for key in ("bsd_bytes", "bsd_errno"):
            bad += [{**base, key: value} for value in (-1, 4096, True)]
        for bsd in bad:
            with (
                self.subTest(bsd=bsd),
                self.assertRaisesRegex(RuntimeError, "^Native Sparkle diagnostic refused$"),
            ):
                self.refusal(bsd=bsd)

    def test_states(self):
        self.assertEqual(
            fixture.BSD_PROCESS_STATES,
            {1: "creating", 2: "runnable", 3: "sleeping", 4: "stopped", 5: "zombie"},
        )
        self.assertEqual(
            fixture.BSD_DIAGNOSTIC_STATES,
            frozenset(
                [
                    "creating",
                    "runnable",
                    "sleeping",
                    "stopped",
                    "zombie",
                    "unavailable",
                    "identity-refused",
                    "state-refused",
                    "abi-refused",
                    "diagnostic-refused",
                ]
            ),
        )


class Library:
    """A scripted proc_pidinfo."""

    def __init__(self, returned=136, code=0, pid=40, uid=50, status=3):
        self.values = (returned, code, pid, uid, status)
        self.calls = []

        def proc_pidinfo(pid_, flavor, argument, pointer, size):
            self.calls.append((pid_, flavor, argument, size, ctypes.get_errno()))
            returned_, code_, pid_value, uid_value, status_value = self.values
            record = pointer._obj
            record.pid, record.uid, record.status = pid_value, uid_value, status_value
            ctypes.set_errno(code_)
            return returned_

        self.proc_pidinfo = proc_pidinfo


class BSDSnapshot(unittest.TestCase):
    def observe(self, **values):
        library = Library(**values)
        ctypes.set_errno(9)
        return fixture.bsd_diagnostic(library, 40, 50), library

    def test_admits_a_complete_record(self):
        facts, library = self.observe()
        self.assertEqual(facts, {"bsd_bytes": 136, "bsd_errno": 0, "bsd_state": "sleeping"})
        self.assertEqual(library.calls, [(40, 3, 1, 136, 0)])
        self.assertEqual(
            library.proc_pidinfo.argtypes,
            [ctypes.c_int, ctypes.c_int, ctypes.c_uint64, ctypes.c_void_p, ctypes.c_int],
        )
        self.assertIs(library.proc_pidinfo.restype, ctypes.c_int)

    def test_each_refusal(self):
        def facts(returned, code, state):
            return {"bsd_bytes": returned, "bsd_errno": code, "bsd_state": state}

        refused = facts(0, 0, "diagnostic-refused")
        for values, expected in (
            ({"returned": -1}, refused),
            ({"returned": 4096}, refused),
            ({"code": 4096}, refused),
            ({"returned": 0, "code": 0}, facts(0, 0, "unavailable")),
            ({"returned": 4095, "code": 4095}, facts(4095, 4095, "unavailable")),
            ({"code": 3}, facts(136, 3, "unavailable")),
            ({"returned": 135}, facts(135, 0, "unavailable")),
            ({"pid": 41}, facts(136, 0, "identity-refused")),
            ({"uid": 51}, facts(136, 0, "identity-refused")),
            ({"status": 6}, facts(136, 0, "state-refused")),
        ):
            self.assertEqual(self.observe(**values)[0], expected, values)

    def test_abi_drift_and_loader_failure(self):
        real = ctypes.sizeof
        with mock.patch.object(fixture.ctypes, "sizeof", lambda kind: real(kind) + 1):
            self.assertEqual(self.observe()[0]["bsd_state"], "abi-refused")
        with mock.patch.object(
            fixture.importlib.util, "spec_from_file_location", side_effect=OSError
        ):
            self.assertEqual(
                self.observe()[0],
                {"bsd_bytes": 0, "bsd_errno": 0, "bsd_state": "diagnostic-refused"},
            )


class Publication(Temporary):
    def test_exclusive_sorted_private_receipt(self):
        path = self.root / "r.json"
        flags, synced = [], []
        real = os.open

        def opened(name, flag, mode=0o777):
            flags.append((Path(name).parent, Path(name).name[:8], flag, mode))
            return real(name, flag, mode)

        with (
            mock.patch.object(fixture.os, "open", opened),
            mock.patch.object(fixture.os, "fsync", synced.append),
        ):
            fixture.publish(path, {"b": 1, "a": 2})
        self.assertEqual(path.read_bytes(), b'{"a": 2, "b": 1}\n')
        self.assertEqual(
            flags, [(self.root, ".r.json.", os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)]
        )
        self.assertEqual(len(synced), 1)
        with self.assertRaises(FileExistsError):
            fixture.publish(path, {})
        self.assertEqual(os.listdir(self.root), ["r.json"])

    def test_directory_admission_reasons(self):
        self.assertEqual(fixture.private_directory(str(self.root)), self.root)
        link = self.root / "link"
        link.symlink_to(self.root)
        file = self.root / "file"
        file.write_bytes(b"")
        inner = self.root / "inner"
        inner.mkdir(mode=0o700)
        cases = (
            (self.root / "missing", "missing", FileNotFoundError),
            (file, "not-directory", RuntimeError),
            (link / "inner", "canonical", RuntimeError),
        )
        for path, reason, kind in cases:
            with self.assertRaises(kind) as caught:
                fixture.private_directory(path)
            self.assertEqual(caught.exception._sparkle_directory_reason, reason)
        inner.chmod(0o755)
        with self.assertRaisesRegex(RuntimeError, "^Private Sparkle directory refused$") as caught:
            fixture.private_directory(inner)
        self.assertEqual(caught.exception._sparkle_directory_reason, "mode")
        with mock.patch.object(fixture.os, "geteuid", lambda: os.getuid() + 1):
            with self.assertRaises(RuntimeError) as caught:
                fixture.private_directory(self.root)
        self.assertEqual(caught.exception._sparkle_directory_reason, "owner")
        relative = Path(os.path.relpath(self.root))
        with self.assertRaises(RuntimeError) as caught:
            fixture.private_directory(relative)
        self.assertEqual(caught.exception._sparkle_directory_reason, "not-absolute")
        with mock.patch.object(Path, "lstat", side_effect=PermissionError):
            with self.assertRaises(PermissionError) as caught:
                fixture.private_directory(self.root)
        self.assertEqual(caught.exception._sparkle_directory_reason, "metadata")


if __name__ == "__main__":
    unittest.main()
