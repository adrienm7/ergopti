#!/usr/bin/env python3
# tools/bench/macos-metrics/run_cases_test.py
"""Process ownership, cleanup and the receipt of the macOS metrics supervisor.

The native library, Launch Services and the clock are faked, so nothing is
launched and no process of this machine is signaled.
"""

from __future__ import annotations

import contextlib
import ctypes
import importlib.util
import io
import json
import signal
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "lib" / "_generated"))

from repo_paths import rel  # noqa: E402  (the generated projection)

spec = importlib.util.spec_from_file_location("metrics_run", HERE / "run.py")
run = importlib.util.module_from_spec(spec)
spec.loader.exec_module(run)

EXE = Path("/scratch/Hammerspoon.app/Contents/MacOS/Hammerspoon")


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

    def test_only_the_entries_the_system_filled_are_read(self):
        processes, _, _ = native({5: str(EXE), 9: str(EXE)}, used=4)
        self.assertEqual(processes.matching(EXE), [5])

    def test_a_failed_enumeration_is_refused(self):
        for options, message in (
            ({"size": 0}, "native process enumeration failed$"),
            ({"size": -1}, "native process enumeration failed$"),
            ({"used": 0}, "failed or overflowed"),
            ({"used": -4}, "failed or overflowed"),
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


class Clock:
    def __init__(self, start=50.0):
        self.now, self.sleeps, self.reads = start, [], 0

    def monotonic(self):
        self.reads += 1
        if self.reads > 100000:
            raise AssertionError("the supervisor waits for ever")
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds


class Owners:
    """Processes that leave after the signals that stop them."""

    def __init__(self, stops_on, pids=(11,)):
        self.stops_on, self.pids, self.sent = stops_on, list(pids), []

    def matching(self, executable):
        return list(self.pids)

    def signal(self, pid, executable, kind):
        self.sent.append((pid, executable, kind))
        if kind == self.stops_on:
            self.pids.remove(pid)


class Launcher:
    def __init__(self, waits=()):
        self.waits, self.log = list(waits), []

    def wait(self, timeout):
        self.log.append(("wait", timeout))
        if self.waits and self.waits.pop(0):
            raise subprocess.TimeoutExpired("open", timeout)

    def terminate(self):
        self.log.append("terminate")

    def kill(self):
        self.log.append("kill")


class CleanupTests(unittest.TestCase):
    def clean(self, owners, launcher):
        clock = Clock()
        with mock.patch.object(run, "time", clock):
            run.cleanup(owners, EXE, launcher)
        return clock

    def test_no_owner_left_only_waits_for_the_launcher(self):
        owners, launcher = Owners(None, ()), Launcher()
        clock = self.clean(owners, launcher)
        self.assertEqual((owners.sent, clock.sleeps), ([], []))
        self.assertEqual(launcher.log, [("wait", 3)])

    def test_a_polite_stop_is_enough(self):
        owners = Owners(signal.SIGTERM, (11, 12))
        clock = self.clean(owners, Launcher())
        self.assertEqual(owners.sent, [(11, EXE, signal.SIGTERM), (12, EXE, signal.SIGTERM)])
        self.assertEqual(clock.sleeps, [0.1])

    def test_a_stubborn_process_is_killed_after_five_seconds(self):
        owners = Owners(signal.SIGKILL)
        clock = self.clean(owners, Launcher())
        kinds = [kind for _, _, kind in owners.sent]
        self.assertEqual(kinds[-1], signal.SIGKILL)
        self.assertEqual(set(kinds[:-1]), {signal.SIGTERM})
        self.assertAlmostEqual(sum(clock.sleeps[:-1]), 5.0, delta=0.11)

    def test_a_process_that_survives_both_is_an_error_and_keeps_the_launcher(self):
        owners, launcher = Owners(None), Launcher()
        clock = Clock()
        with mock.patch.object(run, "time", clock):
            with self.assertRaisesRegex(RuntimeError, "exact Hammerspoon owner did not exit"):
                run.cleanup(owners, EXE, launcher)
        self.assertEqual(set(clock.sleeps), {0.1})
        self.assertAlmostEqual(clock.now, 58.0, delta=0.21)
        kinds = [kind for _, _, kind in owners.sent]
        self.assertAlmostEqual(kinds.count(signal.SIGKILL), 31, delta=1)
        self.assertEqual(launcher.log, [])

    def test_a_launcher_that_lingers_is_terminated_then_killed(self):
        launcher = Launcher([True, False])
        self.clean(Owners(None, ()), launcher)
        self.assertEqual(launcher.log, [("wait", 3), "terminate", ("wait", 3)])
        launcher = Launcher([True, True, False])
        self.clean(Owners(None, ()), launcher)
        self.assertEqual(launcher.log, [("wait", 3), "terminate", ("wait", 3), "kill", ("wait", 3)])


RECEIPT = dict(
    status="ok", manifest_ms=[0] * 11, rows=224, ui="unmeasured", runtime="native Hammerspoon"
)


class Supervisor:
    """One run of main() against a scripted Launch Services."""

    def __init__(self, test, **script):
        folder = tempfile.TemporaryDirectory()
        test.addCleanup(folder.cleanup)
        self.folder = Path(folder.name).resolve()
        self.script = script
        self.app = self.folder / "Hammerspoon.app"
        (self.app / "Contents/MacOS").mkdir(parents=True)
        (self.app / "Contents/MacOS/Hammerspoon").write_text("x")
        self.scratch = self.folder / "scratch"
        self.scratch.mkdir()
        self.output = self.folder / "deep" / "out"
        self.clock, self.copies, self.launched, self.cleaned = Clock(), [], [], []
        self.polls = 0

    def copy(self, command, **options):
        self.copies.append((command, options))
        if self.script.get("copy_fails"):
            raise RuntimeError("ditto failed")

    def popen(self, command, **options):
        self.launched.append((command, options))
        options["stdout"].write(b"launch output\n")
        return types.SimpleNamespace(poll=self.poll)

    def poll(self):
        self.polls += 1
        steps = self.script.get("steps", {})
        if self.polls in steps:
            (self.output / "result.json").write_text(steps[self.polls], encoding="utf-8")
        return self.script.get("exit")

    def cleanup(self, native, executable, launcher):
        self.cleaned.append((native, executable))
        if "cleanup_error" in self.script:
            raise RuntimeError(self.script["cleanup_error"])

    def main(self, *arguments, platform="darwin"):
        first = self.script.get("first")
        matching = self.script.get("owners", lambda exe: [1])
        native_ = types.SimpleNamespace(matching=matching)
        self.native = native_

        def popen(command, **options):
            process = self.popen(command, **options)
            if first is not None:
                (self.output / "result.json").write_text(first, encoding="utf-8")
            return process

        def mkdtemp(prefix):
            self.prefix = prefix
            return str(self.scratch)

        out, err = io.StringIO(), io.StringIO()
        arguments = arguments or ("--app", str(self.app), "--output", str(self.output))
        with (
            mock.patch.object(run.sys, "platform", platform),
            mock.patch.object(run.sys, "argv", ["run.py", *arguments]),
            mock.patch.object(run.subprocess, "run", self.copy),
            mock.patch.object(run.subprocess, "Popen", popen),
            mock.patch.object(run.tempfile, "mkdtemp", mkdtemp),
            mock.patch.object(run, "NativeProcesses", lambda: native_),
            mock.patch.object(run, "cleanup", self.cleanup),
            mock.patch.object(run, "time", self.clock),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            try:
                self.code = run.main()
            except SystemExit as stop:
                self.code = stop.code
        self.out, self.err = out.getvalue(), err.getvalue()
        return self

    def report(self):
        text = (self.output / "supervisor.json").read_text(encoding="utf-8")
        assert text.endswith("}\n") and text.startswith('{\n  "status"'), text
        assert json.loads(text) == json.loads(self.out)
        return json.loads(text)


class MainTests(unittest.TestCase):
    def test_a_valid_receipt_is_reported_and_exits_zero(self):
        run_ = Supervisor(self, first=json.dumps(RECEIPT)).main()
        self.assertEqual(run_.code, 0)
        self.assertEqual(
            run_.report(),
            {
                "status": "ok",
                "ui": "unmeasured",
                "scratch": str(run_.scratch),
                "native_process_observed": True,
                "gui_paint": "unmeasured",
                "result": RECEIPT,
                "cleanup": "confirmed",
            },
        )
        executable = run_.scratch / "Hammerspoon.app/Contents/MacOS/Hammerspoon"
        self.assertEqual(run_.cleaned, [(run_.native, executable)])
        self.assertEqual(run_.prefix, "ergopti-metrics-hs-")

    def test_an_isolated_copy_is_launched_with_its_own_config(self):
        run_ = Supervisor(self, first=json.dumps(RECEIPT)).main()
        copy = str(run_.scratch / "Hammerspoon.app")
        self.assertEqual(
            run_.copies,
            [(["/usr/bin/ditto", str(run_.app), copy], {"check": True, "timeout": 60})],
        )
        command, options = run_.launched[0]
        self.assertEqual(
            command,
            ["/usr/bin/open", "-n", "-g", "-W", copy, "--args", "-MJConfigFile"]
            + [str(run_.scratch / "init.lua")],
        )
        self.assertEqual(options["stderr"], subprocess.STDOUT)
        self.assertEqual((run_.output / "launch.log").read_bytes(), b"launch output\n")
        self.assertEqual((run_.scratch / "init.lua").read_bytes(), (HERE / "init.lua").read_bytes())
        config = json.loads((run_.scratch / "bench-config.json").read_text(encoding="utf-8"))
        self.assertEqual(
            config, {"repo_root": str(HERE.parents[2]), "output_dir": str(run_.output)}
        )
        self.assertTrue((HERE.parents[2] / rel("tools", "bench")).is_dir())

    def test_a_receipt_still_being_written_is_read_again(self):
        run_ = Supervisor(self, first="{")
        sleep = run_.clock.sleep

        def publish(seconds):
            sleep(seconds)
            if len(run_.clock.sleeps) == 2:
                (run_.output / "result.json").write_text(json.dumps(RECEIPT), encoding="utf-8")

        run_.clock.sleep = publish
        run_.main()
        self.assertEqual(run_.code, 0)
        self.assertEqual(run_.clock.sleeps, [0.05, 0.05])

    def test_the_receipt_may_arrive_later(self):
        run_ = Supervisor(self, steps={3: json.dumps(RECEIPT)}).main()
        self.assertEqual((run_.code, run_.clock.sleeps), (0, [0.05] * 3))

    def test_a_process_seen_once_counts_after_it_left(self):
        seen = iter([[1]])
        run_ = Supervisor(
            self, steps={2: json.dumps(RECEIPT)}, owners=lambda exe: next(seen, [])
        ).main()
        self.assertEqual(run_.code, 0)

    def fails(self, run_, message):
        self.assertEqual(run_.code, 1)
        report = run_.report()
        self.assertEqual((report["status"], report["error"]), ("error", message))
        self.assertEqual(report["ui"], "unmeasured")
        return report

    def test_a_receipt_with_no_observed_process_is_refused(self):
        run_ = Supervisor(self, first=json.dumps(RECEIPT), owners=lambda exe: []).main()
        report = self.fails(run_, "no exact native Hammerspoon process was observed")
        self.assertNotIn("result", report)

    def test_an_invalid_receipt_is_refused(self):
        run_ = Supervisor(self, first=json.dumps(dict(RECEIPT, rows=1))).main()
        self.fails(run_, "native benchmark result has an invalid measurement contract")

    def test_a_launcher_that_exits_without_receipt_fails(self):
        run_ = Supervisor(self, exit=0).main()
        self.fails(run_, "Launch Services exited before a benchmark receipt")

    def test_no_receipt_within_a_minute_fails(self):
        run_ = Supervisor(self).main()
        self.fails(run_, "native benchmark exceeded the 60-second deadline")
        self.assertAlmostEqual(run_.clock.now, 110.0, delta=0.051)

    def test_a_cleanup_failure_alone_fails_the_run(self):
        run_ = Supervisor(self, first=json.dumps(RECEIPT), cleanup_error="stuck").main()
        report = self.fails(run_, "cleanup: stuck")
        self.assertNotIn("cleanup", report)

    def test_both_failures_are_told(self):
        run_ = Supervisor(self, exit=1, cleanup_error="stuck").main()
        self.fails(run_, "Launch Services exited before a benchmark receipt; cleanup: stuck")

    def test_a_copy_that_fails_launches_and_cleans_nothing(self):
        run_ = Supervisor(self, copy_fails=True).main()
        report = self.fails(run_, "ditto failed")
        self.assertEqual((run_.launched, run_.cleaned), ([], []))
        self.assertNotIn("cleanup", report)

    def test_another_platform_is_refused_before_anything(self):
        run_ = Supervisor(self).main(platform="linux")
        self.assertEqual(run_.code, 2)
        self.assertIn("unsupported: requires native macOS and Hammerspoon", run_.err)
        self.assertFalse(run_.output.exists())

    def test_the_app_must_be_hammerspoon(self):
        run_ = Supervisor(self)
        run_.main("--app", str(run_.folder), "--output", str(run_.output))
        self.assertEqual(run_.code, 2)
        self.assertIn("--app must identify Hammerspoon.app", run_.err)
        self.assertFalse(run_.output.exists())
        with self.assertRaises(FileNotFoundError):
            run_.main("--app", str(run_.folder / "no"), "--output", str(run_.output))

    def test_an_existing_result_directory_is_never_reused(self):
        run_ = Supervisor(self)
        run_.output.mkdir(parents=True)
        with self.assertRaises(FileExistsError):
            run_.main()
        self.assertEqual(run_.copies, [])

    def test_both_options_are_required(self):
        for arguments, missing in (
            (("--output", "x"), "--app"),
            (("--app", "x"), "--output"),
        ):
            run_ = Supervisor(self).main(*arguments)
            self.assertEqual(run_.code, 2)
            self.assertIn(f"arguments are required: {missing}", run_.err)

    def test_the_help_explains_the_tool_and_its_output(self):
        run_ = Supervisor(self).main("--help")
        text = " ".join(run_.out.split())
        self.assertIn("Supervise a real, isolated Hammerspoon reader benchmark", text)
        self.assertIn("fresh, nonexistent result directory", text)


if __name__ == "__main__":
    unittest.main()
