# tools/diagnostics/apple_shortcuts_probe/run_probe_main_mutation_test.py
"""The probe command's admission, record and exit status, and the SDK build's files."""

import contextlib
import hashlib
import io
import json
import os
import runpy
import signal
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import rel, repo_root  # noqa: E402  (the generated projection)

import run_probe as subject
from test_probe import SDKConstantTransportControls

SHA = "a" * 40
SCRIPT = Path(subject.__file__).resolve()
ROOT = repo_root(SCRIPT)
NAMES = (
    rel("tools", "diagnostics/macos/processes/macos_owned_process.py"),
    rel("tools", "diagnostics/apple_shortcuts_probe/run_probe.py"),
    rel("tools", "diagnostics/apple_shortcuts_probe/discover.js"),
    rel("tools", "diagnostics/apple_shortcuts_probe/sdk_constants.c"),
)


class Interrupted(BaseException):
    pass


class Command(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.base = Path(directory.name).resolve()
        for number in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, number, signal.getsignal(number))
        self.calls = []
        self.help = b"usage: shortcut-name-or-identifier"
        self.stale = set()
        self.tool_mode = stat.S_IFREG | 0o755
        self.build_error = None
        self.outcome = (0, b"raw")
        self.fields = ({"permission": "p", "reason": "none"}, False)
        self.retrieved = True

    def git(self, arguments, cwd):
        self.calls.append(("git", arguments, cwd))
        name = arguments[2].split(":", 1)[1]
        raw = (ROOT / name).read_bytes()
        return raw + b"x" if name in self.stale else raw

    def build(self, *arguments):
        self.calls.append(("build", arguments))
        if self.build_error:
            raise self.build_error
        leases = {
            name: (name, None, name + "-hash", 1)
            for name in ("compiler", "sdk_settings", "sdk_header", "source", "image")
        }
        return {"leases": leases, "compiler": Path("/c"), "sdk": Path("/s")}

    def capture(self, *arguments):
        self.calls.append(("capture", arguments))
        return self.help

    def discover(self, script, build, native, ownership, evidence, record):
        self.calls.append(("discover", script, dict(build["leases"]), native, ownership))
        evidence.append("operation")
        record["catalogue_retrieval_attempted"] = self.retrieved
        return self.outcome

    def main(self, sha=SHA, platform="darwin", version=(3, 13), output=None):
        output = self.base / "out" / "deep" if output is None else output
        argv = ["x", "--source-root", str(ROOT), "--source-sha", sha, "--output", str(output)]
        self.ownership = SimpleNamespace(
            OwnedProcessInterrupted=Interrupted, NativeProcessGroups=lambda: "native"
        )
        spec = SimpleNamespace(loader=SimpleNamespace(exec_module=self.executed))
        real_stat = os.stat

        def fake_stat(path, *arguments, **options):
            if path in ("/usr/bin/osascript", "/usr/bin/shortcuts"):
                self.calls.append(("tool", path))
                return SimpleNamespace(st_mode=self.tool_mode)
            return real_stat(path, *arguments, **options)

        printed = io.StringIO()
        with (
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(subject.sys, "platform", platform),
            mock.patch.object(subject.sys, "version_info", version),
            mock.patch.object(subject.subprocess, "check_output", self.git),
            mock.patch.object(
                subject.importlib.util, "spec_from_file_location", return_value=spec
            ) as located,
            mock.patch.object(
                subject.importlib.util, "module_from_spec", return_value=self.ownership
            ),
            mock.patch.object(subject, "build_sdk_constants", self.build),
            mock.patch.object(subject, "capture", self.capture),
            mock.patch.object(subject, "discover_with_native_preflight", self.discover),
            mock.patch.object(subject, "preflight_outcome", return_value=self.fields),
            mock.patch.object(subject.os, "stat", fake_stat),
            contextlib.redirect_stdout(printed),
        ):
            try:
                status = subject.main()
            finally:
                self.located = located
                self.printed = printed.getvalue()
        text = (output / "observation.json").read_text()
        self.assertTrue(text.endswith("}\n"))
        self.assertEqual(self.printed, text)
        self.record = json.loads(text)
        self.assertEqual(list(self.record), sorted(self.record))
        return status

    def executed(self, module):
        self.calls.append(("executed", module))

    def test_a_complete_observation(self):
        self.assertEqual(self.main(), 0)
        hashes = {n: hashlib.sha256((ROOT / n).read_bytes()).hexdigest() for n in NAMES}
        self.assertEqual(
            self.record,
            {
                "schema": 1,
                "contract": "macos-shortcuts-discovery-probe",
                "source_sha": SHA,
                "source_hashes": hashes,
                "discovery_observed": False,
                "invocation_qualified": False,
                "automation_cancellation_qualified": False,
                "native_catalogue_retrieval_bounded": False,
                "cli_identifier_help_observed": True,
                "physical_operations": ["operation"],
                "permission": "p",
                "permission_preflight": {"catalogue_retrieval_attempted": True},
                "catalogue_retrieval_attempted": True,
                "reason": "none",
                "sdk_constants_build": {
                    "compiler_path": "/c",
                    "sdk_path": "/s",
                    "compiler_sha256": "compiler-hash",
                    "sdk_settings_sha256": "sdk_settings-hash",
                    "sdk_header_sha256": "sdk_header-hash",
                    "source_sha256": "source-hash",
                    "image_sha256": "image-hash",
                    "owned_compile": True,
                },
            },
        )
        output = self.base / "out" / "deep"
        self.assertEqual(stat.S_IMODE(output.stat().st_mode), 0o700)

    def test_the_admitted_sources_tools_and_owner_drive_each_step(self):
        self.main()
        gits = [call for call in self.calls if call[0] == "git"]
        self.assertEqual(gits, [("git", ["git", "show", SHA + ":" + n], ROOT) for n in NAMES])
        self.assertEqual(
            self.located.call_args.args,
            (
                "native_shortcuts_owner",
                ROOT / rel("tools", "diagnostics/macos/processes/macos_owned_process.py"),
            ),
        )
        self.assertIn(("executed", self.ownership), self.calls)
        self.assertEqual(
            [c[1] for c in self.calls if c[0] == "tool"],
            ["/usr/bin/osascript", "/usr/bin/shortcuts"],
        )
        build = next(c for c in self.calls if c[0] == "build")[1]
        self.assertEqual(build[0:4], (ROOT, self.base / "out/deep", "native", self.ownership))
        self.assertEqual(build[5], SCRIPT.with_name("sdk_constants.c").read_bytes())
        help_call = next(c for c in self.calls if c[0] == "capture")[1]
        self.assertEqual(help_call[0], ["/usr/bin/shortcuts", "run", "--help"])
        self.assertEqual((help_call[1], help_call[2], help_call[4]),
                         ("native", self.ownership, "cli_help"))  # fmt: skip
        discovery = next(c for c in self.calls if c[0] == "discover")
        self.assertEqual(discovery[1], SCRIPT.with_name("discover.js"))
        self.assertEqual(discovery[2]["discovery"][0], SCRIPT.with_name("discover.js"))
        self.assertEqual(discovery[3:], ("native", self.ownership))

    def test_signals_raise_the_owned_interruption(self):
        self.main()
        for number in (signal.SIGTERM, signal.SIGINT):
            with self.assertRaises(Interrupted) as caught:
                signal.getsignal(number)(number, None)
            self.assertEqual(str(caught.exception), "probe_interrupted")

    def test_platform_and_source_identity_gates(self):
        for platform, version in (("linux", (3, 13)), ("darwin", (3, 12, 9))):
            with self.assertRaises(ValueError):
                self.main(platform=platform, version=version)
        for sha in ("a" * 39, "a" * 41, "g" * 40):
            with self.assertRaises(ValueError):
                self.main(sha=sha)
        self.assertEqual(self.calls, [])
        self.assertEqual(self.main(version=(3, 14)), 0)

    def test_a_drifted_source_or_existing_output_is_refused(self):
        for name in NAMES:
            self.stale = {name}
            with self.assertRaises(ValueError):
                self.main(output=self.base / "never")
            self.assertFalse((self.base / "never").exists())
        self.stale = set()
        (self.base / "out/deep").mkdir(parents=True)
        with self.assertRaises(FileExistsError):
            self.main()

    def test_a_drifted_lease_digest_is_refused(self):
        with mock.patch.object(subject, "lease_file", return_value=(None, None, "other", 0)):
            with self.assertRaises(ValueError):
                self.main(output=self.base / "never")
        self.assertFalse((self.base / "never").exists())

    def test_each_source_lease_is_checked_after_the_help(self):
        seen = []
        with mock.patch.object(subject, "require_lease", seen.append):
            self.main()
        self.assertEqual(sorted(str(lease[0].relative_to(ROOT)) for lease in seen), sorted(NAMES))
        self.assertEqual({lease[3] for lease in seen}, {1048576})

    def refused(self):
        self.assertEqual(self.main(), 1)
        self.assertEqual(self.record["reason"], "probe_refused")
        self.assertIs(self.record["discovery_observed"], False)
        self.assertEqual(self.record["permission"], "not_determined")
        self.assertIs(self.record["catalogue_retrieval_attempted"], False)

    def test_tools_must_be_executable_regular_files(self):
        for number, self.tool_mode in enumerate((stat.S_IFREG | 0o644, stat.S_IFDIR | 0o755)):
            with self.subTest(number=number):
                self.refused()
                (self.base / "out/deep/observation.json").unlink()
                (self.base / "out/deep").rmdir()

    def test_help_without_the_identifier_is_refused(self):
        self.help = b"usage"
        self.refused()
        self.assertIs(self.record["cli_identifier_help_observed"], False)

    def test_an_observed_refusal_names_its_cause(self):
        self.build_error = subject.ProbeObservationRefused("native_exit")
        self.refused()
        self.assertEqual(self.record["failure"], "native_exit")

    def test_a_source_changed_during_the_run_is_refused(self):
        for name in NAMES:
            with self.subTest(name=name):
                real = Path.read_bytes
                state = {"discovered": False}

                def read(path, real=real, name=name, state=state):
                    changed = state["discovered"] and str(path) == str(ROOT / name)
                    return real(path) + (b"x" if changed else b"")

                def discover(*arguments, state=state):
                    state["discovered"] = True
                    return Command.discover(self, *arguments)

                self.discover = discover
                with mock.patch.object(Path, "read_bytes", read):
                    status = self.main(output=self.base / name.replace("/", "-"))
                self.assertEqual(status, 1)
                self.assertEqual(self.record["reason"], "probe_refused")
                self.assertNotIn("failure", self.record)
                self.assertIs(self.record["catalogue_retrieval_attempted"], True)

    def test_a_declined_observation_exits_one(self):
        self.fields = ({"permission": "consent_required", "reason": "r"}, True)
        self.retrieved = False
        self.assertEqual(self.main(), 1)
        self.assertEqual(self.record["reason"], "r")
        self.assertIs(self.record["catalogue_retrieval_attempted"], False)


class Entry(unittest.TestCase):
    def test_a_refusal_before_the_record_prints_a_closed_verdict(self):
        printed = io.StringIO()
        with (
            mock.patch.object(
                sys, "argv", ["x", "--source-root", "/r", "--source-sha", SHA, "--output", "/o"]
            ),
            mock.patch.object(sys, "platform", "linux"),
            contextlib.redirect_stdout(printed),
            self.assertRaises(SystemExit) as leaving,
        ):
            runpy.run_path(subject.__file__, run_name="__main__")
        self.assertEqual(leaving.exception.code, 1)
        self.assertEqual(
            json.loads(printed.getvalue()),
            {
                "contract": "macos-shortcuts-discovery-probe",
                "discovery_observed": False,
                "invocation_qualified": False,
                "automation_cancellation_qualified": False,
                "reason": "probe_refused",
            },
        )

    def test_every_argument_is_required(self):
        for missing in ("--source-root", "--source-sha", "--output"):
            argv = ["x", "--source-root", "/r", "--source-sha", SHA, "--output", "/o"]
            index = argv.index(missing)
            del argv[index : index + 2]
            errors = io.StringIO()
            with mock.patch.object(sys, "argv", argv), contextlib.redirect_stderr(errors):
                with self.assertRaises(SystemExit):
                    subject.main()
            self.assertIn(missing, errors.getvalue())


class Build(unittest.TestCase):
    """The SDK build against the controlled compiler of the transport controls."""

    inventory = SDKConstantTransportControls.inventory

    def fixture(self):
        self.fx = SDKConstantTransportControls.fixture(self)
        return self.fx

    def build(self, ownership=None):
        ownership = ownership or SDKConstantTransportControls.ownership(self, self.fx)
        self.evidence = []
        return subject.build_sdk_constants(
            self.fx.root, self.fx.output, object(), ownership, self.evidence, self.fx.source_bytes
        )

    def test_private_read_only_outputs_and_exact_compiler_arguments(self):
        fx = self.fixture()
        before = set(os.listdir("/proc/self/fd"))
        built = self.build()
        self.assertEqual(set(os.listdir("/proc/self/fd")), before)
        folder = fx.output / "sdk-build"
        self.assertEqual(stat.S_IMODE(folder.stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE((folder / "sdk_constants.c").stat().st_mode), 0o400)
        self.assertEqual(stat.S_IMODE(built["image"].stat().st_mode), 0o500)
        self.assertEqual(
            [row["role"] for row in self.evidence], ["sdk_compiler", "sdk_path", "sdk_compile"]
        )
        self.assertEqual(
            fx.calls[2]["argv"],
            [str(fx.compiler), "-std=c11", "-Wall", "-Wextra", "-Werror", "-isysroot",
             str(fx.sdk), str(folder / "sdk_constants.c"), "-framework", "CoreServices",
             "-framework", "ApplicationServices", "-o", str(built["image"])],
        )  # fmt: skip
        for call in fx.calls:
            self.assertEqual(
                call["options"]["env"],
                {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"},
            )

    def test_a_non_executable_or_non_regular_image_is_refused(self):
        for make in (lambda image: image.chmod(0o600), lambda image: None):
            fx = self.fixture()
            ownership = SDKConstantTransportControls.ownership(self, fx)
            real = ownership.acquire_owned

            def acquire(arguments, native, register, make=make, real=real, **options):
                group = real(arguments, native, register, **options)
                if "-o" in arguments:
                    image = Path(arguments[arguments.index("-o") + 1])
                    if make(image) is None and stat.S_IMODE(image.stat().st_mode) == 0o700:
                        image.unlink()
                        image.mkdir()
                return group

            ownership.acquire_owned = acquire
            with self.assertRaises(ValueError):
                self.build(ownership)


if __name__ == "__main__":
    unittest.main()
