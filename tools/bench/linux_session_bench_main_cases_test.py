#!/usr/bin/env python3
# tools/bench/linux_session_bench_main_cases_test.py
"""The whole run of linux-session-bench.py: order, report, exit code, cleanup.

Every phase and the container session are faked; one trace records what the run
asks for and when.
"""

from __future__ import annotations

import contextlib
import io
import json
import runpy
import signal
import stat
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import linux_session_bench_cases_test as base  # noqa: E402

bench = base.bench
KEYBOARD = "Ergopti Bench Keyboard"
BOOT_LINE = (
    "Boot summary: total={}ms (cpu {}ms) heap=1KB stages: menu={}ms(cpu 1ms).\n"
    "Resolving the active keyboard layout\nDaemon ready\n"
)


class Run:
    """One scripted run of main()."""

    def __init__(self, test, options=(), **script):
        self.script, self.trace = script, []
        folder = tempfile.TemporaryDirectory()
        test.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.runtime = self.folder / "runtime"
        self.runtime.mkdir(mode=0o755)
        self.session = self.make_session()
        self.boots = 0
        self.judged = []
        self.code, self.out = self.run(list(options))

    def note(self, *row):
        self.trace.append(row)

    def make_session(self):
        session = types.SimpleNamespace(env={}, daemon=None, daemon_flags=[], root=self.folder)
        for name in ("mount_devices", "start_desktop", "prepare", "stop"):
            setattr(session, name, lambda name=name: self.note(name))
        session.spawn = lambda argv: self.note("spawn", *argv)
        session.tap = lambda *args: self.note("tap", *args)
        session.log_text = lambda: self.log
        session.editor_state = lambda: (self.script.get("editor", "typed MATCH MATCH"), 0)
        return session

    def build_session(self, *args):
        self.note("session", *args)
        return self.session

    def start(self, session, every_trigger=False):
        self.boots += 1
        self.note("start", list(session.daemon_flags), every_trigger)
        total = 100 * self.boots
        self.log = BOOT_LINE.format(total, total - 1, total - 2) + self.script.get("log", "")
        if self.script.get("no_summary") == self.boots:
            self.log = "Daemon ready\n"
        if session.daemon_flags:
            self.log += "[PerfCounters] Interval tray.fill=1/2.0/2.0ms\n"
        session.daemon = types.SimpleNamespace(
            pid=7, poll=lambda: self.script.get("daemon_exit", 0)
        )
        fail = self.script.get("fail_boot")
        if fail and self.boots == 1:
            raise fail
        return 10.0 * self.boots + 0.04

    def stop(self, session):
        self.note("stop")
        return float(self.boots)

    def popen(self, argv, **kwargs):
        self.note("tray", argv[1:], kwargs["env"] is self.session.env, kwargs["text"])
        self.probe_argv, self.probe_stdout = argv, kwargs["stdout"]

        def communicate(timeout):
            self.note("communicate", timeout)
            report = self.script.get("tray", TRAY)
            return ('noise\n{"rounds": []}\n' + json.dumps(report) + "\n", None)

        self.tray_process = types.SimpleNamespace(
            communicate=communicate,
            poll=lambda: self.script.get("tray_exit", 0),
            kill=lambda: self.note("tray kill"),
        )
        return self.tray_process

    def catalogue(self, session, module, keys):
        self.note("catalogue", module.__name__, module.summarize([1])["n"], keys)
        return self.script.get("catalogue", {"ran": True})

    def phases(self):
        first_keys = iter(self.script.get("first_keys", [1.0, None, 3.0]))
        stamp = ([1.0, 3.0], [4.0, 6.0], [0.5], ["sample"])
        return {
            "BenchSession": self.build_session,
            "start_daemon": self.start,
            "stop_daemon": self.stop,
            "first_key": lambda s: self.note("first_key") or next(first_keys, 2.0),
            "bench_keys": lambda s, n: self.note("keys", n) or [2.0, 4.0],
            "bench_hotstrings": lambda s, n: (
                self.note("hotstrings", n) or self.script.get("hotstrings", stamp)
            ),
            "bench_tap_hold": lambda s, n: self.note("tap_holds", n) or ([5.0], ["K 1 1"]),
            "judge_budgets": lambda report: (
                self.judged.append(report) or self.script.get("held", True)
            ),
        }

    def run(self, options):
        def mkdtemp(prefix):
            self.note("mkdtemp", prefix)
            return str(self.runtime)

        fakes = self.phases()
        clock = base.Clock(self.trace)
        out = io.StringIO()
        with (
            mock.patch.multiple(bench, **fakes),
            mock.patch.object(bench, "time", clock),
            mock.patch.object(bench, "DAEMON_DRIVER", None),
            mock.patch.object(bench.tempfile, "mkdtemp", mkdtemp),
            mock.patch.object(bench.subprocess, "Popen", self.popen),
            mock.patch.object(bench.cs, "wait_for", self.wait_for),
            mock.patch.object(bench.os, "killpg", lambda *a: self.note("killpg", *a)),
            mock.patch.object(bench.linux_full_catalogue, "run", self.catalogue),
            mock.patch("sys.argv", ["bench", *options]),
            contextlib.redirect_stdout(out),
        ):
            code = bench.main()
            self.driver = bench.DAEMON_DRIVER
        return code, out.getvalue()

    def wait_for(self, predicate, seconds):
        before = predicate()
        (self.session.root / "tray.ready").write_text("ready")
        self.note("wait_for", before, predicate(), seconds)

    def report(self):
        return json.loads(self.out[self.out.index("{\n") :])

    def names(self, name):
        return [row for row in self.trace if row[0] == name]


TRAY = {
    "rounds": [
        {
            "root_ms": 9.126,
            "submenus": {"A": {"ms": 3.14159, "rows": 4}, "B": {"ms": 2.22, "rows": 1}},
        },
        {"root_ms": 2.0, "submenus": {"A": {"ms": 1.0, "rows": 4}, "B": {"ms": 5.0, "rows": 1}}},
        {"root_ms": 4.0, "submenus": {"A": {"ms": 3.0, "rows": 4}}},
    ]
}


class MainTests(unittest.TestCase):
    def test_a_default_run_drives_every_phase_in_order(self):
        run = Run(self)
        self.assertEqual(run.code, 0)
        head = [
            ("session", "x11", [{"event": 90, "name": KEYBOARD, "kind": "keyboard"}]),
            ("mount_devices",),
            ("mkdtemp", "ergopti-bench-run-"),
            ("start_desktop",),
            ("prepare",),
        ]
        self.assertEqual(run.trace[:5], head)
        fixture = str(bench.HARDWARE / "core/atspi_fixture_app.py")
        self.assertEqual(
            run.trace[5:7],
            [
                ("spawn", sys.executable, fixture, "editor", "--lifetime-seconds", "3600"),
                ("sleep", 2),
            ],
        )
        boot = [("start", [], False), ("sleep", 1.0), ("first_key",)]
        again = [*boot, ("stop",), ("sleep", 0.3)]
        self.assertEqual(run.trace[7 : 7 + 6 * 5 + 3], again * 6 + boot)
        ready = str(run.folder / "tray.ready")
        self.assertEqual(
            run.trace[40:],
            [
                ("tap", KEYBOARD, 57),
                ("sleep", 1.0),
                ("keys", 200),
                ("hotstrings", 30),
                ("tap_holds", 30),
                ("stop",),
                ("tray", ["-c", bench.TRAY_PROBE, ready, "5", "3"], True, True),
                ("wait_for", False, True, 10),
                ("start", ["--tray"], False),
                ("communicate", 180),
                ("stop",),
                ("catalogue", "session_bench", 1, 200),
                ("stop",),
            ],
        )
        self.assertEqual((run.probe_argv[0], run.probe_stdout), (sys.executable, -1))
        self.assertEqual(run.session.env["XDG_RUNTIME_DIR"], str(run.runtime))
        self.assertEqual(stat.S_IMODE(run.runtime.stat().st_mode), 0o700)
        self.assertIsNone(run.driver)
        self.assertEqual(run.judged, [])

    def test_the_report_holds_every_measure(self):
        run = Run(self)
        report = run.report()
        self.assertEqual(report["startup_spawn_to_ready_ms"]["n"], 7)
        self.assertEqual(report["startup_first_run_ms"], 10.0)
        self.assertEqual(report["boot_total_ms"]["max"], 700)
        self.assertEqual(report["boot_cpu_ms"]["max"], 699)
        self.assertEqual(list(report["boot_stages_ms"]), ["menu"])
        self.assertEqual(report["boot_stages_ms"]["menu"]["n"], 7)
        self.assertEqual(report["shutdown_ms"], bench.summarize([1, 2, 3, 4, 5, 6, 7]))
        self.assertEqual(report["layout_resolves_per_boot"], 1)
        self.assertEqual(report["first_key_after_boot_ms"]["n"], 6)
        self.assertEqual(report["bytecode_package_used"], False)
        self.assertEqual(report["bytecode_fallback_warnings"], 0)
        self.assertEqual(report["key_press_to_output_ms"]["median"], 3.0)
        self.assertEqual(report["hotstring_last_key_to_first_row_ms"]["max"], 3.0)
        self.assertEqual(report["hotstring_last_key_to_last_row_ms"]["max"], 6.0)
        self.assertEqual(report["hotstring_typing_per_char_ms"]["max"], 0.5)
        self.assertEqual(report["hotstring_sample_rows"], ["sample"])
        self.assertIs(report["hotstring_editor_intact"], True)
        self.assertEqual(report["hotstring_editor_tail"], "typed MATCH MATCH")
        self.assertEqual(report["tap_hold_release_to_tap_ms"]["max"], 5.0)
        self.assertEqual(report["tap_hold_sample_rows"], ["K 1 1"])
        self.assertEqual(report["daemon_spans"], {})
        self.assertEqual(report["daemon_spans_tray"]["tray.fill"]["n"], 1)
        self.assertEqual(report["full_catalogue"], {"ran": True})
        self.assertTrue(run.out.startswith('{\n  "startup_spawn_to_ready_ms"'))

    def test_the_tray_figures_separate_the_first_open_from_the_re_opens(self):
        report = Run(self).report()
        self.assertEqual(report["startup_with_tray_spawn_to_ready_ms"], 80.0)
        self.assertEqual(report["tray_root_first_ms"], 9.13)
        self.assertEqual(report["tray_root_reopen_ms"], bench.summarize([2.0, 4.0]))
        self.assertEqual(
            report["tray_submenus"],
            {
                "A": {"first_ms": 3.14, "rows": 4, "reopen": bench.summarize([1.0, 3.0])},
                "B": {"first_ms": 2.22, "rows": 1, "reopen": bench.summarize([5.0])},
            },
        )
        self.assertEqual(report["tray_all_submenus_first_ms"], 5.4)
        self.assertNotIn("tray_error", report)

    def test_a_panel_that_saw_no_item_is_reported(self):
        report = Run(self, tray={"error": "no item"}).report()
        self.assertEqual(report["tray_error"], {"error": "no item"})
        self.assertNotIn("tray_submenus", report)

    def test_a_boot_with_no_summary_and_a_bytecode_log_are_told(self):
        report = Run(
            self,
            no_summary=1,
            log="installed bytecode package\nModules load from source\nModules load from source\n",
            editor=None,
        ).report()
        self.assertEqual(report["boot_total_ms"]["n"], 6)
        self.assertEqual(report["bytecode_package_used"], True)
        self.assertEqual(report["bytecode_fallback_warnings"], 2)
        self.assertEqual(
            (report["hotstring_editor_intact"], report["hotstring_editor_tail"]), (False, "")
        )

    def test_the_field_must_hold_every_expansion(self):
        long = "x" * 50 + " MATCH MATCH"
        report = Run(self, editor=long).report()
        self.assertEqual(report["hotstring_editor_tail"], long[-40:])
        self.assertIs(report["hotstring_editor_intact"], True)
        self.assertIs(Run(self, editor=" MATCH").report()["hotstring_editor_intact"], False)
        none = ([], [], [], None)
        silent = Run(self, hotstrings=none, editor="MATCH").report()
        self.assertIs(silent["hotstring_editor_intact"], False)

    def test_a_single_expansion_is_enough_to_judge_the_field(self):
        once = ([1.0], [2.0], [0.5], None)
        report = Run(self, hotstrings=once, editor=" MATCH").report()
        self.assertIs(report["hotstring_editor_intact"], True)

    def test_run_as_a_script_it_answers_the_command_line(self):
        done = subprocess.run(
            [sys.executable, "-B", str(base.BENCH_DIR / "linux-session-bench.py"), "--help"],
            capture_output=True,
            text=True,
        )
        self.assertEqual(done.returncode, 0)
        self.assertIn("--boot-only", done.stdout)

    def test_the_options_size_each_phase(self):
        run = Run(
            self,
            ["--runs", "1", "--keys", "4", "--hotstrings", "5", "--tap-holds", "6"]
            + ["--tray-rounds", "2"],
        )
        self.assertEqual(run.boots, 2)
        self.assertEqual(run.names("keys"), [("keys", 4)])
        self.assertEqual(run.names("hotstrings"), [("hotstrings", 5)])
        self.assertEqual(run.names("tap_holds"), [("tap_holds", 6)])
        self.assertEqual(run.names("tray")[0][1][3], "2")
        self.assertEqual(run.names("catalogue")[0][3], 4)

    def test_boot_only_stops_after_the_boots_and_writes_the_report(self):
        with tempfile.TemporaryDirectory() as folder:
            target = Path(folder, "out.json")
            run = Run(self, ["--boot-only", "--runs", "2", "--json", str(target)])
            text = target.read_text()
            written = json.loads(text)
        self.assertEqual(run.code, 0)
        self.assertEqual(written, run.report())
        self.assertEqual(text + "\n", run.out)
        self.assertEqual(written["shutdown_ms"]["n"], 1)
        self.assertNotIn("key_press_to_output_ms", written)
        self.assertEqual(run.trace[-3:], [("first_key",), ("stop",), ("stop",)])
        self.assertTrue(run.out.startswith('{\n  "startup'))

    def test_boot_only_without_a_file_prints_only(self):
        run = Run(self, ["--boot-only"])
        self.assertEqual((run.code, run.report()["startup_first_run_ms"]), (0, 10.0))

    def test_a_full_report_is_written_as_utf8_and_judged_on_request(self):
        with tempfile.TemporaryDirectory() as folder:
            target = Path(folder, "out.json")
            run = Run(self, ["--json", str(target), "--budgets"], catalogue={"word": "thé"})
            text = target.read_text(encoding="utf-8")
        self.assertEqual((run.code, text), (0, run.out))
        self.assertIn('"thé"', text)
        self.assertEqual(run.judged, [json.loads(text)])

    def test_a_broken_budget_fails_only_when_budgets_are_asked(self):
        self.assertEqual(Run(self, ["--budgets"], held=False).code, 1)
        self.assertEqual(Run(self, held=False).code, 0)

    def test_an_installed_tree_is_booted_from_its_resolved_folder(self):
        run = Run(self, ["--driver", "some/tree", "--boot-only"])
        self.assertEqual(run.driver, Path("some/tree").resolve())

    def test_a_failed_proof_exits_one_and_still_cleans_up(self):
        run = Run(self, fail_boot=bench.cs.ProofFailure("no daemon"), daemon_exit=None)
        self.assertEqual((run.code, run.out), (1, "FAIL no daemon\n"))
        self.assertEqual(run.trace[-2:], [("killpg", 7, signal.SIGKILL), ("stop",)])

    def test_a_missing_environment_exits_two(self):
        run = Run(self, fail_boot=RuntimeError("ENVIRONMENT: need root"), daemon_exit=0)
        self.assertEqual((run.code, run.out), (2, "ENVIRONMENT: need root\n"))
        self.assertEqual(run.names("killpg"), [])
        self.assertEqual(run.trace[-1], ("stop",))

    def test_any_other_error_is_not_swallowed(self):
        with self.assertRaisesRegex(RuntimeError, "boom ENVIRONMENT:"):
            Run(self, fail_boot=RuntimeError("boom ENVIRONMENT:"))

    def test_a_probe_still_running_is_killed(self):
        run = Run(self, tray_exit=None)
        self.assertEqual(run.names("tray kill"), [("tray kill",)])
        self.assertEqual(Run(self).names("tray kill"), [])

    def test_the_help_names_every_option(self):
        out = io.StringIO()
        with (
            mock.patch("sys.argv", ["bench", "--help"]),
            contextlib.redirect_stdout(out),
            self.assertRaises(SystemExit) as raised,
        ):
            bench.main()
        self.assertEqual(raised.exception.code, 0)
        text = " ".join(out.getvalue().split())
        for phrase in (
            "--runs RUNS daemon boots (startup and shutdown samples)",
            "--keys KEYS plain key presses",
            "--hotstrings HOTSTRINGS",
            "--tap-holds TAP_HOLDS",
            "--tray-rounds TRAY_ROUNDS",
            "--json JSON",
            "--budgets exit 1 when a budget is exceeded",
            "--driver DRIVER boot the daemon from this installed tree's linux/ folder",
            "--boot-only measure the boots, then stop",
        ):
            self.assertIn(phrase, text)


class ImportTests(unittest.TestCase):
    def test_the_checkout_session_wins_over_a_namesake_on_the_search_path(self):
        with tempfile.TemporaryDirectory() as decoy:
            Path(decoy, "container_session.py").write_text("")
            with (
                mock.patch.object(sys, "path", [decoy, *sys.path]),
                mock.patch.dict(sys.modules),
            ):
                sys.modules.pop("container_session", None)
                session = runpy.run_path(bench.__file__)["cs"]
        self.assertNotEqual(Path(session.__file__).parent, Path(decoy))


if __name__ == "__main__":
    unittest.main()
