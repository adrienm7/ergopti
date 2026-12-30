# tools/build/macos/managed-ollama/tests/build_macos_managed_ollama_toolchain_mutation_test.py
"""The producer's own helpers around external tools: commands, SDK, compiler and CLI.

Every Apple and Go tool is a scripted answer.
"""

import contextlib
import io
import json
import os
import runpy
import shlex
import subprocess
import sys
import tarfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from build_macos_managed_ollama_mutation_support import (
    BUILDER,
    REAL_CONTRACT,
    ROOT,
    TOOL,
    ProducerCase,
    put,
    tar_of,
)

SHOW_SDK = ["xcrun", "--sdk", "macosx", "--show-sdk-path"]


class Commands(ProducerCase):
    def test_a_command_answers_its_trimmed_output_in_its_folder_and_environment(self):
        script = "import os; print('  ' + os.getcwd() + ' ' + os.environ['MARK'] + '  ')"
        out = BUILDER.run(
            [sys.executable, "-c", script], cwd=self.tmp, env={**os.environ, "MARK": "m"}
        )
        self.assertEqual(out, f"{os.path.realpath(self.tmp)} m")

    def test_a_failed_command_is_raised(self):
        with self.assertRaises(subprocess.CalledProcessError):
            BUILDER.run([sys.executable, "-c", "raise SystemExit(3)"])

    def test_an_archive_cannot_write_outside_its_destination(self):
        archive = tar_of(self.tmp / "a.tgz", {"../escaped": b"x"})
        with self.assertRaises(tarfile.OutsideDestinationError):
            BUILDER.extract_archive(archive, self.tmp / "inside")
        self.assertFalse((self.tmp / "escaped").exists())


class BuildDirectory(ProducerCase):
    def use(self, error=None):
        with BUILDER.native_build_directory(self.tmp) as work:
            self.work = work
            put(work, "source", "x")
            if error:
                raise error

    def test_sources_are_removed_unless_retirement_is_owed(self):
        self.use()
        self.assertEqual(self.work.parent, self.tmp)
        self.assertTrue(self.work.name.startswith("managed-ollama-"))
        self.assertFalse(self.work.exists())
        with self.assertRaises(KeyError):
            self.use(KeyError("k"))
        self.assertFalse(self.work.exists())
        with self.assertRaises(BUILDER.NativeGoRetirementDebt):
            self.use(BUILDER.NativeGoRetirementDebt("owed"))
        self.assertTrue((self.work / "source").is_file())


class Flushes(io.StringIO):
    count = 0

    def flush(self):
        self.count += 1


class Environment(ProducerCase):
    def setUp(self):
        super().setUp()
        self.sdk = self.tmp / "sdk dir"
        self.sdk.mkdir()
        self.clang = str(put(self.tmp, "bin/clang", ""))
        self.clangxx = str(put(self.tmp, "bin/clang++", ""))
        self.answers = {
            tuple(SHOW_SDK): str(self.sdk),
            ("xcrun", "--sdk", "macosx", "--find", "clang"): self.clang,
            ("xcrun", "--sdk", "macosx", "--find", "clang++"): self.clangxx,
            ("xcrun", "--sdk", "macosx", "--show-sdk-version"): "14.5",
        }
        self.asset = REAL_CONTRACT["assets"]["macos-arm64"]

    def env(self):
        self.printed = Flushes()
        with (
            mock.patch.object(BUILDER, "run", lambda argv: self.answers[tuple(argv)]),
            mock.patch.dict(os.environ, {"KEPT": "1"}),
            contextlib.redirect_stdout(self.printed),
        ):
            self.ambient = dict(os.environ)
            return BUILDER.native_build_env(self.contract, self.asset, "arm64", self.tmp)

    def test_every_compiler_invocation_is_bound_to_the_selected_sdk(self):
        env = self.env()
        sdk = str(self.sdk)
        expected = dict(
            self.ambient,
            GOTOOLCHAIN="local",
            GOOS="darwin",
            GOARCH="arm64",
            CGO_ENABLED="1",
            CGO_CFLAGS=self.contract["cgo_cflags"],
            CGO_CXXFLAGS=self.contract["cgo_cxxflags"],
            CGO_LDFLAGS=self.asset["cgo_ldflags"],
            CGO_CPPFLAGS="",
            SDKROOT=sdk,
            GOCACHE=str(self.tmp / "go-cache"),
            GOMODCACHE=str(self.tmp / "go-mod-cache"),
            GOTMPDIR=str(self.tmp / "go-tmp"),
        )
        self.assertEqual(shlex.split(env.pop("CC")), [self.clang, "-isysroot", sdk])
        self.assertEqual(shlex.split(env.pop("CXX")), [self.clangxx, "-isysroot", sdk])
        self.assertEqual(env, expected)
        record = {"cc": self.clang, "cxx": self.clangxx, "native_sdk": sdk, "sdk_version": "14.5"}
        self.assertEqual(self.printed.getvalue(), json.dumps(record) + "\n")
        self.assertGreater(self.printed.count, 0)

    def refused(self, reason):
        with self.assertRaisesRegex(ValueError, "^" + reason + "$"):
            self.env()

    def test_the_sdk_path_must_be_an_absolute_directory(self):
        self.answers[tuple(SHOW_SDK)] = "."
        self.refused("The selected native macOS SDK path is not absolute")
        self.answers[tuple(SHOW_SDK)] = self.clang
        self.refused("The selected native macOS SDK is not a directory")
        self.answers[tuple(SHOW_SDK)] = str(self.tmp / "absent")
        with self.assertRaises(FileNotFoundError):
            self.env()

    def test_each_compiler_must_be_an_existing_absolute_file(self):
        relative = os.path.relpath(self.clang)
        for name, value in (
            ("clang", str(self.tmp / "absent")),
            ("clang++", str(self.tmp / "absent")),
            ("clang", relative),
        ):
            with self.subTest(name=name, value=value):
                key = ("xcrun", "--sdk", "macosx", "--find", name)
                good, self.answers[key] = self.answers[key], value
                self.refused("The selected native macOS compilers are unavailable")
                self.answers[key] = good


class Compile(ProducerCase):
    def setUp(self):
        super().setUp()
        self.cli = put(self.tmp, "runtime/ollama", "official")
        self.output = self.tmp / "compiled-ollama"
        self.calls = []
        self.produce = lambda: self.output.write_bytes(b"fresh")
        self.archs = "arm64"

    def compile(self, architecture="arm64"):
        def run(argv, cwd=None, env=None):
            self.calls.append((argv, cwd, env))
            if argv[0] == "lipo":
                return self.archs
            self.produce()
            return ""

        contract = {"version": "9.1", "source_commit": "abc"}
        options = SimpleNamespace(go="/go")
        with mock.patch.object(BUILDER, "run", run):
            BUILDER.compile_native_cli(
                options, self.tmp / "src", self.tmp, self.cli, {"E": "1"}, contract, architecture
            )

    def refused(self, reason):
        with self.assertRaisesRegex(ValueError, "^" + reason + "$"):
            self.compile()
        self.assertEqual(self.cli.read_bytes(), b"official")

    def test_the_fresh_binary_replaces_the_official_one(self):
        self.compile()
        flags = (
            "-w -s -X=github.com/ollama/ollama/version.Version=9.1"
            " -X=github.com/ollama/ollama/internal/ergoptinativehttp.BuiltSourceCommit=abc"
            " -X=github.com/ollama/ollama/server.mode=release"
        )
        build = ["/go", "build", "-mod=readonly", "-modcacherw", "-trimpath", "-buildvcs=false"]
        build += ["-ldflags", flags, "-o", str(self.output), "."]
        self.assertEqual(
            self.calls,
            [
                (build, self.tmp / "src", {"E": "1"}),
                (["lipo", "-archs", str(self.output)], None, None),
            ],
        )
        self.assertEqual(self.cli.read_bytes(), b"fresh")
        self.assertFalse(self.output.exists())

    def test_an_intel_build_expects_an_intel_binary(self):
        self.archs = "x86_64"
        self.compile("amd64")
        self.assertEqual(self.cli.read_bytes(), b"fresh")

    def test_a_wrong_architecture_is_not_installed(self):
        self.archs = "x86_64"
        self.refused("The fresh native binary architecture changed")

    def test_an_owned_output_is_not_overwritten(self):
        self.output.write_bytes(b"other")
        self.refused("The native compiler output is already owned")
        self.assertEqual(self.calls, [])

    @unittest.skipIf(os.name == "nt", "creating a symbolic link needs a privilege on Windows")
    def test_a_linked_output_is_refused_before_and_after_the_compiler(self):
        self.output.symlink_to(self.tmp / "absent")
        self.refused("The native compiler output is already owned")
        self.output.unlink()
        target = put(self.tmp, "elsewhere", "linked")
        self.produce = lambda: self.output.symlink_to(target)
        self.refused("The native compiler output is not a regular file")

    def test_a_missing_or_empty_output_is_not_installed(self):
        for produce in (lambda: None, lambda: self.output.write_bytes(b"")):
            self.produce = produce
            self.refused("The native compiler output is not a regular file")


class CommandLine(unittest.TestCase):
    ARGUMENTS = ("--source", "/s", "--official-archive", "/o", "--output", "/out", "--go", "/go")

    def parse(self, arguments):
        seen = []
        out = io.StringIO()
        with (
            mock.patch.object(sys, "argv", ["b", *arguments]),
            mock.patch.object(
                BUILDER, "build", lambda options: seen.append(options) or "built.tgz"
            ),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(io.StringIO()),
        ):
            BUILDER.main()
        return seen[0], out.getvalue()

    def test_options_and_their_defaults(self):
        options, printed = self.parse(self.ARGUMENTS)
        self.assertEqual(printed, "built.tgz\n")
        self.assertEqual(
            vars(options),
            {
                "source": Path("/s"),
                "official_archive": Path("/o"),
                "output": Path("/out"),
                "repository": ROOT,
                "go": "/go",
                "signing_identity": "-",
            },
        )
        for index in range(0, len(self.ARGUMENTS), 2):
            with self.assertRaises(SystemExit):
                self.parse(self.ARGUMENTS[:index] + self.ARGUMENTS[index + 2 :])

    def test_help_explains_the_toolchain_and_signing(self):
        out = io.StringIO()
        with (
            mock.patch.object(sys, "argv", ["b", "--help"]),
            mock.patch.dict(os.environ, {"COLUMNS": "200"}),
            contextlib.redirect_stdout(out),
            self.assertRaises(SystemExit),
        ):
            BUILDER.main()
        text = " ".join(out.getvalue().split())
        self.assertIn("Absolute source-contract pinned native Go executable", text)
        self.assertIn("Existing release certificate; CI uses ad hoc signing", text)

    def test_script_runs_main(self):
        with (
            mock.patch.object(sys, "argv", ["b"]),
            mock.patch.object(sys, "path", list(sys.path)),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
