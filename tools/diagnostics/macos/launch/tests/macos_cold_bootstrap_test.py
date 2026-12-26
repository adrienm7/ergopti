"""Independent receiving rejection cases; these do not emulate native macOS."""

import copy
import ast
import json
import shutil
import subprocess
import tempfile
from pathlib import Path
import unittest
from unittest import mock
from subprocess import CompletedProcess

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import macos_cold_bootstrap as cold

from macos_cold_bootstrap import PREFIX, REPOSITORY, SOURCE_PATHS, digest, validate


class ColdReceiptTests(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.TemporaryDirectory()
        self.addCleanup(self.root.cleanup)
        driver = Path(self.root.name) / "driver"
        source = driver / "ai/engine/ensure-mlx-deps.sh"
        source.parent.mkdir(parents=True)
        source.write_text("independent source bytes\n")
        self.config = {
            "driver": str(driver),
            "denied_runtime_paths": ["/usr/bin/python3"],
        }
        self.result = {
            "success": True,
            "state": "ready",
            "runtime_installed": True,
            "runtime": "native Hammerspoon",
            "tasks": 1,
            "absent_python_selected": True,
            "python_resolver": "unmodified production resolver",
            "python_state": "python_missing",
            "native_python_candidates_count": 0,
            "denied_runtime_paths": ["/usr/bin/python3"],
            "receipt_retired": True,
            "receipt_removed": True,
            "worker_status": 0,
            "nonce": "independent-nonce",
            "source_sha256": digest(source),
            "native_cli": ["--managed-pty-worker", "1800000"],
            "worker_pid": 123,
            "receipt_path": str(Path(self.root.name) / "removed-receipt"),
            "physical_receipt": {
                "version": 1,
                "nonce": "independent-nonce",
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
        }

    def test_real_source_inventory_contains_the_loadable_shared_receipt(self):
        self.assertIn("_shared/core/lifecycle/engine/core/native_pty_receipt.lua", SOURCE_PATHS)
        self.assertNotIn("_shared/core/llm/native_pty_receipt.lua", SOURCE_PATHS)
        for relative in SOURCE_PATHS:
            with self.subTest(source=relative):
                self.assertTrue((REPOSITORY / PREFIX / relative).is_file())

    def test_the_package_holds_its_lua_without_comments_and_a_stale_source_is_refused(self):
        # Trial run 51520535953: the application's Lua has shipped without its comments
        # since 2026-12-22, and the comparison still wanted the repository's bytes.
        resources = Path(self.root.name) / "Resources"
        for relative in SOURCE_PATHS:
            packaged = resources / PREFIX / relative
            packaged.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(REPOSITORY / PREFIX / relative, packaged)
        lua = "macos/ai/engine/local_servers/mlx_deps_checker.lua"
        with self.assertRaisesRegex(RuntimeError, "stale: " + lua):
            cold.admit_bundled_sources(resources)
        subprocess.run(
            ["node", str(cold.COMPACTOR), str(resources)], capture_output=True, check=True
        )
        admitted = cold.admit_bundled_sources(resources)
        self.assertEqual(
            admitted, {name: digest(REPOSITORY / PREFIX / name) for name in SOURCE_PATHS}
        )
        for relative in (lua, "macos/uv.lock"):
            with self.subTest(source=relative):
                packaged = resources / PREFIX / relative
                kept = packaged.read_bytes()
                packaged.write_bytes(kept + b"local changed = 1\n")
                with self.assertRaisesRegex(RuntimeError, "stale: " + relative):
                    cold.admit_bundled_sources(resources)
                packaged.write_bytes(kept)

    def test_independently_authored_complete_receipt(self):
        validate(self.result, self.config)

    def test_every_physical_closure_fence_required(self):
        for name in (
            "group_retired",
            "guardian_reaped",
            "pty_eof",
            "handles_closed",
            "status_valid",
            "source_admitted",
        ):
            for value in (False, None, 1, "true"):
                with self.subTest(name=name, value=value):
                    changed = copy.deepcopy(self.result)
                    changed["physical_receipt"][name] = value
                    with self.assertRaises(RuntimeError):
                        validate(changed, self.config)

    def test_source_callback_cli_and_receipt_retirement_are_independent(self):
        for name, value in (
            ("source_sha256", "0" * 64),
            ("worker_status", False),
            ("worker_status", 74),
            ("tasks", True),
            ("nonce", "foreign"),
            ("native_cli", ["--managed-pty-worker", "600000"]),
            ("receipt_retired", False),
            ("receipt_removed", False),
            ("python_resolver", "fake missing Python adapter"),
            ("python_state", "ready"),
            ("native_python_candidates_count", True),
            ("native_python_candidates_count", 1),
            ("denied_runtime_paths", []),
        ):
            with self.subTest(name=name):
                changed = copy.deepcopy(self.result)
                changed[name] = value
                with self.assertRaises(RuntimeError):
                    validate(changed, self.config)
        path = Path(self.result["receipt_path"])
        path.touch()
        with self.assertRaises(RuntimeError):
            validate(self.result, self.config)


class ColdIsolationBoundaryTests(unittest.TestCase):
    """Portable literal/refusal checks; mocks do not qualify native isolation."""

    def test_literal_profile_has_only_scoped_runtime_read_and_exec_denials(self):
        self.assertEqual(
            cold.sandbox_profile(["/usr/bin/python3", "/opt/homebrew/bin/uv"]),
            "(version 1)\n(allow default)\n(deny file-read* process-exec\n"
            '  (literal "/usr/bin/python3")\n'
            '  (literal "/opt/homebrew/bin/uv")\n)\n',
        )
        lua = Path(cold.__file__).with_suffix(".lua").read_text()
        self.assertIn("local selected, state = python.resolve()", lua)
        self.assertIn("#python.native_candidates()", lua)
        self.assertNotIn("python.resolve =", lua)
        self.assertNotIn("python.native_candidates =", lua)
        self.assertNotIn("python._set_deps", lua)

    def test_mocked_probe_boundary_requires_allowed_before_and_denied_inside(self):
        with tempfile.TemporaryDirectory() as directory:
            file = Path(directory) / "stock-runtime"
            file.write_bytes(b"independent runtime identity bytes")
            profile = Path(directory) / "cold-runtime.sb"
            paths = [str(file)]
            calls = []

            def probe(argv, **_kwargs):
                calls.append(argv)
                denied = argv[0] == "/usr/bin/sandbox-exec"
                return CompletedProcess(
                    argv,
                    126 if denied else 0,
                    stdout="",
                    stderr="Operation not permitted" if denied else "",
                )

            with mock.patch.object(cold.subprocess, "run", side_effect=probe):
                received = cold.qualify_runtime_isolation(paths, profile)
            actual = file.stat()
            self.assertEqual(
                received,
                [
                    {
                        "path": str(file),
                        "sha256": digest(file),
                        "device": actual.st_dev,
                        "inode": actual.st_ino,
                        "bytes": len(b"independent runtime identity bytes"),
                        "read_denied": True,
                        "native": True,
                        "exec_denied": True,
                    }
                ],
            )
            self.assertEqual(
                calls,
                [
                    [
                        "/usr/bin/sandbox-exec",
                        "-f",
                        str(profile),
                        "/bin/cat",
                        str(file),
                    ],
                    ["/usr/bin/lipo", str(file), "-verify_arch", "arm64"],
                    [str(file), "--version"],
                    [
                        "/usr/bin/sandbox-exec",
                        "-f",
                        str(profile),
                        str(file),
                        "--version",
                    ],
                ],
            )

    def test_mocked_kernel_probe_refuses_allowed_read_exec_and_missing_native_proof(
        self,
    ):
        with tempfile.TemporaryDirectory() as directory:
            file = Path(directory) / "stock-runtime"
            file.write_bytes(b"independent runtime identity bytes")
            for refusal in (
                "read_allowed",
                "exec_allowed",
                "wrong_error",
                "no_native",
                "changed_bytes",
            ):
                file.write_bytes(b"independent runtime identity bytes")
                with self.subTest(refusal=refusal):

                    def probe(argv, **_kwargs):
                        denied = argv[0] == "/usr/bin/sandbox-exec"
                        read = "/bin/cat" in argv
                        native = argv[0] == "/usr/bin/lipo"
                        code = 126 if denied else 0
                        if (read and refusal == "read_allowed") or (
                            denied and not read and refusal == "exec_allowed"
                        ):
                            code = 0
                        if native and refusal == "no_native":
                            code = 1
                        if denied and not read and refusal == "changed_bytes":
                            file.write_bytes(b"changed independent bytes")
                        error = (
                            "No such file"
                            if refusal == "wrong_error"
                            else "Operation not permitted"
                        )
                        return CompletedProcess(
                            argv, code, stdout="", stderr=error if denied else ""
                        )

                    with mock.patch.object(cold.subprocess, "run", side_effect=probe):
                        with self.assertRaises(RuntimeError):
                            cold.qualify_runtime_isolation([str(file)], Path(directory) / "profile")


class ColdIsolationLipoGrammarTests(unittest.TestCase):
    """Portable argv regression against Apple's published grammar, not native credit."""

    def test_input_file_precedes_greedy_verify_arch_arguments(self):
        # Apple cctools misc/lipo.c, Git blob f7b0fd6ddea7d3c5e77b1789d547542ca7ba74ae,
        # consumes EVERY argument after -verify_arch as an architecture. Its usage
        # is lipo <input_file> <command>; a file after arm64 is not a native probe.
        with tempfile.TemporaryDirectory() as directory:
            file = Path(directory) / "stock runtime"
            file.write_bytes(b"portable argv boundary only; not a native binary\n")
            profile = Path(directory) / "profile"
            calls = []

            def probe(argv, **_kwargs):
                calls.append(argv)
                if argv[0] == "/usr/bin/lipo":
                    self.assertEqual(argv, ["/usr/bin/lipo", str(file), "-verify_arch", "arm64"])
                denied = argv[0] == "/usr/bin/sandbox-exec"
                return cold.subprocess.CompletedProcess(
                    argv,
                    126 if denied else 0,
                    stdout="",
                    stderr="Operation not permitted" if denied else "",
                )

            with (
                mock.patch.object(cold.subprocess, "run", side_effect=probe),
                mock.patch.object(cold.platform, "machine", return_value="arm64"),
            ):
                result = cold.qualify_runtime_isolation([str(file)], profile)
            self.assertEqual(len(result), 1)
            self.assertIs(result[0]["read_denied"], True)
            self.assertIs(result[0]["native"], True)
            self.assertIs(result[0]["exec_denied"], True)
            self.assertEqual(
                calls,
                [
                    [
                        "/usr/bin/sandbox-exec",
                        "-f",
                        str(profile),
                        "/bin/cat",
                        str(file),
                    ],
                    ["/usr/bin/lipo", str(file), "-verify_arch", "arm64"],
                    [str(file), "--version"],
                    [
                        "/usr/bin/sandbox-exec",
                        "-f",
                        str(profile),
                        str(file),
                        "--version",
                    ],
                ],
            )


class ColdUvVersionTests(unittest.TestCase):
    """Published wheel metadata and upstream formatting are independent literals."""

    def test_actual_pinned_arm64_format_reports_its_exact_semantic_version(self):
        self.assertEqual(
            cold.validate_uv_version("uv 0.13.17 (d5cdcc6f2 2026-12-16 aarch64-apple-darwin)"),
            "uv 0.13.17",
        )

    def test_wrong_release_build_processor_or_extra_output_refuses(self):
        for output in (
            "uv 0.13.17",
            "uv 0.13.17 (aarch64-apple-darwin)",
            "uv 0.12.20 (d5cdcc6f2 2026-12-16 aarch64-apple-darwin)",
            "uv 0.13.17 (d5cdcc6f2 2026-12-16 x86_64-apple-darwin)",
            "uv 0.13.17 (d5cdcc6f1 2026-12-16 aarch64-apple-darwin)",
            "uv 0.13.17 (d5cdcc6f2 2026-12-15 aarch64-apple-darwin)",
            "uv 0.13.17+1 (d5cdcc6f2 2026-12-16 aarch64-apple-darwin)",
            "uv 0.13.17 (d5cdcc6f2 2026-12-16 aarch64-apple-darwin) extra",
            "uv 0.13.17 (d5cdcc6f2 2026-12-16 aarch64-apple-darwin)\nforeign",
        ):
            with self.subTest(output=output), self.assertRaises(RuntimeError):
                cold.validate_uv_version(output)


class ColdIdentityReceiptTests(unittest.TestCase):
    """Frozen APFS identities must survive Python JSON and JavaScript transport."""

    def observation_expression(self):
        tree = ast.parse(Path(cold.__file__).read_text())
        expressions = [
            value
            for node in ast.walk(tree)
            if isinstance(node, ast.Dict)
            for key, value in zip(node.keys, node.values)
            if isinstance(key, ast.Constant) and key.value == "observations"
        ]
        self.assertEqual(len(expressions), 1)
        return compile(ast.Expression(expressions[0]), "receipt-observations", "eval")

    def test_actual_apfs_inode_survives_json_as_exact_decimal_string(self):
        isolation = [
            {
                "device": 16777230,
                "inode": 1152921500312523020,
                "bytes": 118864,
                "native": False,
                "path": "/usr/bin/python3",
            }
        ]
        receipt = eval(self.observation_expression(), {"isolation": isolation})
        received = json.loads(json.dumps(receipt))
        self.assertEqual(received[0]["device"], "16777230")
        self.assertEqual(received[0]["inode"], "1152921500312523020")
        self.assertEqual(received[0]["bytes"], 118864)
        self.assertIs(received[0]["native"], False)
        self.assertEqual(received[0]["path"], "/usr/bin/python3")
        # Physical post-install comparisons retain their original Python ints.
        self.assertEqual(isolation[0]["inode"], 1152921500312523020)
        self.assertIs(type(isolation[0]["inode"]), int)
        self.assertEqual(isolation[0]["device"], 16777230)
        self.assertIs(type(isolation[0]["device"]), int)
        self.assertIsNot(receipt[0], isolation[0])

    def test_uint64_boundary_stays_exact_without_float_conversion(self):
        isolation = [{"device": 9007199254740993, "inode": 18446744073709551615}]
        receipt = json.loads(
            json.dumps(eval(self.observation_expression(), {"isolation": isolation}))
        )
        self.assertEqual(receipt, [{"device": "9007199254740993", "inode": "18446744073709551615"}])


if __name__ == "__main__":
    unittest.main()
