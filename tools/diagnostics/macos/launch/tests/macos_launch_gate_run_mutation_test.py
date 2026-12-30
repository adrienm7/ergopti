# tools/diagnostics/macos/launch/tests/macos_launch_gate_run_mutation_test.py
"""Drive the launch gate run over a fake clock and fake processes.

Native launch behaviour itself is not exercised.
"""

import unittest
import contextlib
from pathlib import Path
import plistlib
import signal
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_app_dirs as app_dirs
import macos_app_relocation as relocation
import macos_engine
import macos_launch_gate as gate
import macos_launch_gate_test as fixtures
from macos_launch_gate_mutation_support import done, Temporary

APP = app_dirs.FOLDER_NAME
ENGINE = f"{APP}Engine"


class RunTests(Temporary):
    """Drive run() over a fake clock and fake processes."""

    def setUp(self):
        super().setUp()
        self.home, self.app = self.root / "home", self.root / f"{APP}.app"
        self.output = self.root / "evidence"
        self.output.mkdir()
        self.launcher = self.app / f"Contents/MacOS/{APP}"
        self.child = macos_engine.engine_executable(self.app)
        for executable in (self.launcher, self.child):
            executable.parent.mkdir(parents=True, exist_ok=True)
            executable.write_text("inert")
        with (self.app / "Contents/Info.plist").open("wb") as handle:
            plistlib.dump({"CFBundleIdentifier": "the.id"}, handle)
        self.clock = [0.0]
        self.alive = {}
        self.killed = []
        self.commands = []
        self.ready_at = 0
        self.logs = "[t] embedded Hammerspoon bootstrap logger configured\n"
        self.pids = {APP: [41], ENGINE: [42]}
        self.dies_at = {}
        self.sample_error = None

    def processes(self, executable):
        name = executable.name
        if not self.alive.get(name) or self.clock[0] >= self.dies_at.get(name, 1e9):
            return []
        return list(self.pids[name])

    def native(self, arguments, **options):
        self.commands.append((list(arguments), options))
        if arguments[0] == "open":
            self.alive = {APP: True, ENGINE: True}
            return done(arguments, 3, "", "open says")
        if arguments[0] == "sample" and self.sample_error:
            raise self.sample_error
        return done(arguments, 0, " arm64\n", "")

    def kill(self, pid, signum):
        self.killed.append((pid, signum))
        for name, pids in self.pids.items():
            if pid in pids:
                self.alive[name] = False

    def run_gate(self, scenario="plain_open", quit_stops=True, **patches):
        def sleep(seconds):
            self.clock[0] += seconds

        def driver(state):
            if self.clock[0] < self.ready_at:
                return ""
            return fixtures.helper_line(self.launcher) + "Onboarding wizard opened.\n"

        def quit_owned(bundle_id, executables, evidence):
            self.quit_arguments = (bundle_id, executables)
            if quit_stops:
                self.alive = {}
            return 0.5

        replaced = {
            "seed": mock.Mock(return_value={"logs_dir": self.home / "logs", "symlinks": []}),
            "processes": self.processes,
            "driver_logs": driver,
            "read_text": lambda path: (
                self.logs if Path(path).name == app_dirs.LAUNCHER_LOG_NAME else "boot"
            ),
            "quit_application": quit_owned,
            "collect": mock.Mock(return_value={"errors": ["collected error"], "windows": "w"}),
        }
        replaced.update(patches)
        self.replaced = replaced
        with contextlib.ExitStack() as stack:
            for name, value in replaced.items():
                stack.enter_context(mock.patch.object(gate, name, value))
            stack.enter_context(mock.patch.object(gate.Path, "home", return_value=self.home))
            stack.enter_context(mock.patch.object(gate.subprocess, "run", self.native))
            stack.enter_context(mock.patch.object(gate.os, "kill", self.kill))
            stack.enter_context(mock.patch.object(gate.time, "monotonic", lambda: self.clock[0]))
            stack.enter_context(mock.patch.object(gate.time, "sleep", sleep))
            return gate.run(self.app, self.output, scenario, "tag")

    def test_healthy_run_observes_fifteen_seconds_and_reports_exactly(self):
        self.ready_at = 3
        report = self.run_gate(collect=mock.Mock(return_value={"errors": [], "windows": "w"}))
        self.assertEqual(report["failures"], [])
        self.assertEqual(self.clock[0], 18)
        self.assertEqual(report["samples"][0], {"seconds": 0.0, "alive": True})
        self.assertEqual(len(report["samples"]), 19)
        self.assertEqual(
            {k: v for k, v in report.items() if k != "samples"},
            {
                "scenario": "plain_open",
                "machine": "arm64",
                "open": {"code": 3, "stderr": "open says"},
                "owned_windows": "w",
                "quit_seconds": 0.5,
                "alive_after_window": True,
                "failures": [],
            },
        )
        self.assertEqual(
            self.commands[0], (["uname", "-m"], {"capture_output": True, "text": True})
        )
        self.assertEqual(
            self.commands[1],
            (["open", str(self.app)], {"capture_output": True, "text": True, "timeout": 15}),
        )
        self.assertEqual(self.quit_arguments, ("the.id", (self.launcher, self.child)))
        self.assertEqual(self.killed, [])
        self.assertEqual(self.replaced["seed"].call_args.args[:3], ("plain_open", self.home, "tag"))

    def test_startup_without_a_marker_stops_at_ninety_seconds(self):
        self.ready_at = 1e9
        report = self.run_gate()
        self.assertEqual(self.clock[0], 90)
        self.assertIn("no driver log appeared under the configured logs folder", report["failures"])

    def test_a_vanished_launcher_is_given_five_seconds(self):
        self.ready_at = 1e9
        self.dies_at = {APP: 2}
        report = self.run_gate()
        self.assertEqual(self.clock[0], 6)
        self.assertIsNone(report["quit_seconds"])
        self.assertFalse(report["alive_after_window"])
        self.assertFalse(report["samples"][-1]["alive"])

    def test_a_launcher_verdict_ends_the_wait(self):
        self.ready_at = 1e9
        self.logs = "FATAL: stop\n"
        self.run_gate()
        self.assertEqual(self.clock[0], 0)

    def test_survivors_are_sampled_killed_and_failures_reported(self):
        self.sample_error = OSError("no sample")
        report = self.run_gate(quit_stops=False)
        samples = [call for call in self.commands if call[0][0] == "sample"]
        self.assertEqual(
            samples,
            [
                (
                    ["sample", str(pid), "2", "-file", str(self.output / f"sample-{name}.txt")],
                    {"capture_output": True, "timeout": 60, "check": True},
                )
                for pid, name in ((41, "launcher"), (42, "hammerspoon"))
            ],
        )
        self.assertEqual(self.killed, [(41, signal.SIGKILL), (42, signal.SIGKILL)])
        expected = [
            "collected error",
            "launcher sample failed: OSError: no sample",
            "hammerspoon sample failed: OSError: no sample",
        ]
        self.assertEqual(report["diagnostic_errors"], expected)
        self.assertEqual(report["failures"][-3:], expected)

    def test_a_process_that_left_before_its_kill_is_accepted(self):
        def gone(pid, signum):
            self.alive = {}
            raise ProcessLookupError

        self.kill = gone
        report = self.run_gate(
            quit_stops=False, collect=mock.Mock(return_value={"errors": [], "windows": "w"})
        )
        self.assertNotIn("diagnostic_errors", report)

    def test_a_missing_executable_or_dirty_runner_is_refused(self):
        self.alive = {ENGINE: True}
        with self.assertRaisesRegex(RuntimeError, "fresh runner"):
            self.run_gate()
        self.alive = {APP: True}
        with self.assertRaisesRegex(RuntimeError, "fresh runner"):
            self.run_gate()
        self.alive = {}
        log = self.home / app_dirs.LOGS_RELATIVE / app_dirs.LAUNCHER_LOG_NAME
        log.parent.mkdir(parents=True)
        log.write_text("old")
        with self.assertRaisesRegex(RuntimeError, "fresh runner"):
            self.run_gate()
        self.child.unlink()
        with self.assertRaisesRegex(RuntimeError, "missing its executables"):
            self.run_gate()
        self.assertEqual(self.commands, [])

    def relocation(self, scenario, running):
        opened = self.root / f"moved/{APP}.app"
        moved = mock.Mock()
        moved.enter.return_value = opened
        moved.candidates.return_value = [opened]
        with mock.patch.object(relocation, "Relocation", return_value=moved) as made:
            report = self.run_gate(scenario, running_bundle=mock.Mock(return_value=running))
        made.assert_called_once_with(scenario, self.app, self.home)
        return moved, opened, report

    def test_relocated_run_opens_the_moved_bundle_and_restores_it(self):
        running = self.root / f"running/{APP}.app"
        moved, opened, report = self.relocation("translocated", running)
        self.assertEqual(report["opened_bundle"], str(opened))
        self.assertEqual(report["running_bundle"], str(running))
        self.assertEqual(self.commands[1][0], ["open", "-n", str(opened)])
        self.assertEqual(self.quit_arguments[1][0], running / f"Contents/MacOS/{APP}")
        self.assertEqual(self.quit_arguments[1][1], macos_engine.engine_executable(running))
        moved.leave.assert_called_once_with()

    def test_translocation_that_never_ran_is_a_failure_only_for_translocation(self):
        message = "macOS did not run the approved download from an App Translocation mount"
        moved, opened, report = self.relocation("translocated", None)
        self.assertIsNone(report["running_bundle"])
        self.assertIn(message, report["failures"])
        self.commands.clear()
        self.clock[0] = 0
        self.alive = {}
        moved, opened, report = self.relocation("spaced_accented_path", None)
        self.assertNotIn(message, report["failures"])

    def test_a_half_entered_relocation_is_left(self):
        moved = mock.Mock()
        moved.enter.side_effect = RuntimeError("half")
        with (
            mock.patch.object(relocation, "Relocation", return_value=moved),
            self.assertRaisesRegex(RuntimeError, "half"),
        ):
            self.run_gate("translocated")
        moved.leave.assert_called_once_with()

    def test_a_relocated_application_that_will_not_stop_keeps_its_location(self):
        self.kill = lambda pid, signum: None
        opened = self.root / f"moved/{APP}.app"
        moved = mock.Mock()
        moved.enter.return_value = opened
        moved.candidates.return_value = [opened]
        with mock.patch.object(relocation, "Relocation", return_value=moved):
            report = self.run_gate(
                "translocated", quit_stops=False, running_bundle=mock.Mock(return_value=None)
            )
        moved.leave.assert_not_called()
        self.assertIn(
            "Relocation could not be undone: RuntimeError: the relocated application did not stop",
            report["failures"],
        )


if __name__ == "__main__":
    unittest.main()
