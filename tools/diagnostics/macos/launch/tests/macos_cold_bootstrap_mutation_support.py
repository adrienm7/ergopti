#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_cold_bootstrap_mutation_support.py
"""The temporary world of fakes the cold receiving tests run in.

The repository, the application, the archive and the stock runtime are temporary
files; codesign, the sandbox, Hammerspoon, the process census and the clock are
fakes.
"""

import hashlib
import json
import plistlib
import shutil
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_cold_bootstrap as cold  # noqa: E402
import macos_engine  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS, rel  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]

SHA = "d" * 40
UV_OUTPUT = "uv 0.13.17 (d5cdcc6f2 2026-12-16 aarch64-apple-darwin)"
ARCHIVE = b"official hammerspoon zip"
RELEASE = {"downloads": {"cpython-3.11.18-darwin-aarch64-none": dict(major=3, minor=11, patch=9)}}
RELEASE_SOURCE = "common/ai/data/managed_python_release.json"


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def done(code=0, stdout="", stderr=""):
    return SimpleNamespace(returncode=code, stdout=stdout, stderr=stderr)


class Clock:
    def __init__(self):
        self.now = 0.0
        self.sleeps = []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds


class World:
    """One temporary repository and application with every native edge faked."""

    def __init__(self, root):
        self.root = root
        self.repo = root / "repo"
        self.app = root / "Built.app"
        self.output = root / "output"
        self.clock = Clock()
        self.calls = []
        self.launched = None
        self.lifecycle = []
        self.signals = []
        self.asked = []
        self.survivors = lambda: []
        self.publish_at = 0.0
        self.exit_code = None
        self.python_version = "3.11.9\n"
        self.sync_hash = None
        self.codesign_status = 0
        self.compactor_status = 0
        self.during = lambda: None
        self.runtime = root / "stock-python3"
        self.runtime.write_bytes(b"stock runtime")
        self.build_repository()
        self.build_application()

    def build_repository(self):
        for relative in cold.SOURCE_PATHS:
            data = json.dumps(RELEASE).encode() if relative == RELEASE_SOURCE else relative.encode()
            for base in (self.repo, self.app / "Contents/Resources"):
                target = base / cold.PREFIX / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
        tool = self.repo / f"{rel('tools', 'diagnostics')}/macos/launch/macos_cold_bootstrap.py"
        tool.parent.mkdir(parents=True)
        tool.write_bytes(b"receiver")
        tool.with_suffix(".lua").write_bytes(b"caller")
        archive = self.repo / "cache/Hammerspoon-1.1.1.zip"
        archive.parent.mkdir()
        archive.write_bytes(ARCHIVE)

    def build_application(self):
        self.helper = self.app / f"Contents/MacOS/{APP}"
        engine = macos_engine.engine_executable(self.app)
        for path, data in ((self.helper, b"launcher"), (engine, b"engine")):
            path.parent.mkdir(parents=True)
            path.write_bytes(data)
        info = macos_engine.engine_bundle(self.app) / "Contents/Info.plist"
        info.write_bytes(plistlib.dumps({"CFBundleShortVersionString": "1.1.1"}))
        stamp = self.app / "Contents/Resources" / cold.PREFIX / "common/build_stamp.txt"
        stamp.write_text("version=1\ncommit=" + SHA + "\n", encoding="utf-8")

    # Fakes of the native edges.
    def run(self, command, **options):
        self.calls.append((command, options))
        if command[0] == "/usr/bin/ditto":
            shutil.copytree(command[1], command[2])
            return done()
        if command[0] == "/usr/bin/codesign":
            return self.checked(command, options, done(self.codesign_status))
        if command[0] == "node":
            source = Path(command[-1]).read_bytes()
            return self.checked(command, options, done(self.compactor_status, source))
        if command[0] == "/usr/bin/lipo" or command == [str(self.runtime), "--version"]:
            return done()
        if command[0] == "/usr/bin/sandbox-exec":
            if command[3] == "/bin/cat" or command[3] == str(self.runtime):
                return done(1, stderr="Operation not permitted")
            if command[-1] == "--version":
                return done(stdout=UV_OUTPUT + "\n")
            return done(stdout=self.python_version)
        raise AssertionError(f"Unexpected command {command}")

    def checked(self, command, options, result):
        if options.get("check") and result.returncode:
            raise subprocess.CalledProcessError(result.returncode, command)
        return result

    def popen(self, command, **options):
        config = json.loads(Path(options["env"]["ERGOPTI_COLD_BOOTSTRAP_CONFIG"]).read_text())
        options["stdout"].write(b"consumer log\n")
        self.launched = (command, options, config)
        return SimpleNamespace(poll=lambda: self.exit_code)

    def publish(self):
        """What the Lua caller leaves once it is done."""
        config = self.launched[2]
        source = Path(config["driver"]) / "ai/engine/ensure-mlx-deps.sh"
        venv = Path(config["venv"])
        venv.mkdir(parents=True, exist_ok=True)
        driver = Path(config["driver"])
        fingerprint = ":".join(
            sha256((driver / name).read_bytes()) for name in ("pyproject.toml", "uv.lock")
        )
        (venv / ".last_sync_hash").write_text((self.sync_hash or fingerprint) + "\n")
        self.during()
        result = caller(config, sha256(source.read_bytes()), str(self.root / "retired"))
        Path(config["result"]).write_text(json.dumps(result))
        self.result = result

    def sleep(self, seconds):
        self.clock.sleep(seconds)
        if not Path(self.launched[2]["result"]).exists() and self.clock.now >= self.publish_at:
            self.publish()

    def matching(self, helper):
        self.asked.append(helper)
        return list(self.survivors())

    def native_lifecycle(self):
        native = SimpleNamespace(
            matching=self.matching,
            signal=lambda *arguments: self.signals.append(arguments),
        )
        return SimpleNamespace(
            NativeProcesses=lambda: native,
            cleanup=lambda *arguments: self.lifecycle.append(arguments),
        )

    def patches(self):
        tool = self.repo / f"{rel('tools', 'diagnostics')}/macos/launch/macos_cold_bootstrap.py"
        isolate = mock.Mock(return_value=[str(self.runtime)])
        self.isolate = isolate
        clock = SimpleNamespace(monotonic=self.clock.monotonic, sleep=self.sleep)
        return [
            mock.patch.object(cold, "REPOSITORY", self.repo),
            mock.patch.object(cold, "__file__", str(tool)),
            mock.patch.object(cold, "HAMMERSPOON_CACHE", self.repo / "cache"),
            mock.patch.object(cold, "HAMMERSPOON_ARCHIVE_SHA256", sha256(ARCHIVE)),
            mock.patch.object(cold, "HAMMERSPOON_ARCHIVE_BYTES", len(ARCHIVE)),
            mock.patch.object(cold, "isolated_runtime_paths", isolate),
            mock.patch.object(cold, "native_lifecycle", self.native_lifecycle),
            mock.patch.object(cold.subprocess, "run", self.run),
            mock.patch.object(cold.subprocess, "Popen", self.popen),
            mock.patch.object(cold, "time", clock),
        ]

    def receive(self):
        self.output.mkdir(exist_ok=True)
        patches = self.patches()
        for patch in patches:
            patch.start()
        try:
            # The caller publishes on the first poll unless a later time is asked.
            cold.receive_owned(self.app, self.output, SHA)
        finally:
            for patch in reversed(patches):
                patch.stop()

    def receipt(self):
        return json.loads((self.output / "receipt.json").read_text(encoding="utf-8"))


def caller(config, source, receipt_path):
    physical = dict.fromkeys(
        ("group_retired", "guardian_reaped", "pty_eof", "handles_closed"), True
    )
    physical.update(status_valid=True, source_admitted=True, state="retired", nonce="n")
    physical.update(version=1, exit_status=0, worker_status=0)
    result = dict.fromkeys(
        ("success", "runtime_installed", "absent_python_selected", "receipt_retired"), True
    )
    result.update(receipt_removed=True, state="ready", runtime="native Hammerspoon", tasks=1)
    result.update(python_resolver="unmodified production resolver", python_state="python_missing")
    result.update(native_python_candidates_count=0, worker_status=0, nonce="n", worker_pid=5)
    result.update(denied_runtime_paths=config["denied_runtime_paths"], source_sha256=source)
    result.update(physical_receipt=physical, receipt_path=receipt_path)
    result["native_cli"] = ["--managed-pty-worker", "1800000"]
    return result
