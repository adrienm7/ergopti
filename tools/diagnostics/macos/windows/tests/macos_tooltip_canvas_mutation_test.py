#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_tooltip_canvas_mutation_test.py
"""Pin the canvas supervisor: fences, runtime admission, ownership and ordering.

ditto, codesign, Hammerspoon, the pixel observer and every later qualification
are fakes; sources, applications and receipts are temporary files.
"""

import hashlib
import importlib.util
import json
import plistlib
import signal
import sys
import tempfile
import unittest
from pathlib import Path
from types import ModuleType, SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "launch"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "hammerspoon"))
DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
SPEC = importlib.util.spec_from_file_location(
    "macos_tooltip_canvas", DIAGNOSTICS / "macos/windows/macos_tooltip_canvas.py"
)
canvas = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(canvas)

PROBES = (
    "macos/windows/macos_tooltip_canvas.lua",
    "macos/windows/macos_tooltip_canvas.py",
    "macos/windows/macos_tooltip_canvas_observer.py",
    "macos/windows/macos_webview_binding.py",
    "macos/windows/macos_webview_binding.lua",
    "macos/windows/macos_webview_raw_delete.lua",
    "macos/windows/macos_action_picker_pool.py",
    "macos/windows/macos_action_picker_pool.lua",
    "macos/windows/macos_action_picker_pool_observer.lua",
    "macos/windows/macos_layout_manager_pool.py",
    "macos/windows/macos_layout_manager_pool.lua",
    "macos/windows/macos_layout_manager_pool_observer.lua",
    "macos/windows/macos_permission_dialog_pool.py",
    "macos/windows/macos_permission_dialog_pool.lua",
    "macos/windows/macos_permission_dialog_pool_observer.lua",
    "macos/windows/macos_metrics_apps_page.py",
    "macos/windows/macos_metrics_apps_page.lua",
    "macos/hammerspoon/hs_native_bootstrap_probe.py",
    "macos/hammerspoon/hs_native_bootstrap.lua",
    "macos/hammerspoon/hs_script_scope_native.lua",
    "macos/hammerspoon/hs_script_scope_probe.py",
    "macos/hammerspoon/hs_delayed_timer_probe.py",
    "macos/hammerspoon/hs_karabiner_config_probe.py",
    "macos/launch/macos_launch_gate.py",
    "macos/hammerspoon/hs_delayed_timer_contract.json",
    "macos/hammerspoon/hs_karabiner_config_contract.json",
)
VERSION_LINE = 'HAMMERSPOON_VERSION="${HAMMERSPOON_VERSION:-1.1.1}"\n'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def write(path, data=b"x"):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return path


class Temporary(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()

    def refused(self, message, action):
        with self.assertRaises(ValueError) as caught:
            action()
        self.assertEqual(str(caught.exception), message)

    def repository(self):
        repo = self.root / "repo"
        write(repo / rel("ergoptia.macos", "a.lua"), b"a")
        write(repo / rel("ergoptia.shared", "deep/b.lua"), b"b")
        write(
            repo / rel("tools", "diagnostics", "macos/processes/macos_owned_process.py"), b"owner"
        )
        write(repo / rel("tools.build", "macos/build_macos_app.sh"), VERSION_LINE.encode())
        return repo


class Fences(Temporary):
    def test_identities_cover_every_source_and_the_two_tools(self):
        repo = self.repository()
        self.assertEqual(
            canvas.identities(repo),
            {
                rel("ergoptia.shared", "deep/b.lua"): sha(b"b"),
                rel("ergoptia.macos", "a.lua"): sha(b"a"),
                rel("tools.build", "macos/build_macos_app.sh"): sha(VERSION_LINE.encode()),
                rel("tools", "diagnostics", "macos/processes/macos_owned_process.py"): sha(
                    b"owner"
                ),
            },
        )

    def test_redirected_inputs_and_roots_are_refused(self):
        repo = self.repository()
        link = repo / rel("ergoptia.macos", "link")
        link.symlink_to("a.lua")
        self.refused(
            "Redirected production snapshot input: " + str(link), lambda: canvas.identities(repo)
        )
        link.unlink()
        root = repo / rel("ergoptia.shared")
        root.rename(repo / "moved")
        self.refused("Source root unavailable", lambda: canvas.identities(repo))
        root.symlink_to(repo / "moved")
        self.refused("Source root unavailable", lambda: canvas.identities(repo))

    def test_selected_version_is_the_single_declaration(self):
        repo = self.repository()
        self.assertEqual(canvas.selected_version(repo), "1.1.1")
        script = repo / rel("tools.build", "macos/build_macos_app.sh")
        for text in ("", VERSION_LINE * 2, "  " + VERSION_LINE, VERSION_LINE.strip() + " #"):
            script.write_text(text)
            self.refused(
                "Repository-selected Hammerspoon version ambiguous or absent",
                lambda: canvas.selected_version(repo),
            )


class Runtime(Temporary):
    def application(self, version="1.1.1", mode=0o755):
        app = self.root / "H.app"
        write(app / "Contents/Info.plist", plistlib.dumps({"CFBundleShortVersionString": version}))
        executable = write(app / "Contents/MacOS/Hammerspoon", b"engine")
        executable.chmod(mode)
        return app

    def admit(self, app, codes=(0, 0)):
        calls, remaining = [], list(codes)

        def run(command, **options):
            calls.append((command, options))
            return SimpleNamespace(
                returncode=remaining.pop(0), stdout=b"out " + command[1].encode(), stderr=b"err"
            )

        with mock.patch.object(canvas.subprocess, "run", run):
            result = canvas.admit_runtime(app, "1.1.1", self.root, "copied")
        return result, calls

    def test_retains_both_signature_replies(self):
        app = self.application()
        result, calls = self.admit(app)
        self.assertEqual(
            result,
            {
                "version": "1.1.1",
                "executable_sha256": sha(b"engine"),
                "signature_integrity": "strict codesign verified",
                "publisher_authenticated_by_supervisor": False,
                "signature_replies": {
                    "verify_stdout_sha256": sha(b"out --verify"),
                    "verify_stderr_sha256": sha(b"err"),
                    "signer_stdout_sha256": sha(b"out --display"),
                    "signer_stderr_sha256": sha(b"err"),
                },
            },
        )
        options = {"capture_output": True, "timeout": 30, "check": False}
        self.assertEqual(
            calls,
            [
                (["/usr/bin/codesign", "--verify", "--strict", "--deep", str(app)], options),
                (["/usr/bin/codesign", "--display", "--verbose=4", str(app)], options),
            ],
        )
        self.assertEqual(
            (self.root / "copied-signature-verify.stdout").read_bytes(), b"out --verify"
        )
        self.assertEqual((self.root / "copied-signature-signer.stderr").read_bytes(), b"err")

    def test_refusals(self):
        self.refused(
            "App differs from repository-selected Hammerspoon version",
            lambda: self.admit(self.application("1.0")),
        )
        app = self.application(mode=0o644)
        self.refused("Native executable not executable", lambda: self.admit(app))
        executable = app / "Contents/MacOS/Hammerspoon"
        executable.unlink()
        self.refused("Native executable unavailable", lambda: self.admit(app))
        executable.symlink_to("/bin/true")
        self.refused("Native executable unavailable", lambda: self.admit(app))
        executable.unlink()
        app = self.application()
        self.refused("Actual runtime signature verify refused", lambda: self.admit(app, (1, 0)))
        self.refused("Actual runtime signature signer refused", lambda: self.admit(app, (0, 1)))


class Clock:
    def __init__(self, step=0.0):
        self.now, self.step, self.naps = 0.0, step, []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.naps.append(seconds)
        self.now += self.step or seconds


class Supervision(Temporary):
    def supervise(self, result=None, exits=(), clock=None, unchanged=None, publish_after=0):
        if result is not None and not publish_after:
            (self.root / "result.json").write_text(json.dumps(result))
        answers = list(exits)
        group = SimpleNamespace(
            process=SimpleNamespace(pid=5),
            observe_exit=lambda: answers.pop(0) if answers else None,
        )
        clock = clock or Clock()
        if publish_after:
            sleep = clock.sleep

            def later(seconds):
                sleep(seconds)
                if len(clock.naps) == publish_after:
                    (self.root / "result.json").write_text(json.dumps(result))

            clock.sleep = later
        module = ModuleType("macos_tooltip_canvas_observer")
        module.observe = lambda value, output: {"glyphs": [1, 2], "seen": str(output)}
        with (
            mock.patch.object(canvas, "time", clock),
            mock.patch.dict(sys.modules, {"macos_tooltip_canvas_observer": module}),
        ):
            return canvas.supervise(group, self.root, "1.1.1", unchanged or (lambda: None))

    GOOD = {"pid": 5, "version": "1.1.1"}

    def test_accepts_the_live_childs_receipt(self):
        calls = []
        clock = Clock()
        outcome = self.supervise(
            self.GOOD, clock=clock, unchanged=lambda: calls.append(1), publish_after=2
        )
        self.assertEqual(
            outcome,
            {
                "native_execution": "executed",
                "native_process_observed": True,
                "painted_captures": 14,
                "result": self.GOOD,
                "pixels": {"glyphs": [1, 2], "seen": str(self.root)},
            },
        )
        self.assertEqual((clock.naps, calls), ([0.05, 0.05], [1]))

    def test_refusals(self):
        clock = Clock(step=60)
        self.refused(
            "Actual paint observation exceeded its deadline",
            lambda: self.supervise(clock=clock),
        )
        self.assertEqual(len(clock.naps), 2)
        exited = "Exact native Hammerspoon exited before observation"
        self.refused(exited, lambda: self.supervise(self.GOOD, exits=[0]))
        self.refused(
            "Native owner exited during pixel observation",
            lambda: self.supervise(self.GOOD, exits=[None, 0]),
        )
        other = "Native receipt did not originate from the exact acquired child"
        for pid in (6, "5", 5.0):
            self.refused(other, lambda: self.supervise({**self.GOOD, "pid": pid}))
        self.refused(
            "Actual native runtime version differs",
            lambda: self.supervise({**self.GOOD, "version": "1"}),
        )
        path = self.root / "result.json"
        path.rename(self.root / "moved")
        path.symlink_to(self.root / "moved")
        self.refused("Redirected native result refused", lambda: self.supervise())


class Owned(Temporary):
    def setUp(self):
        super().setUp()
        self.installed = {signal.SIGTERM: "term", signal.SIGINT: "int"}
        self.reaped = True
        self.settles = True
        self.acquire_error = None
        self.registers = True
        self.failing_handlers = ()

    def set_handler(self, number, handler):
        if handler in self.failing_handlers:
            raise ValueError("handler")
        self.installed[number] = handler

    def acquire(self, arguments, native, register, **options):
        self.acquisition = (arguments, native, options["cwd"])
        options["stdout"].write(b"o")
        options["stderr"].write(b"e")
        if self.acquire_error:
            raise self.acquire_error
        if not self.registers:
            return

        def settle():
            self.at_settle = dict(self.installed)
            if isinstance(self.settles, BaseException):
                raise self.settles
            return self.settles

        register(SimpleNamespace(settle=settle, reaped=self.reaped, receipt=lambda: {"r": 1}))

    def observe(self, operation=lambda group: {"result": 1}):
        config = self.root / "config.lua"
        for name in ("launch.stdout", "launch.stderr"):
            (self.root / name).unlink(missing_ok=True)
        with (
            mock.patch.object(canvas.owner, "acquire_owned", self.acquire),
            mock.patch.object(canvas.signal, "getsignal", self.installed.__getitem__),
            mock.patch.object(canvas.signal, "signal", self.set_handler),
        ):
            return canvas.owned_observation("exe", config, self.root, operation, "native")

    def test_successful_receipt(self):
        seen = {}

        def operation(group):
            seen.update(self.installed)
            return {"result": 1}

        self.assertEqual(
            self.observe(operation),
            {
                "result": 1,
                "status": "ok",
                "operation_error": None,
                "cleanup_errors": [],
                "native_owner": {"r": 1},
                "application_cleanup": "confirmed inherited PGID retired",
            },
        )
        self.assertEqual(
            self.acquisition,
            (["exe", "-MJConfigFile", str(self.root / "config.lua")], "native", self.root),
        )
        self.assertEqual((self.root / "launch.stdout").read_bytes(), b"o")
        self.assertEqual((self.root / "launch.stderr").read_bytes(), b"e")
        self.assertEqual(
            self.at_settle, {signal.SIGTERM: signal.SIG_IGN, signal.SIGINT: signal.SIG_IGN}
        )
        self.assertEqual(self.installed, {signal.SIGTERM: "term", signal.SIGINT: "int"})
        with self.assertRaises(canvas.owner.OwnedProcessInterrupted) as caught:
            seen[signal.SIGTERM](signal.SIGTERM, None)
        self.assertEqual(str(caught.exception), "Native canvas observation interrupted")

    def test_operation_failure_is_recorded(self):
        for error, text in ((KeyError("k"), "'k'"), (KeyboardInterrupt(), "KeyboardInterrupt")):

            def operation(group, error=error):
                raise error

            receipt = self.observe(operation)
            self.assertEqual((receipt["status"], receipt["operation_error"]), ("error", text))
            self.assertEqual(receipt["cleanup_errors"], [])

    def test_missing_registration(self):
        self.registers = False
        receipt = self.observe()
        self.assertEqual(
            receipt["operation_error"], "Native child acquisition did not register an owner"
        )
        self.assertIsNone(receipt["native_owner"])
        self.assertEqual(receipt["application_cleanup"], "unconfirmed; inputs retained")

    def test_retirement_debt(self):
        self.settles, self.reaped = False, False
        receipt = self.observe()
        self.assertEqual(receipt["status"], "error")
        self.assertEqual(
            receipt["cleanup_errors"],
            ["Retirement: Native canvas retains inherited-PGID retirement debt"],
        )
        self.assertEqual(receipt["application_cleanup"], "unconfirmed; inputs retained")
        self.settles = KeyboardInterrupt()
        self.assertEqual(self.observe()["cleanup_errors"], ["Retirement: KeyboardInterrupt"])

    def test_signal_failures(self):
        self.failing_handlers = (signal.SIG_IGN,)
        receipt = self.observe()
        self.assertEqual(receipt["cleanup_errors"], ["Signal masking: handler"] * 2)
        self.assertEqual(receipt["status"], "error")
        self.failing_handlers = ("term",)
        receipt = self.observe()
        self.assertEqual(receipt["cleanup_errors"], ["Signal restoration: handler"])


if __name__ == "__main__":
    unittest.main()
