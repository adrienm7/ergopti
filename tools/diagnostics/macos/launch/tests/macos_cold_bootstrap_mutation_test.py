#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_cold_bootstrap_mutation_test.py
"""Drive the cold MLX receiving end to end against a temporary repository.

The signed application, its resources and the stock runtimes are temporary
files; every command, the Hammerspoon consumer and the process census are fakes.
Nothing native is qualified: these pin the receiver's own rules and literals.
"""

import copy
import hashlib
import importlib.util
import os
import shutil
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

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
SPEC = importlib.util.spec_from_file_location(
    "macos_cold_bootstrap", DIAGNOSTICS / "macos/launch/macos_cold_bootstrap.py"
)
cold = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(cold)

SHA = "c" * 40
PREFIX = rel("ergoptia.macos").removesuffix("/macos")
SOURCES = (
    "macos/ai/engine/network-retry.sh",
    "macos/ai/engine/ensure-mlx-deps.sh",
    "macos/ai/engine/managed_bootstrap_http.py",
    "macos/ai/engine/local_servers/mlx_deps_checker.lua",
    "macos/ai/engine/uv-release.sh",
    "macos/ai/engine/managed-python-release.sh",
    "macos/ai/engine/managed-python-downloads.json",
    "macos/ai/adapters/native_bootstrap_pty.lua",
    "macos/ai/adapters/python_interpreter.lua",
    "macos/core/network/adapters/native_http.py",
    "_shared/core/network/adapters/python_network_proxy_policy.py",
    "_shared/core/lifecycle/engine/core/native_pty_receipt.lua",
    "_shared/core/network/data/proxy_policy.json",
    "_shared/core/network/data/download_retry.json",
    "_shared/ai/data/managed_python_release.json",
    "_shared/core/text/data/identifiers.sh",
    "macos/uv.lock",
    "macos/pyproject.toml",
)
UV_OUTPUT = "uv 0.13.17 (d5cdcc6f2 2026-12-16 aarch64-apple-darwin)"
DIGEST_OF = lambda data: hashlib.sha256(data).hexdigest()


def done(code=0, stdout="", stderr=""):
    return SimpleNamespace(returncode=code, stdout=stdout, stderr=stderr)


class Constants(unittest.TestCase):
    def test_pinned_inputs(self):
        self.assertEqual(cold.SOURCE_PATHS, SOURCES)
        self.assertEqual(str(cold.PREFIX), PREFIX)
        self.assertEqual(
            cold.HAMMERSPOON_ARCHIVE_SHA256,
            "11bb1c90faf5427f37c7bd4fe7eab9774ae43e1d5cb020c5b3088dac32849efa",
        )
        self.assertEqual(cold.HAMMERSPOON_ARCHIVE_BYTES, 9704557)
        self.assertEqual(cold.HAMMERSPOON_CACHE, cold.REPOSITORY / "build/cache/hammerspoon")
        self.assertEqual(cold.REPOSITORY, DIAGNOSTICS.parents[1])

    def test_uv_version_is_the_exact_wheel_display(self):
        self.assertEqual(cold.validate_uv_version(UV_OUTPUT), "uv 0.13.17")
        with self.assertRaisesRegex(
            RuntimeError, "^Cold uv does not match the independently pinned version$"
        ):
            cold.validate_uv_version("uv 0.13.17")


class Paths(unittest.TestCase):
    def names(self, environment, selected="/sel"):
        with mock.patch.object(
            cold.subprocess, "run", return_value=done(stdout=selected + "\n")
        ) as run:
            result = cold.isolated_runtime_paths(environment)
        run.assert_called_once_with(
            ["/usr/bin/xcode-select", "-p"], capture_output=True, text=True, check=True
        )
        return result

    def test_every_stock_location_and_developer_folder(self):
        result = self.names({"DEVELOPER_DIR": "/dev-dir"})
        expected = {
            "/usr/bin/python3",
            "/opt/homebrew/bin/python3",
            "/Library/Frameworks/Python.framework/Versions/Current/bin/python3",
            "/usr/local/bin/python3",
            "/opt/homebrew/bin/uv",
            "/usr/local/bin/uv",
            "/usr/bin/uv",
            "/Applications/Xcode.app/Contents/Developer/usr/bin/python3",
            "/Library/Developer/CommandLineTools/usr/bin/python3",
            "/sel/usr/bin/python3",
            "/dev-dir/usr/bin/python3",
        }
        expected |= {str(Path(path).resolve()) for path in expected}
        self.assertEqual(result, sorted(expected))
        self.assertNotIn("/dev-dir/usr/bin/python3", self.names({"DEVELOPER_DIR": ""}))

    def test_paths_with_control_characters_are_refused(self):
        for bad in ("/a\rb", "/a\nb", "/a\0b"):
            with (
                mock.patch.object(Path, "resolve", lambda self: self),
                self.assertRaisesRegex(RuntimeError, "^Cold isolation runtime path refused$"),
            ):
                self.names({"DEVELOPER_DIR": bad})
        with mock.patch.object(Path, "resolve", lambda self: Path("relative")):
            with self.assertRaisesRegex(RuntimeError, "path refused"):
                self.names({})

    def test_profile_denies_exactly_the_literals(self):
        self.assertEqual(
            cold.sandbox_profile(["/a b", "/\u00e9"]),
            "(version 1)\n(allow default)\n(deny file-read* process-exec\n"
            '  (literal "/a b")\n  (literal "/\u00e9")\n)\n',
        )


class Isolation(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.binary = self.root / "python3"
        self.binary.write_bytes(b"binary")
        self.script = self.root / "uv"
        self.script.write_bytes(b"script")
        self.replies = {}
        self.calls = []

    def run_tool(self, command, **options):
        self.calls.append((command, options))
        if command[0] == "/usr/bin/lipo":
            return done(0 if command[1] == str(self.binary) else 1)
        if command[0] == "/usr/bin/sandbox-exec":
            kind = "read" if command[3] == "/bin/cat" else "exec"
            return self.replies.get(kind, done(1, stderr="x: Operation not permitted"))
        return done()

    def qualify(self, paths=None):
        paths = paths or [str(self.binary), str(self.script), str(self.root / "absent")]
        with mock.patch.object(cold.subprocess, "run", self.run_tool):
            return cold.qualify_runtime_isolation(paths, "/profile")

    def test_observations_of_native_and_script_runtimes(self):
        info = self.binary.stat()
        result = self.qualify()
        self.assertEqual(len(result), 2)
        self.assertEqual(
            result[0],
            {
                "path": str(self.binary),
                "sha256": DIGEST_OF(b"binary"),
                "device": info.st_dev,
                "inode": info.st_ino,
                "bytes": 6,
                "read_denied": True,
                "native": True,
                "exec_denied": True,
            },
        )
        self.assertEqual((result[1]["native"], result[1]["exec_denied"]), (False, False))
        path = str(self.binary)
        self.assertEqual(
            self.calls[:4],
            [
                (
                    ["/usr/bin/sandbox-exec", "-f", "/profile", "/bin/cat", path],
                    {
                        "stdout": subprocess.DEVNULL,
                        "stderr": subprocess.PIPE,
                        "text": True,
                        "timeout": 15,
                    },
                ),
                (
                    ["/usr/bin/lipo", path, "-verify_arch", "arm64"],
                    {"capture_output": True, "timeout": 15},
                ),
                ([path, "--version"], {"capture_output": True, "timeout": 15, "check": True}),
                (
                    ["/usr/bin/sandbox-exec", "-f", "/profile", path, "--version"],
                    {"capture_output": True, "text": True, "timeout": 15},
                ),
            ],
        )

    def test_each_denial_must_be_real(self):
        for kind, message in (("read", "read"), ("exec", "execution")):
            for reply in (done(0, stderr="Operation not permitted"), done(1, stderr="missing")):
                self.replies = {kind: reply}
                with self.assertRaisesRegex(
                    RuntimeError, f"^Cold isolation did not deny real runtime {message}$"
                ):
                    self.qualify()

    def test_a_native_denial_is_mandatory(self):
        with self.assertRaisesRegex(
            RuntimeError, "^Cold isolation requires a genuine native stock runtime denial$"
        ):
            self.qualify([str(self.script)])

    def test_a_changed_runtime_is_refused(self):
        real = self.run_tool

        def rewrite(command, **options):
            if command[0] == "/usr/bin/lipo":
                self.script.write_bytes(b"other!")
            return real(command, **options)

        with (
            mock.patch.object(cold.subprocess, "run", rewrite),
            self.assertRaisesRegex(
                RuntimeError, "^Stock runtime changed during cold isolation qualification$"
            ),
        ):
            cold.qualify_runtime_isolation([str(self.script)], "/profile")


def caller(config_driver, receipt_path, source):
    return {
        "success": True,
        "state": "ready",
        "runtime_installed": True,
        "runtime": "native Hammerspoon",
        "tasks": 1,
        "absent_python_selected": True,
        "python_resolver": "unmodified production resolver",
        "python_state": "python_missing",
        "native_python_candidates_count": 0,
        "denied_runtime_paths": ["/x"],
        "receipt_retired": True,
        "receipt_removed": True,
        "worker_status": 0,
        "nonce": "n",
        "physical_receipt": {
            "version": 1,
            "nonce": "n",
            "state": "retired",
            "group_retired": True,
            "guardian_reaped": True,
            "pty_eof": True,
            "handles_closed": True,
            "status_valid": True,
            "exit_status": 0,
            "worker_status": 0,
            "source_admitted": True,
        },
        "source_sha256": source,
        "native_cli": ["--managed-pty-worker", "1800000"],
        "worker_pid": 1,
        "receipt_path": receipt_path,
    }


class Validation(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        script = self.root / "ai/engine/ensure-mlx-deps.sh"
        script.parent.mkdir(parents=True)
        script.write_bytes(b"deps")
        self.config = {"driver": str(self.root), "denied_runtime_paths": ["/x"]}
        self.result = caller(str(self.root), str(self.root / "gone"), DIGEST_OF(b"deps"))

    def refused(self, message, change):
        value = copy.deepcopy(self.result)
        change(value)
        with self.assertRaises(RuntimeError) as caught:
            cold.validate(value, self.config)
        self.assertEqual(str(caught.exception), message)

    def test_complete_receipt(self):
        cold.validate(self.result, self.config)
        cold.validate({**self.result, "error": "", "ui_failure": None}, self.config)

    def test_every_caller_fact_is_required(self):
        message = "Native cold caller did not prove a successful retired installation"
        for change in (
            {"error": "x"},
            {"success": 1},
            {"state": "busy"},
            {"runtime_installed": 1},
            {"runtime": "lua"},
            {"tasks": 2},
            {"absent_python_selected": False},
            {"python_resolver": "stub"},
            {"python_state": "found"},
            {"native_python_candidates_count": False},
            {"native_python_candidates_count": 1},
            {"denied_runtime_paths": []},
            {"receipt_retired": 1},
            {"receipt_removed": None},
            {"worker_status": 1},
            {"ui_failure": "x"},
        ):
            with self.subTest(change=change):
                self.refused(message, lambda v: v.update(change))

    def test_the_physical_receipt_is_literal_and_typed(self):
        message = "Native cold physical receipt is incomplete"
        for name, value in self.result["physical_receipt"].items():
            wrong = 2 if type(value) is int else value + "x" if type(value) is str else False
            with self.subTest(name=name):
                self.refused(message, lambda v: v["physical_receipt"].update({name: wrong}))
            if type(value) is bool:
                self.refused(message, lambda v: v["physical_receipt"].update({name: 1}))
            if type(value) is int:
                self.refused(message, lambda v: v["physical_receipt"].update({name: float(value)}))
        self.refused(message, lambda v: v.pop("physical_receipt"))

        def numeric_nonce(value):
            value["nonce"] = 5
            value["physical_receipt"]["nonce"] = 5

        self.refused(message, numeric_nonce)
        self.refused(message, lambda v: v.update(worker_status=0.0))
        self.refused(message, lambda v: v.update(tasks=True))

    def test_source_and_cli_identity(self):
        self.refused(
            "Native cold executed source differs from admitted source",
            lambda v: v.update(source_sha256="0"),
        )
        message = "Native cold CLI or private receipt retirement differs"
        for change in (
            {"native_cli": ["--managed-pty-worker", "1"]},
            {"worker_pid": True},
            {"worker_pid": 0},
            {"receipt_path": str(self.root)},
        ):
            self.refused(message, lambda v: v.update(change))


class Receiving(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()

    def receive(self, platform="darwin", machine="arm64", sha=SHA, owned=None):
        app = self.root / "app"
        app.mkdir(exist_ok=True)
        self.output = self.root / "output"
        shutil.rmtree(self.output, ignore_errors=True)
        with (
            mock.patch.object(cold.sys, "platform", platform),
            mock.patch.object(cold.platform, "machine", lambda: machine),
            mock.patch.dict(os.environ, {"GITHUB_SHA": sha}),
            mock.patch.object(cold, "receive_owned", owned or (lambda *_: None)),
        ):
            cold.receive(app, self.output)

    def test_hosts_and_source_are_admitted_first(self):
        for options in ({"platform": "linux"}, {"machine": "x86_64"}):
            with self.assertRaisesRegex(
                RuntimeError, "^Native cold MLX receiving requires macOS arm64$"
            ):
                self.receive(**options)
        for sha in ("", "c" * 39, "c" * 41, "C" * 40):
            with self.assertRaisesRegex(
                RuntimeError, "^Cold receiving requires the exact CI source SHA$"
            ):
                self.receive(sha=sha)
        self.assertFalse(self.output.exists())

    def test_the_output_is_private_and_receives_the_exact_inputs(self):
        calls = []
        self.receive(owned=lambda *arguments: calls.append(arguments))
        self.assertEqual(calls, [(self.root / "app", self.output, SHA)])
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o700)
        self.assertEqual(list(self.output.iterdir()), [])

    def test_a_failure_leaves_a_typed_refusal(self):
        def fail(*_):
            raise KeyError("x")

        with self.assertRaises(KeyError):
            self.receive(owned=fail)
        self.assertEqual(
            (self.output / "receipt.json").read_bytes(),
            b'{"version": 1, "status": "failed", "refusal": '
            b'"native_cold_bootstrap_prerequisite_or_receiving_refused", '
            b'"exception_type": "KeyError"}\n',
        )

    def test_an_existing_receipt_or_replaced_directory_is_left_alone(self):
        def publish(_app, output, _sha):
            (output / "receipt.json").write_text("kept")
            raise KeyError("x")

        with self.assertRaises(KeyError):
            self.receive(owned=publish)
        self.assertEqual((self.output / "receipt.json").read_text(), "kept")

        def replace(_app, output, _sha):
            output.rename(self.root / "moved")
            output.mkdir()
            raise KeyError("x")

        with self.assertRaises(KeyError):
            self.receive(owned=replace)
        self.assertFalse((self.output / "receipt.json").exists())


if __name__ == "__main__":
    unittest.main()
