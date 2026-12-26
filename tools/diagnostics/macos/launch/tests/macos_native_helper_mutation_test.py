#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_native_helper_mutation_test.py
"""Drive the helper-only package admission with a temporary package and fake tools.

codesign, lipo, git and the helper executable are faked at the subprocess
boundary; the package, its plist, its archive and the receipt are real
temporary files, and every expected command and receipt field is literal.
"""

import hashlib
import importlib.util
import json
import os
import plistlib
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS, rel

APP = PRODUCTS["app.file_stem"]
SLUG = PRODUCTS["app.folder"]
DNS = PRODUCTS["reverse_dns"]

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
SPEC = importlib.util.spec_from_file_location(
    "macos_native_helper", DIAGNOSTICS / "macos/launch/macos_native_helper.py"
)
helper = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(helper)

LAUNCHER = rel("ergoptia.macos", "launcher/")
REQUIRED = (
    LAUNCHER + "Package.swift",
    LAUNCHER + f"{APP}.entitlements",
    LAUNCHER + f"{DNS}.{SLUG}.remap-guardian.plist",
)
MAIN_SOURCE = LAUNCHER + "Sources/main.swift"


class SourceIdentity(unittest.TestCase):
    def identity(self, listed):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            for name in listed:
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(name.encode())
            fake_file = str(
                root / rel("tools", "diagnostics", "macos/launch/macos_native_helper.py")
            )
            output = "".join(name + "\0" for name in listed).encode()
            with (
                mock.patch.object(helper, "__file__", fake_file),
                mock.patch.object(helper.subprocess, "check_output", return_value=output) as git,
            ):
                result = helper.source_identity()
            (command,), options = git.call_args
            self.assertEqual(
                command, ["git", "ls-files", "-z", "--", LAUNCHER + "Sources", *REQUIRED]
            )
            self.assertEqual(options, {"cwd": root})
            return result

    def test_hashes_every_listed_source_in_name_order(self):
        listed = [MAIN_SOURCE, *REQUIRED]
        result = self.identity(listed)
        self.assertEqual(list(result), sorted(listed))
        self.assertEqual(result[MAIN_SOURCE], hashlib.sha256(MAIN_SOURCE.encode()).hexdigest())

    def test_only_the_terminating_nul_is_stripped_from_the_listing(self):
        listed = [*REQUIRED, LAUNCHER + "Sources/zX"]
        self.assertIn(LAUNCHER + "Sources/zX", self.identity(listed))

    def test_a_missing_required_file_or_source_folder_refuses(self):
        for listed in (
            [MAIN_SOURCE, *REQUIRED[1:]],
            list(REQUIRED),
            [*REQUIRED, "elsewhere/Sources/x.swift"],
        ):
            with (
                self.subTest(listed=listed),
                self.assertRaisesRegex(ValueError, "^Native helper source identity is incomplete$"),
            ):
                self.identity(listed)


class Observe(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.app = self.root / "Helper.app"
        self.executable = self.app / f"Contents/MacOS/{APP}"
        self.executable.parent.mkdir(parents=True)
        self.executable.write_bytes(b"helper")
        self.plist = {
            "LSUIElement": True,
            "SUEnableAutomaticChecks": False,
            "SUAllowsAutomaticUpdates": False,
        }
        (self.root / "Helper.app.zip").write_bytes(b"archive!")
        self.output = self.root / "receipt.json"
        self.status = (0, "ready\n")
        self.rejection = (64, "")
        self.runs = []

    def run_tool(self, command, **options):
        self.runs.append((command, {**options, "env": dict(options.get("env", {}))}))
        if command[0] == "/usr/bin/codesign":
            return SimpleNamespace(returncode=0)
        code, output = self.status if len(self.runs) == 2 else self.rejection
        return SimpleNamespace(returncode=code, stdout=output, stderr="err")

    def observe(self, platform="darwin"):
        (self.app / "Contents/Info.plist").write_bytes(plistlib.dumps(self.plist))
        with (
            mock.patch.object(helper.sys, "platform", platform),
            mock.patch.object(helper.subprocess, "run", self.run_tool),
            mock.patch.object(
                helper.subprocess, "check_output", return_value="arm64 x86_64\n"
            ) as lipo,
            mock.patch.object(helper, "source_identity", return_value={"a": "b"}),
            mock.patch.dict(os.environ, {"GITHUB_SHA": "abc"}),
        ):
            helper.observe(str(self.app), str(self.output))
        return lipo

    def test_writes_the_receipt_of_the_exact_helper(self):
        lipo = self.observe()
        self.assertEqual(
            json.loads(self.output.read_bytes()),
            {
                "kind": "native-helper-package",
                "revision": "abc",
                "executable_sha256": hashlib.sha256(b"helper").hexdigest(),
                "architectures": ["arm64", "x86_64"],
                "sources": {"a": "b"},
                "archive_sha256": hashlib.sha256(b"archive!").hexdigest(),
                "archive_bytes": 8,
                "guardian_status": "ready",
                "wrong_identity_exit": 64,
                "hammerspoon_bootstrap_verified": False,
            },
        )
        raw = self.output.read_bytes()
        self.assertEqual(raw, (json.dumps(json.loads(raw), indent=2) + "\n").encode())
        lipo.assert_called_once_with(["/usr/bin/lipo", "-archs", str(self.executable)], text=True)
        (sign, sign_options), (status, first), (again, second) = self.runs
        self.assertEqual(
            sign, ["/usr/bin/codesign", "--verify", "--strict", "--deep", str(self.app)]
        )
        self.assertIs(sign_options["check"], True)
        command = [str(self.executable), "--remap-guardian-status"]
        self.assertEqual((status, again), (command, command))
        info = self.executable.stat()
        for options, inode in ((first, info.st_ino), (second, info.st_ino + 1)):
            env = options.pop("env")
            self.assertEqual(env["ERGOPTI_LAUNCHER_EXECUTABLE"], str(self.executable))
            self.assertEqual(env["ERGOPTI_LAUNCHER_DEVICE"], str(info.st_dev))
            self.assertEqual(env["ERGOPTI_LAUNCHER_INODE"], str(inode))
            self.assertEqual(options, {"capture_output": True, "text": True, "timeout": 10})

    def test_every_headless_status_is_admitted(self):
        for word in ("requires_approval", "unavailable"):
            self.status, self.runs = (0, word + "\n"), []
            self.observe()
            self.assertEqual(json.loads(self.output.read_bytes())["guardian_status"], word)

    def test_refused_status_or_identity(self):
        for status in ((1, "ready\n"), (0, "other\n")):
            self.status, self.runs = status, []
            with self.assertRaises(RuntimeError) as caught:
                self.observe()
            self.assertEqual(
                str(caught.exception),
                "Helper headless status failed: " + repr((status[0], status[1], "err")),
            )
        self.status = (0, "ready\n")
        for rejection in ((0, ""), (64, "ready")):
            self.rejection, self.runs = rejection, []
            with self.assertRaisesRegex(
                RuntimeError, "^Helper admitted the wrong executable identity$"
            ):
                self.observe()
        self.assertFalse(self.output.exists())

    def test_gui_update_entrypoints_are_refused_before_any_command(self):
        good = dict(self.plist)
        changes = (
            {"LSUIElement": False},
            {"LSUIElement": 1},
            {"SUEnableAutomaticChecks": True},
            {"SUEnableAutomaticChecks": 0},
            {"SUAllowsAutomaticUpdates": True},
            {"SUAllowsAutomaticUpdates": 0},
            {"CFBundleURLTypes": []},
            {"SUFeedURL": "x"},
        )
        for change in changes:
            self.plist = {**good, **change}
            with (
                self.subTest(change=change),
                self.assertRaisesRegex(
                    ValueError, "^Helper package unexpectedly owns a GUI update entrypoint$"
                ),
            ):
                self.observe()
        self.assertEqual(self.runs, [])

    def test_full_application_payloads_are_refused(self):
        for relative in (
            helper.macos_engine.BUNDLE_RELATIVE,
            "Contents/Resources/Tools",
            "Contents/Resources/apps",
        ):
            payload = self.app / relative
            payload.mkdir(parents=True)
            with (
                self.subTest(relative=relative),
                self.assertRaisesRegex(
                    ValueError, "^Helper package unexpectedly includes full-application payloads$"
                ),
            ):
                self.observe()
            payload.rmdir()
        self.assertEqual(self.runs, [])

    def test_a_missing_application_is_named(self):
        self.app = self.root / "Missing.app"
        with mock.patch.object(helper.sys, "platform", "darwin"):
            with self.assertRaises(FileNotFoundError) as caught:
                helper.observe(str(self.app), str(self.output))
        self.assertEqual(caught.exception.filename, str(self.app))

    def test_script_passes_application_then_receipt(self):
        (self.app / "Contents/Info.plist").write_bytes(plistlib.dumps(self.plist))
        sources = "".join(name + "\0" for name in (*REQUIRED, LAUNCHER + "Package.swift"))
        sources += LAUNCHER + "Sources/listed\0"
        real = Path.open

        def opened(path, *arguments, **options):
            if str(path).endswith(LAUNCHER + "Sources/listed"):
                path = self.executable
            return real(path, *arguments, **options)

        def output(command, **options):
            return sources.encode() if command[0] == "git" else "arm64\n"

        script = str(DIAGNOSTICS / "macos/launch/macos_native_helper.py")
        with (
            mock.patch.object(sys, "platform", "darwin"),
            mock.patch.object(sys, "argv", [script, str(self.app), str(self.output)]),
            mock.patch.object(subprocess, "run", self.run_tool),
            mock.patch.object(subprocess, "check_output", output),
            mock.patch.object(Path, "open", opened),
        ):
            runpy.run_path(script, run_name="__main__")
        self.assertEqual(json.loads(self.output.read_bytes())["architectures"], ["arm64"])

    def test_other_systems_are_refused(self):
        with self.assertRaisesRegex(RuntimeError, "^Native helper acceptance requires macOS$"):
            self.observe(platform="linux")
        self.assertEqual(self.runs, [])


class CommandLine(unittest.TestCase):
    def test_exactly_two_arguments_are_required(self):
        script = str(DIAGNOSTICS / "macos/launch/macos_native_helper.py")
        for arguments in ([], ["one"], ["a", "b", "c"]):
            result = subprocess.run(
                [sys.executable, script, *arguments], capture_output=True, text=True, check=False
            )
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stderr, "Expected application and receipt output paths\n")

    def test_two_arguments_reach_the_observation(self):
        script = str(DIAGNOSTICS / "macos/launch/macos_native_helper.py")
        with tempfile.TemporaryDirectory() as folder:
            result = subprocess.run(
                [sys.executable, script, "missing.app", "out"],
                capture_output=True,
                text=True,
                check=False,
                cwd=folder,
            )
        expected = "requires macOS" if sys.platform != "darwin" else "missing.app"
        self.assertEqual(result.returncode, 1)
        self.assertIn(expected, result.stderr)


if __name__ == "__main__":
    unittest.main()
