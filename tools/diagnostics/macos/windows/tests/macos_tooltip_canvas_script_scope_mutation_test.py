#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_tooltip_canvas_script_scope_mutation_test.py
"""Pin the native script-scope overlay that follows the canvas."""

import plistlib
import shutil
import sys
import unittest
from pathlib import Path
from types import ModuleType
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS, rel

from macos_tooltip_canvas_mutation_test import (
    Temporary,
    canvas,
    sha,
    write,
)

APP = PRODUCTS["app.file_stem"]


class ScriptScope(Temporary):
    def setUp(self):
        super().setUp()
        self.app = self.root / "Copied.app"
        write(
            self.app / "Contents/Info.plist",
            plistlib.dumps({"CFBundleIdentifier": "domain.id"}),
        )
        write(self.app / "Contents/MacOS/Hammerspoon", b"engine")
        self.source = self.root / "source"
        write(self.source / rel("ergoptia.macos", "a.lua"), b"a")
        self.scratch = self.root / "scratch"
        self.output = self.root / "output"
        self.scratch.mkdir()
        self.output.mkdir()
        self.admitted_sha = sha(b"engine")
        self.processes = []
        self.during = None
        self.canvas = {
            "status": "ok",
            "cleanup_errors": [],
            "native_owner": {
                "closed": True,
                "reservation_lost": False,
                "live_group_members": [],
                "worker_pid": 1,
                "group_id": 1,
            },
        }
        self.checks = []

    def run_scope(self):
        shutil.rmtree(self.scratch / "script-native-overlay.app", ignore_errors=True)
        shutil.rmtree(self.output / "script-scope", ignore_errors=True)
        test = self

        class Bootstrap:
            def __init__(self, *arguments, **options):
                test.bootstrap = (arguments, options)

            def observe(self, name):
                test.observed = name
                if test.during:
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

        def run(command, **options):
            self.ditto = (command, options)
            shutil.copytree(command[1], command[2])

        with (
            mock.patch.dict(
                sys.modules,
                {
                    "hs_native_bootstrap_probe": bootstrap,
                    "hs_script_scope_probe": scope,
                    "macos_launch_gate": gate,
                },
            ),
            mock.patch.object(canvas.subprocess, "run", run),
            mock.patch.object(
                canvas,
                "admit_runtime",
                lambda *a: (
                    self.checks.append(("admit", a)) or {"executable_sha256": self.admitted_sha}
                ),
            ),
        ):
            return canvas.qualify_script_scope(
                self.app,
                self.source,
                self.scratch,
                self.output,
                "1.1.1",
                self.canvas,
                lambda: self.checks.append("unchanged"),
            )

    def test_overlay_and_receipt(self):
        outcome = self.run_scope()
        overlay = self.scratch / "script-native-overlay.app"
        embedded = overlay / f"Contents/Frameworks/{APP}Engine.app"
        executable = embedded / "Contents/MacOS/Hammerspoon"
        script_output = self.output / "script-scope"
        self.assertEqual(overlay.stat().st_mode & 0o777, 0o700)
        self.assertEqual(script_output.stat().st_mode & 0o777, 0o700)
        self.assertEqual(
            self.ditto,
            (["/usr/bin/ditto", str(self.app), str(embedded)], {"check": True, "timeout": 60}),
        )
        self.assertEqual(
            self.checks,
            [
                "unchanged",
                ("admit", (embedded, "1.1.1", self.output, "script-overlay")),
                "unchanged",
                "unchanged",
            ],
        )
        self.assertEqual(
            self.bootstrap,
            (
                (overlay, script_output, "domain.id", self.processes_function),
                {"executable": executable},
            ),
        )
        self.assertEqual(self.observed, "script_scope")
        self.assertEqual(
            (overlay / f"Contents/Resources/{rel('ergoptia.macos')}/a.lua").read_bytes(), b"a"
        )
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

    def test_a_canvas_failure_or_unsettled_owner_blocks(self):
        blocked = "Canvas failure blocks native Script qualification"
        good = dict(self.canvas)
        for change in ({"status": "error"}, {"cleanup_errors": ["x"]}):
            self.canvas = {**good, **change}
            self.refused(blocked, self.run_scope)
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
            self.canvas = {**good, "native_owner": {**good["native_owner"], **change}}
            self.refused(unsettled, self.run_scope)
        self.canvas = {**good, "native_owner": None}
        self.refused(unsettled, self.run_scope)
        self.assertEqual(self.checks, [])

    def test_overlay_fences(self):
        self.admitted_sha = "0"
        self.refused("Native Script overlay executable differs", self.run_scope)
        self.admitted_sha = sha(b"engine")
        plist = self.app / "Contents/Info.plist"
        for info in ({}, {"CFBundleIdentifier": ""}, {"CFBundleIdentifier": 1}):
            plist.write_bytes(plistlib.dumps(info))
            self.refused("Native Script runtime has no actual preference domain", self.run_scope)
        plist.write_bytes(plistlib.dumps({"CFBundleIdentifier": "domain.id"}))
        real = shutil.copytree

        def lossy(source, destination, *a, **k):
            real(source, destination, *a, **k)
            if Path(destination).name == "src":
                (Path(destination) / "macos/a.lua").write_bytes(b"other")

        with mock.patch.object(canvas.shutil, "copytree", lossy):
            self.refused("Native Script source copy differs: macos/a.lua", self.run_scope)

    def test_drift_and_leftover_processes_after_observation(self):
        self.processes = [1]
        self.refused("Native Script overlay process remains live", self.run_scope)
        self.processes = []
        overlay = self.scratch / "script-native-overlay.app"
        self.during = lambda: (
            overlay / f"Contents/Resources/{rel('ergoptia.macos')}/a.lua"
        ).write_bytes(b"z")
        self.refused("Native Script source drifted: macos/a.lua", self.run_scope)
        self.during = lambda: (
            overlay / f"Contents/Frameworks/{APP}Engine.app/Contents/MacOS/Hammerspoon"
        ).write_bytes(b"z")
        self.refused("Native Script overlay executable drifted", self.run_scope)


if __name__ == "__main__":
    unittest.main()
