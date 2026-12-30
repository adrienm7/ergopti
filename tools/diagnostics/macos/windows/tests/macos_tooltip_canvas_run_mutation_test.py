#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_tooltip_canvas_run_mutation_test.py
"""Pin the ordering of the whole canvas run and its command line."""

import contextlib
import io
import json
import shutil
import subprocess
import sys
import unittest
from pathlib import Path
from types import ModuleType
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel

from macos_tooltip_canvas_mutation_test import (
    DIAGNOSTICS,
    PROBES,
    Temporary,
    canvas,
    sha,
    write,
)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
QUALIFICATIONS = (
    ("qualify_webview_binding", "native_webview_binding"),
    ("qualify_action_picker_pool", "native_action_picker_pool"),
    ("qualify_layout_manager_pool", "native_layout_manager_pool"),
    ("qualify_permission_dialog_pool", "native_permission_dialog_pool"),
    ("qualify_metrics_apps_page", "native_metrics_apps_page"),
)


class Run(Temporary):
    def setUp(self):
        super().setUp()
        self.repo = self.repository()
        for name in PROBES:
            write(self.repo / rel("tools", "diagnostics") / name, Path(name).name.encode())
        write(
            self.repo / rel("tools", "diagnostics", "macos/processes/macos_owned_process.py"),
            b"owner",
        )
        self.app = self.root / "Hammerspoon.app"
        write(self.app / "Contents/MacOS/Hammerspoon", b"engine")
        self.output = self.root / "deep/output"
        self.observation = None
        self.during = lambda: None
        self.copied_sha = sha(b"engine")
        self.tamper = False

    def run_canvas(self, platform="darwin", version=(3, 13), pillow="13.0.0", owner_file=None):
        calls = self.calls = []
        repo_owner = self.repo / rel(
            "tools", "diagnostics", "macos/processes/macos_owned_process.py"
        )
        pil = ModuleType("PIL")
        pil.__version__ = pillow

        def admit(app, selected, output, label):
            calls.append(("admit", app.name, selected, label))
            digest = sha(b"engine") if label == "original" else self.copied_sha
            return {"executable_sha256": digest, "label": label}

        def run(command, **options):
            calls.append(("ditto", options))
            shutil.copytree(command[1], command[2])
            if self.tamper:
                (Path(command[2]) / "Contents/MacOS/Hammerspoon").write_bytes(b"other")

        def observation(executable, config, output, operation, native):
            calls.append(("observe", executable, config, output, native))
            self.during()
            return {"status": "ok", "captured": operation("group")}

        def qualifier(name):
            def qualify(*arguments):
                calls.append((name, arguments))
                return name

            return qualify

        def script(*arguments):
            calls.append(("script", arguments[0].name, arguments[4], arguments[5]["status"]))
            return "scope"

        patches = [
            mock.patch.object(canvas.sys, "platform", platform),
            mock.patch.object(canvas.sys, "version_info", version),
            mock.patch.dict(sys.modules, {"PIL": pil}),
            mock.patch.object(
                canvas,
                "__file__",
                str(
                    self.repo / rel("tools", "diagnostics", "macos/windows/macos_tooltip_canvas.py")
                ),
            ),
            mock.patch.object(canvas.owner, "__file__", str(owner_file or repo_owner)),
            mock.patch.object(canvas.owner, "NativeProcessGroups", lambda: "native"),
            mock.patch.object(canvas, "admit_runtime", admit),
            mock.patch.object(canvas.subprocess, "run", run),
            mock.patch.object(canvas, "owned_observation", observation),
            mock.patch.object(canvas, "qualify_script_scope", script),
            mock.patch.object(
                canvas, "supervise", lambda *a: (self.observation or (lambda *_: "seen"))(*a)
            ),
        ]
        patches += [mock.patch.object(canvas, f, qualifier(n)) for f, n in QUALIFICATIONS]
        with contextlib.ExitStack() as stack:
            for patch in patches:
                stack.enter_context(patch)
            return canvas.run(self.repo, self.app, self.output)

    def report(self):
        return json.loads((self.output / "supervisor.json").read_bytes())

    def tearDown(self):
        if hasattr(self, "scratch"):
            shutil.rmtree(self.scratch, ignore_errors=True)

    def test_complete_run(self):
        observed = []
        self.observation = lambda group, output, version, unchanged: (
            (
                unchanged(),
                observed.append((group, output, version)),
            )
            and "seen"
        )
        report = self.run_canvas()
        scratch = self.scratch = Path(report["scratch"])
        self.assertTrue(scratch.name.startswith("ergopti-tooltip-native-"))
        for folder in (scratch, self.output):
            self.assertEqual(folder.stat().st_mode & 0o777, 0o700)
        self.assertEqual(observed, [("group", self.output, "1.1.1")])
        self.assertEqual(report, self.report())
        executable = scratch / "Hammerspoon.app/Contents/MacOS/Hammerspoon"
        config = scratch / "macos_tooltip_canvas.lua"
        self.assertEqual(config.read_bytes(), b"macos_tooltip_canvas.lua")
        self.assertEqual(
            json.loads((scratch / "probe-config.json").read_bytes()),
            {
                "source_root": str(scratch / "source"),
                "output_dir": str(self.output),
                "expected_version": "1.1.1",
            },
        )
        sources = json.loads((self.output / "sources.json").read_bytes())
        self.assertEqual(sources["production"], canvas.identities(self.repo))
        self.assertEqual(
            sources["probe"],
            {
                Path(name).name: sha((self.repo / rel("tools", "diagnostics") / name).read_bytes())
                for name in PROBES
            },
        )
        self.assertEqual(
            (scratch / f"source/{rel('ergoptia.shared')}/deep/b.lua").read_bytes(), b"b"
        )
        expected = {
            "status": "ok",
            "scratch": str(scratch),
            "native_execution": "unexecuted",
            "physical_input": "unmeasured",
            "watcher_orchestration": "unmeasured",
            "installed_package": "unmeasured",
            "pillow_version": "13.0.0",
            "startup": "direct copied signed executable; Launch Services unmeasured",
            "original_runtime": {"executable_sha256": sha(b"engine"), "label": "original"},
            "copied_runtime": {"executable_sha256": sha(b"engine"), "label": "copied"},
            "captured": "seen",
            "native_script_scope": "scope",
            **{key: key for _, key in QUALIFICATIONS},
        }
        self.assertEqual(report, expected)
        self.assertEqual(self.calls[0], ("admit", "Hammerspoon.app", "1.1.1", "original"))
        self.assertEqual(self.calls[1], ("ditto", {"check": True, "timeout": 60}))
        self.assertEqual(self.calls[3], ("observe", executable, config, self.output, "native"))
        self.assertEqual(self.calls[4], ("script", "Hammerspoon.app", "1.1.1", "ok"))
        for (_, key), call in zip(QUALIFICATIONS, self.calls[5:]):
            self.assertEqual(call[0], key)
            arguments = call[1]
            self.assertEqual(arguments[:5], (self.repo, executable, scratch, self.output, "1.1.1"))
            self.assertEqual(arguments[7], "native")

    def test_prerequisites(self):
        for options, message in (
            ({"platform": "linux"}, "Requires native macOS, a GUI login and actual Hammerspoon"),
            (
                {"version": (3, 12)},
                "Requires macOS CPython 3.13+ for native WNOWAIT ownership",
            ),
            ({"pillow": "11.2.0"}, "Requires Pillow 13.0.0 for the independent pixel observer"),
        ):
            self.refused(message, lambda: self.run_canvas(**options))
        self.assertFalse(self.output.exists())
        self.output.mkdir(parents=True)
        with self.assertRaises(FileExistsError):
            self.run_canvas()

    def failed(self, message, **options):
        report = self.run_canvas(**options)
        self.scratch = Path(report["scratch"])
        self.assertEqual((report["status"], report["error"]), ("error", message))
        self.assertEqual(report, self.report())
        shutil.rmtree(self.scratch)
        shutil.rmtree(self.output)

    def test_fences_turn_into_an_error_report(self):
        self.failed(
            "Native ownership helper loaded from another source",
            owner_file=self.root / "other.py",
        )
        self.tamper = True
        self.failed("Copied actual runtime executable changed")
        self.tamper = False

        def interrupted():
            raise KeyboardInterrupt

        self.during = interrupted
        self.failed("KeyboardInterrupt")

    def test_drift_during_observation_is_detected(self):
        self.observation = lambda group, output, version, unchanged: unchanged()
        source = self.repo / rel("ergoptia.macos", "a.lua")
        probe = self.repo / rel("tools", "diagnostics", "macos/hammerspoon/hs_native_bootstrap.lua")

        def rewrite(path, data):
            self.during = lambda: path.write_bytes(data)

        rewrite(source, b"new")
        self.failed("Production sources drifted during native observation")
        source.write_bytes(b"a")
        rewrite(probe, b"new")
        self.failed("Diagnostic sources drifted during native observation")
        probe.write_bytes(b"hs_native_bootstrap.lua")

        def engine():
            for call in self.calls:
                if call[0] == "observe":
                    call[1].write_bytes(b"changed")

        self.during = engine
        self.failed("Copied executable drifted during native observation")

    def test_a_drift_during_the_snapshot_is_refused(self):
        real = shutil.copytree

        def drifting(source, destination, *a, **k):
            real(source, destination, *a, **k)
            (self.repo / rel("ergoptia.macos", "a.lua")).write_bytes(b"new")

        with mock.patch.object(canvas.shutil, "copytree", drifting):
            self.failed("Production source drifted during snapshot acquisition")


class Main(Temporary):
    def main(self, outcome):
        output, errors = io.StringIO(), io.StringIO()

        def run(*arguments):
            self.arguments = arguments
            if isinstance(outcome, Exception):
                raise outcome
            return outcome

        with (
            mock.patch.object(canvas, "run", run),
            mock.patch.object(sys, "argv", ["x", "--repo", "r", "--app", "a", "--output", "o"]),
            contextlib.redirect_stdout(output),
            contextlib.redirect_stderr(errors),
        ):
            code = canvas.main()
        return code, output.getvalue(), errors.getvalue()

    def test_exit_status_and_output(self):
        self.assertEqual(self.main({"status": "ok"}), (0, '{"status": "ok"}\n', ""))
        self.assertEqual(self.arguments, (Path("r"), Path("a"), Path("o")))
        self.assertEqual(self.main({"status": "error"})[0], 1)
        self.assertEqual(
            self.main(ValueError("why")), (1, "", "Native canvas admission failed: why\n")
        )

    def test_script_requires_every_option(self):
        script = str(DIAGNOSTICS / "macos/windows/macos_tooltip_canvas.py")
        result = subprocess.run(
            [sys.executable, script], capture_output=True, text=True, check=False
        )
        self.assertEqual(result.returncode, 2)
        self.assertIn("--repo, --app, --output", result.stderr)


if __name__ == "__main__":
    unittest.main()
