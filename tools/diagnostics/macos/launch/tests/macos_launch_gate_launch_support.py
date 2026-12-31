#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_launch_gate_launch_support.py
"""An installed application, a simulated clock and a process table for run().

open, sample, kill and every native owner are fakes; the verdict is replaced so
a test reads the observation run() hands to it.
"""

import contextlib
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_engine  # noqa: E402
import macos_launch_gate as gate  # noqa: E402
from macos_launch_gate_mutation_support import done  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]


def bundle_executables(bundle):
    return bundle / f"Contents/MacOS/{APP}", macos_engine.engine_executable(bundle)


class World(unittest.TestCase):
    """An installed application, a clock and a process table."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.home, self.output = self.root / "home", self.root / "evidence"
        self.output.mkdir()
        self.app = self.root / f"{APP}.app"
        self.launcher, self.child = bundle_executables(self.app)
        for executable in (self.launcher, self.child):
            executable.parent.mkdir(parents=True, exist_ok=True)
            executable.write_text("inert")
        with (self.app / "Contents/Info.plist").open("wb") as handle:
            plistlib.dump({"CFBundleIdentifier": "the.id"}, handle)
        self.now = 0.0
        self.sleeps = []
        self.table = {}
        self.runs = [self.app]
        self.child_pids = [42]
        self.commands = []
        self.killed = []
        self.quits = []
        self.ready_at = 0.0
        self.dies_at = {}
        self.launcher_log = "configured\n"
        self.open_error = None
        self.open_takes = 0.0
        self.sample_error = None
        self.quit_stops = True
        self.kill_effect = self.remove
        self.observation = None
        self.collected = {"errors": [], "windows": "w"}
        self.collect = mock.Mock(side_effect=lambda *a: self.collected)

    def processes(self, executable):
        if self.now >= self.dies_at.get(executable, float("inf")):
            return []
        return list(self.table.get(executable, []))

    def command(self, arguments, **options):
        self.commands.append((list(arguments), options))
        if arguments[0] == "open":
            self.now += self.open_takes
            if self.open_error:
                raise self.open_error
            for bundle in self.runs:
                launcher, child = bundle_executables(bundle)
                self.table.update({launcher: [41], child: list(self.child_pids)})
            return done(arguments, 3, "", "open says")
        if arguments[0] == "sample" and self.sample_error:
            raise self.sample_error
        return done(arguments, 0, " arm64\n", "")

    def remove(self, pid):
        for pids in self.table.values():
            if pid in pids:
                pids.remove(pid)

    def kill(self, pid, signum):
        self.killed.append((pid, signum))
        self.kill_effect(pid)

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds

    def quit_application(self, bundle_id, executables, evidence):
        self.quits.append((bundle_id, executables, evidence))
        if self.quit_stops:
            self.table.clear()
        return 0.5

    def evaluate(self, scenario, observation):
        self.observation = observation
        return ["verdict"]

    def launch(self, scenario="plain_open", **patches):
        replaced = {
            "seed": mock.Mock(return_value={"logs_dir": self.home / "logs", "symlinks": []}),
            "check_state": mock.Mock(return_value=["damage"]),
            "processes": self.processes,
            "driver_logs": lambda state: (
                gate.ready_marker(scenario) if self.now >= self.ready_at else ""
            ),
            "read_text": lambda path: (
                self.launcher_log if Path(path).name == gate.LAUNCHER_LOG_NAME else "boot"
            ),
            "quit_application": self.quit_application,
            "collect": self.collect,
            "evaluate": self.evaluate,
            "bounded_refusal": lambda error: f"R:{error}",
        }
        replaced.update(patches)
        self.seeded, self.checked = replaced["seed"], replaced["check_state"]
        with contextlib.ExitStack() as stack:
            for name, value in replaced.items():
                stack.enter_context(mock.patch.object(gate, name, value))
            stack.enter_context(mock.patch.object(gate.Path, "home", return_value=self.home))
            stack.enter_context(mock.patch.object(gate.subprocess, "run", self.command))
            stack.enter_context(mock.patch.object(gate.os, "kill", self.kill))
            stack.enter_context(mock.patch.object(gate.time, "monotonic", lambda: self.now))
            stack.enter_context(mock.patch.object(gate.time, "sleep", self.sleep))
            return gate.run(self.app, self.output, scenario, "tag")
