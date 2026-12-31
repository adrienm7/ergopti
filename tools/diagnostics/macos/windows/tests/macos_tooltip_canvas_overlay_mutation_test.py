#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_tooltip_canvas_overlay_mutation_test.py
"""Judge the private script overlay the canvas probe builds, fences and reports."""

import plistlib
import shutil
import sys
import unittest
from pathlib import Path
from types import ModuleType
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "launch"))
import macos_engine
from macos_tooltip_canvas_mutation_test import Temporary, canvas, sha, write

SOURCES = str(Path(rel("ergoptia.macos")).parent)
LUA = str(Path(rel("ergoptia.macos", "a.lua")).relative_to(SOURCES))
EXECUTABLE = "Contents/MacOS/Hammerspoon"


class ScriptOverlay(Temporary):
    def setUp(self):
        super().setUp()
        self.app = self.root / "Copied.app"
        self.plist = self.app / "Contents/Info.plist"
        write(self.plist, plistlib.dumps({"CFBundleIdentifier": "domain.id"}))
        write(self.app / EXECUTABLE, b"engine")
        self.source = self.root / "source"
        write(self.source / SOURCES / LUA, b"a")
        # A file beside the frozen sources is not one of them.
        write(self.source / "beside.txt", b"beside")
        self.scratch = self.root / "scratch"
        self.output = self.root / "output"
        self.overlay = self.scratch / "script-native-overlay.app"
        self.admitted_sha = sha(b"engine")
        self.processes = []
        self.during = lambda: None
        self.owner = {
            "closed": True,
            "reservation_lost": False,
            "live_group_members": [],
            "worker_pid": 1,
            "group_id": 1,
        }
        self.canvas = {"status": "ok", "cleanup_errors": [], "native_owner": self.owner}

    def embedded(self):
        return macos_engine.engine_bundle(self.overlay)

    def run_scope(self):
        for folder in (self.scratch, self.output):
            shutil.rmtree(folder, ignore_errors=True)
            folder.mkdir()
        self.admissions, self.fences, self.constructed, self.dittos = [], [], [], []
        test = self

        class Bootstrap:
            def __init__(self, overlay, output, domain, processes, *, executable):
                mode = output.stat().st_mode & 0o777 if output.is_dir() else None
                test.constructed.append((overlay, output, mode, domain, processes, executable))

            def observe(self, name):
                test.observed = name
                test.during()
                return "raw"

        bootstrap = ModuleType("hs_native_bootstrap_probe")
        bootstrap.NativeStartupBootstrap = Bootstrap
        bootstrap.CONTRACT, bootstrap.QUALIFICATION = "contract", "qualification"
        scope = ModuleType("hs_script_scope_probe")
        scope.require_summary = lambda *arguments: {"summary": arguments}
        gate = ModuleType("macos_launch_gate")
        gate.processes = lambda executable: self.processes
        self.processes_function = gate.processes

        def ditto(command, **options):
            self.dittos.append((command, options, Path(command[2]).parent.is_dir()))
            shutil.copytree(command[1], command[2])

        def admit(*arguments):
            self.admissions.append(arguments)
            return {"executable_sha256": self.admitted_sha}

        modules = {
            "hs_native_bootstrap_probe": bootstrap,
            "hs_script_scope_probe": scope,
            "macos_launch_gate": gate,
        }
        with (
            mock.patch.dict(sys.modules, modules),
            mock.patch.object(canvas.subprocess, "run", ditto),
            mock.patch.object(canvas, "admit_runtime", admit),
        ):
            return canvas.qualify_script_scope(
                self.app,
                self.source,
                self.scratch,
                self.output,
                "1.1.1",
                self.canvas,
                lambda: self.fences.append("unchanged"),
            )

    def test_overlay_and_receipt(self):
        outcome = self.run_scope()
        embedded = self.embedded()
        executable = embedded / EXECUTABLE
        script_output = self.output / "script-scope"
        self.assertEqual(self.overlay.stat().st_mode & 0o777, 0o700)
        self.assertEqual(
            self.dittos,
            [
                (
                    ["/usr/bin/ditto", str(self.app), str(embedded)],
                    {"check": True, "timeout": 60},
                    True,
                )
            ],
        )
        self.assertEqual(self.admissions, [(embedded, "1.1.1", self.output, "script-overlay")])
        self.assertEqual(self.fences, ["unchanged"] * 3)
        self.assertEqual(
            self.constructed,
            [
                (
                    self.overlay,
                    script_output,
                    0o700,
                    "domain.id",
                    self.processes_function,
                    executable,
                )
            ],
        )
        self.assertEqual(self.observed, "script_scope")
        self.assertEqual((self.overlay / "Contents/Resources" / SOURCES / LUA).read_bytes(), b"a")
        self.assertEqual(
            outcome,
            {
                "status": "ok",
                "native_execution": "executed",
                "source_layout": "private diagnostic overlay",
                "installed_package": "unmeasured",
                "runtime": {"executable_sha256": sha(b"engine")},
                "measurement": {
                    "summary": ("raw", executable, "domain.id", "contract", "qualification")
                },
            },
        )

    def test_a_canvas_failure_or_unsettled_owner_blocks_before_any_copy(self):
        good, owner = dict(self.canvas), dict(self.owner)
        for change in ({"status": "error"}, {"cleanup_errors": ["x"]}):
            self.canvas = {**good, **change}
            self.refused("Canvas failure blocks native Script qualification", self.run_scope)
        unsettled = "Canvas native reservation has not settled"
        for change in (
            {"closed": 1},
            {"reservation_lost": None},
            {"live_group_members": [2]},
            {"worker_pid": True, "group_id": True},
            {"worker_pid": 0, "group_id": 0},
            {"group_id": 2},
            {"group_id": 1.0},
        ):
            self.canvas = {**good, "native_owner": {**owner, **change}}
            self.refused(unsettled, self.run_scope)
        self.canvas = {**good, "native_owner": None}
        self.refused(unsettled, self.run_scope)
        self.assertEqual((self.fences, self.dittos), ([], []))

    def test_overlay_identity_is_fenced(self):
        self.admitted_sha = "0"
        self.refused("Native Script overlay executable differs", self.run_scope)
        self.admitted_sha = sha(b"engine")
        for info in ({}, {"CFBundleIdentifier": ""}, {"CFBundleIdentifier": 1}):
            self.plist.write_bytes(plistlib.dumps(info))
            self.refused("Native Script runtime has no actual preference domain", self.run_scope)
            self.assertEqual(self.constructed, [])

    def test_a_copy_that_lost_bytes_is_refused_before_observation(self):
        real = shutil.copytree

        def lossy(source, destination, *args, **options):
            real(source, destination, *args, **options)
            if Path(destination).name == Path(SOURCES).name:
                (Path(destination) / LUA).write_bytes(b"other")

        with mock.patch.object(canvas.shutil, "copytree", lossy):
            self.refused("Native Script source copy differs: " + LUA, self.run_scope)
        self.assertEqual(self.constructed, [])

    def test_drift_and_leftover_processes_after_observation_are_refused(self):
        self.processes = [1]
        self.refused("Native Script overlay process remains live", self.run_scope)
        self.processes = []
        self.during = lambda: (self.overlay / "Contents/Resources" / SOURCES / LUA).write_bytes(
            b"z"
        )
        self.refused("Native Script source drifted: " + LUA, self.run_scope)
        self.during = lambda: (self.embedded() / EXECUTABLE).write_bytes(b"z")
        self.refused("Native Script overlay executable drifted", self.run_scope)


if __name__ == "__main__":
    unittest.main()
