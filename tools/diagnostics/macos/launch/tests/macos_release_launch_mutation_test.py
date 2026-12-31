#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_release_launch_mutation_test.py
"""Pin the release installer's refusals and the whole launch observation.

gh, node, ditto, tar, ps, open and screencapture are fakes at the subprocess
boundary; the clock is scripted and HOME is a temporary folder.
"""

import contextlib
import hashlib
import io
import json
import os
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS, rel

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "windows/tests"))
from macos_action_picker_pool_mutation_test import load  # noqa: E402

observer = load("macos-release-launch")
APP = PRODUCTS["app.file_stem"]

READY = "User interface initialized successfully."
BINDINGS = [{"name": "App.tar.xz", "format": "tar.xz"}, {"name": "App.zip", "format": "zip"}]
PAYLOAD = b"archive-bytes"
DIGEST = "sha256:" + hashlib.sha256(PAYLOAD).hexdigest()


def done(code=0, stdout="", stderr=""):
    return SimpleNamespace(returncode=code, stdout=stdout, stderr=stderr)


class Small(unittest.TestCase):
    def test_processes_match_the_exact_command(self):
        table = "  3 /a/b\n  4 /a/b --x\n5 /a/bc\n  6\n  7 /a/b  \n"
        with mock.patch.object(observer.subprocess, "run", return_value=done(stdout=table)) as run:
            self.assertEqual(observer.processes(Path("/a/b")), [3, 7])
        run.assert_called_once_with(
            ["ps", "-axo", "pid=,command="], capture_output=True, text=True, check=True
        )

    def test_evidence_reads_only_logs_in_name_order(self):
        with tempfile.TemporaryDirectory() as folder:
            logs = Path(folder)
            (logs / "b.log").write_bytes(b"[ERROR] b\xff\n")
            (logs / "a.log").write_text("fine\nFATAL a\n")
            (logs / "c.txt").write_text("[ERROR] no\n")
            self.assertEqual(
                observer.failure_evidence({"error": "e"}, logs),
                ["release launch failed: e", "a.log: FATAL a", "b.log: [ERROR] b\ufffd"],
            )
            (logs / "a.log").write_text("[ERROR]\n" * 70)
            self.assertEqual(len(observer.failure_evidence({"error": "e"}, logs)), 60)
            self.assertEqual(
                observer.failure_evidence({"error": "e"}, logs / "none"),
                ["release launch failed: e"],
            )

    def test_published_command_requires_a_typed_zero(self):
        seen = []

        def execute(arguments, **options):
            seen.append(options)
            return done()

        observer._published_command(["x"], execute)
        self.assertEqual(seen, [{"check": True, "capture_output": False, "text": True}])
        for code in (1, False, None):
            with self.assertRaisesRegex(RuntimeError, "^Published archive command refused$"):
                observer._published_command(["x"], lambda *a, **k: done(code))


class Bindings(unittest.TestCase):
    def load(self, text):
        calls = []

        def execute(arguments, **options):
            calls.append((arguments, options))
            return done(stdout=text)

        return observer.published_archive_bindings(execute), calls

    def test_runs_the_producer_policy(self):
        result, calls = self.load(json.dumps(BINDINGS))
        self.assertEqual(result, BINDINGS)
        ((arguments, options),) = calls
        root = DIAGNOSTICS.parents[1]
        self.assertEqual(arguments[:2], ["node", "-e"])
        self.assertEqual(
            arguments[3:],
            [
                str(root / rel("tools.build", "macos/release/macos-release-archives.cjs")),
                str(root / rel("ergoptia.shared", "updater/data/defaults.json")),
            ],
        )
        self.assertIs(options["capture_output"], True)

    def test_every_malformed_transport_is_refused(self):
        good = BINDINGS[0]
        for text in (
            "x",
            "[]",
            "{}",
            json.dumps([1]),
            json.dumps([{**good, "extra": 1}]),
            json.dumps([{**good, "name": 1}]),
            json.dumps([{**good, "name": ""}]),
            json.dumps([{**good, "name": "a/b"}]),
            json.dumps([{**good, "format": "rar"}]),
            json.dumps([good, {**good, "format": "zip"}]),
            json.dumps([good, {**good, "name": "other"}]),
            '[{"name":"a","name":"b","format":"zip"}]',
        ):
            with self.subTest(text=text), self.assertRaises(RuntimeError) as caught:
                self.load(text)
            expected = (
                "Published archive transport has duplicate fields"
                if text.count('"name"') == 2 and text.startswith('[{"name":"a"')
                else "Published archive policy transport refused"
            )
            self.assertEqual(str(caught.exception), expected)


class Install(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.destination = self.root / "Applications"
        self.destination.mkdir()
        self.size = len(PAYLOAD)
        self.digest = DIGEST
        self.payload = PAYLOAD
        self.calls = []

    def execute(self, arguments, **options):
        self.calls.append(arguments)
        if arguments[0] == "node":
            return done(stdout=json.dumps(BINDINGS))
        if arguments[:2] == ["gh", "api"]:
            asset = {"name": "App.tar.xz", "digest": self.digest, "size": self.size}
            release = {"draft": False, "tag_name": "v1", "assets": [asset]}
            return done(stdout=json.dumps(release))
        if arguments[:3] == ["gh", "release", "download"]:
            (Path(arguments[-1]) / "App.tar.xz").write_bytes(self.payload)
        return done()

    def install(self, repository="o/r", tag="v1"):
        return observer.install_published_release(
            repository, tag, str(self.root), str(self.destination), self.execute
        )

    def test_downloads_extracts_and_records(self):
        provenance = self.install()
        archive = self.root / "release-download/App.tar.xz"
        self.assertEqual(
            self.calls[2],
            [
                "gh", "release", "download", "v1", "--repo", "o/r", "--pattern", "App.tar.xz",
                "--dir", str(self.root / "release-download"),
            ],
        )  # fmt: skip
        self.assertEqual(
            self.calls[3], ["/usr/bin/tar", "-xJpf", str(archive), "-C", str(self.destination)]
        )
        self.assertEqual(
            (self.root / "release-provenance.json").read_text(),
            json.dumps(provenance, indent=2) + "\n",
        )

    def refused(self, message):
        with self.assertRaises(RuntimeError) as caught:
            self.install()
        self.assertEqual(str(caught.exception), message)
        target = self.root / "release-download"
        if target.exists():
            for path in target.iterdir():
                path.unlink()
            target.rmdir()

    def test_identity_size_and_digest_fences(self):
        for repository, tag in (("o", "v1"), ("o/r/x", "v1"), (1, "v1"), ("o/r", ""), ("o/r", 1)):
            with self.assertRaisesRegex(RuntimeError, "^Published release identity refused$"):
                self.install(repository, tag)
        self.assertEqual(self.calls, [])
        digest = "Published application digest is absent or mismatched"
        for value in (None, "sha256:" + "a" * 63, "sha256:" + "a" * 65, "sha512:" + "a" * 64,
                      "sha256:" + "g" * 64):  # fmt: skip
            self.digest = value
            self.refused(digest)
        self.assertEqual([c[0] for c in self.calls if c[:2] == ["gh", "release"]], [])
        self.digest = DIGEST
        size = "Published application size is absent or mismatched"
        for value in (0, -1, 2**53, True, 1.0):
            self.size = value
            self.refused(size)
        self.size = 2**53 - 1
        self.refused(size)
        self.size, self.payload = 1, b""
        self.refused("Published application archive is not a nonempty regular file")
        self.payload = b"x"
        self.refused(digest)


class Observation(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.app = self.root / f"{APP}.app"
        self.launcher = self.app / f"Contents/MacOS/{APP}"
        self.engine = self.app / f"Contents/Frameworks/{APP}Engine.app/Contents/MacOS/{APP}Engine"
        for path in (self.launcher, self.engine):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"x")
        self.home = self.root / "home"
        self.home.mkdir()
        self.logs = self.home / f"Library/Logs/{APP}"
        self.output = self.root / "output"
        self.now = 0.0
        self.alive = {str(self.launcher): [11], str(self.engine): [12]}
        self.already = {}
        self.open_code = 0
        self.screenshot = 0
        self.launcher_log = "launched\n"
        self.driver_log = READY
        self.calls, self.kills, self.naps = [], [], []
        self.opened = False

    def run_tool(self, command, **options):
        self.calls.append((command, options))
        if command[0] == "ps":
            table = self.alive if self.opened else self.already
            return done(
                stdout="".join(f"{p} {path}\n" for path, pids in table.items() for p in pids)
            )
        if command[0] == "open":
            self.opened = True
            self.logs.mkdir(parents=True)
            (self.logs / "launcher.log").write_text(self.launcher_log)
            (self.logs / "boot_journal.log").write_text("boot\n")
            (self.logs / f"{APP}_2026.log").write_text(self.driver_log)
            return subprocess.CompletedProcess(command, self.open_code, "out", "err")
        if isinstance(self.screenshot, Exception):
            raise self.screenshot
        return done(self.screenshot)

    def sleep(self, seconds):
        self.naps.append(seconds)
        self.now += seconds

    def kill(self, pid, sent):
        self.kills.append((pid, sent))
        if pid == 11:
            raise ProcessLookupError

    def main(self, platform="darwin", actions="true"):
        errors = io.StringIO()
        with (
            mock.patch.object(observer.sys, "platform", platform),
            mock.patch.object(observer.sys, "argv", ["x", str(self.app), str(self.output)]),
            mock.patch.object(observer.subprocess, "run", self.run_tool),
            mock.patch.object(observer.time, "monotonic", lambda: self.now),
            mock.patch.object(observer.time, "sleep", self.sleep),
            mock.patch.object(observer.os, "kill", self.kill),
            mock.patch.dict(os.environ, {"GITHUB_ACTIONS": actions, "HOME": str(self.home)}),
            contextlib.redirect_stderr(errors),
        ):
            code = observer.main()
        self.errors = errors.getvalue()
        return code

    def result(self):
        return json.loads((self.output / "result.json").read_bytes())

    def test_a_healthy_launch_is_observed_for_45_seconds(self):
        self.assertEqual(self.main(), 0)
        report = self.result()
        self.assertEqual(report["app"], str(self.app))
        self.assertEqual(report["open"], {"code": 0, "stdout": "out", "stderr": "err"})
        self.assertEqual(len(report["samples"]), 45)
        self.assertEqual(
            report["samples"][1], {"seconds": 1.0, "launcher": [11], "hammerspoon": [12]}
        )
        self.assertEqual(self.naps, [1] * 45)
        self.assertEqual(report["startup_ready"], READY)
        self.assertIs(report["survived_observation"], True)
        self.assertIs(report["full_functionality_validated"], False)
        self.assertEqual(report["screenshot_exit"], 0)
        self.assertNotIn("error", report)
        self.assertEqual(self.errors, "")
        self.assertTrue((self.output / "result.json").read_text().endswith("}\n"))
        for name in ("launcher.log", "boot_journal.log"):
            self.assertEqual((self.output / name).read_bytes(), (self.logs / name).read_bytes())
        self.assertTrue((self.output / f"lua-logs/{APP}_2026.log").is_file())
        self.assertEqual(self.kills, [(11, signal.SIGTERM), (12, signal.SIGTERM)])
        opened = [call for call in self.calls if call[0][0] == "open"]
        self.assertEqual(
            opened,
            [
                (
                    ["open", "-n", str(self.app)],
                    {"capture_output": True, "text": True, "timeout": 10},
                )
            ],
        )
        self.assertIn(
            (
                ["screencapture", "-x", str(self.output / "desktop.png")],
                {"capture_output": True, "timeout": 10},
            ),
            self.calls,
        )

    def failed(self, error):
        self.assertEqual(self.main(), 1)
        report = self.result()
        self.assertEqual(report["error"], error)
        self.assertNotIn("survived_observation", report)
        self.assertTrue(self.errors.startswith("release launch failed: " + error))
        return report

    def test_a_missing_process_is_tolerated_only_before_ten_seconds(self):
        for attribute in ("launcher", "engine"):
            for pids in ([], [1, 2]):
                with self.subTest(attribute=attribute, pids=pids):
                    self.setUp()
                    self.alive[str(getattr(self, attribute))] = pids
                    report = self.failed(
                        "RuntimeError: Published application did not retain both exact processes"
                    )
                    self.assertEqual(report["samples"][-1]["seconds"], 10.0)

    def test_fatal_launcher_log_and_open_failure(self):
        self.launcher_log = "FATAL: x\n"
        self.failed("RuntimeError: Published application reported a fatal startup failure")
        self.setUp()
        self.open_code = 1
        self.assertEqual(self.main(), 1)
        self.assertIn("CalledProcessError", self.result()["error"])

    def test_screenshot_timeout_is_recorded(self):
        self.screenshot = subprocess.TimeoutExpired("screencapture", 10)
        self.assertEqual(self.main(), 0)
        report = self.result()
        self.assertEqual(report["screenshot_error"], "Screenshot timed out")
        self.assertNotIn("screenshot_exit", report)

    def test_prerequisites(self):
        for platform, actions in (("linux", "true"), ("darwin", "false")):
            with self.assertRaisesRegex(
                RuntimeError, "^Release launch observation requires a disposable macOS runner$"
            ):
                self.main(platform, actions)
        self.assertFalse(self.output.exists())
        for missing in (self.launcher, self.engine):
            missing.unlink()
            with self.assertRaisesRegex(
                RuntimeError, "^Downloaded application is missing its executables$"
            ):
                self.main()
            missing.write_bytes(b"x")
            self.output.rmdir()
        for path in (self.launcher, self.engine):
            self.already = {str(path): [1]}
            with self.assertRaisesRegex(RuntimeError, "^A fixture executable is already running$"):
                self.main()
            self.output.rmdir()
        self.already = {}
        self.logs.mkdir(parents=True)
        (self.logs / "launcher.log").write_text("old")
        with self.assertRaisesRegex(RuntimeError, "^Release launch requires a fresh launcher log$"):
            self.main()


class Script(unittest.TestCase):
    def test_install_entry_requires_a_disposable_runner(self):
        script = str(DIAGNOSTICS / "macos/launch/macos-release-launch.py")
        result = subprocess.run(
            [sys.executable, script, "--install-published"],
            capture_output=True,
            text=True,
            check=False,
            env={**os.environ, "GITHUB_ACTIONS": "false"},
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn(
            "Published release installation requires a disposable macOS runner", result.stderr
        )


if __name__ == "__main__":
    unittest.main()
