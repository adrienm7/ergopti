# tools/diagnostics/native_notification_constructors/notification_probe_mutation_test.py
"""The constructor probe's whole flow against recorded native owners."""

import sys
import contextlib
import io
import json
import os
import signal
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated projection)

import run_native as subject

SHA = "a" * 40
TOKEN = "ERGOPTI_NATIVE_HS_METADATA_TOKEN"
FIXTURE = rel("tools", "diagnostics/native_notification_constructors/fixture.lua")
REMOVED = (
    "__CFBundleIdentifier",
    "__CFBundlePath",
    "LUA_INIT",
    "LUA_PATH",
    "LUA_CPATH",
    "DYLD_INSERT_LIBRARIES",
    "DYLD_LIBRARY_PATH",
)


class Interrupted(Exception):
    pass


class Capability:
    def __init__(self, name, returncode=0):
        self.name, self.reaped = name, False
        self.process = SimpleNamespace(pid=77, returncode=returncode)
        self.waits = []

    def receipt(self):
        return {"name": self.name}

    def wait_for_exit(self, timeout):
        self.waits.append(timeout)


class Probe(unittest.TestCase):
    """Run main() with an inventory and ownership that only record."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.base = Path(directory.name).resolve()
        self.root = self.base / "source"
        (self.root / FIXTURE).parent.mkdir(parents=True)
        (self.root / FIXTURE).write_text("input = __INPUT_JSON__\n")
        self.output = self.base / "out"
        self.events = []
        self.runtime = Capability("runtime")
        self.preference = [(b"v", b"", 0), (b"v", b"", 0)]
        self.bundles = []
        self.sources = []
        self.faults = {}
        self.payload = 5
        self.width = 1
        self.settle = True
        for number in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, number, signal.getsignal(number))

    def fault(self, name):
        if name in self.faults:
            raise self.faults[name]

    def acquire(self, arguments, native, register, **options):
        capability = self.runtime
        if arguments[0] in ("/usr/bin/ditto", "/usr/bin/defaults"):
            capability = Capability(arguments[0])
        self.events.append(("acquire", arguments, options))
        register(capability)
        return capability

    def owned_tool(self, arguments, native, ownership, accepted=(0,)):
        self.events.append(("tool", arguments, accepted))
        ownership.acquire_owned(arguments, native, lambda capability: None)
        if arguments[0] != "/usr/bin/defaults":
            return b"", b"", 0
        self.fault("preference%d" % (3 - len(self.preference)))
        return self.preference.pop(0)

    def inventory(self):
        def verify_bundle(app, archive, native, ownership):
            self.events.append(("bundle", app, archive))
            return self.bundles.pop(0) if self.bundles else ("/app/bin", "org.domain")

        def source_hashes(root, sha, paths):
            self.events.append(("sources", root, sha, paths))
            return self.sources.pop(0) if self.sources else {"a": "1"}

        def trusted_asset(output, *, metadata_token):
            self.events.append(("trusted", output, metadata_token))
            return {"size": 5, "digest": "d", "browser_download_url": "https://x.invalid/a"}

        @contextlib.contextmanager
        def bootstrap_response(phase, request, *, timeout):
            self.events.append(("download", phase, request, timeout))
            yield io.BytesIO(b"x" * self.payload)

        def await_packet(path, group):
            self.events.append(("await", path, group))
            self.fault("await")

        def settle_registered(owners):
            if self.settle is not True and not self.events[-1] == "refused":
                self.events.append("refused")
                raise RuntimeError("refused")
            for capability in owners:
                capability.reaped = True

        return SimpleNamespace(
            ASSET="Asset.zip",
            validate_metadata_token=lambda token: token,
            source_hashes=source_hashes,
            trusted_asset=trusted_asset,
            bootstrap_response=bootstrap_response,
            verify_archive=lambda archive, asset: self.events.append(("zip", archive)),
            owned_tool=self.owned_tool,
            verify_bundle=verify_bundle,
            lua_string=lambda text: "<<" + text,
            await_packet=await_packet,
            read_packet=lambda path: {"read": str(path)},
            settle_registered=settle_registered,
        )

    def ownership(self):
        return SimpleNamespace(
            OwnedProcessInterrupted=Interrupted,
            NativeProcessGroups=lambda: "native",
            acquire_owned=self.acquire,
        )

    def main(self, *extra, sha=SHA, token="tok", version=(3, 13), platform="darwin"):
        if not extra:
            extra = ("--app", "/x.app", "--archive", "/x.zip")
        arguments = ["--source-root", str(self.root), "--source-sha", sha]
        arguments += ["--output", str(self.output), *extra]
        graphics = SimpleNamespace(
            CGMainDisplayID=mock.Mock(return_value=7),
            CGDisplayPixelsWide=mock.Mock(side_effect=lambda display: self.width),
        )
        self.graphics = graphics
        modules = {"ownership": self.ownership(), "inventory": self.inventory()}
        loaded = []

        def pinned(path, kind):
            loaded.append((path, kind))
            return modules[kind]

        self.loaded = loaded
        self.validate = mock.Mock(side_effect=lambda *a: self.fault("validate"))
        self.member = mock.Mock(return_value="/app/notify.lua")
        printed = io.StringIO()
        environment = {name: "x" for name in REMOVED} | {"KEPT": "y"}
        if token is not None:
            environment[TOKEN] = token
        with (
            mock.patch.object(subject.sys, "platform", platform),
            mock.patch.object(subject.sys, "version_info", version),
            mock.patch.object(subject, "pinned_module", pinned),
            mock.patch.object(subject, "validate", self.validate),
            mock.patch.object(subject, "notify_source_member", self.member),
            mock.patch.object(subject.ctypes, "CDLL", return_value=graphics) as self.cdll,
            mock.patch.object(subject.time, "sleep"),
            mock.patch.dict(os.environ, environment),
            contextlib.redirect_stdout(printed),
        ):
            try:
                return subject.main(arguments)
            finally:
                self.printed = printed.getvalue()
                self.assertNotIn(TOKEN, os.environ)

    def refuses(self, reason, *extra, **options):
        with self.assertRaises(ValueError) as caught:
            self.main(*extra, **options)
        self.assertEqual(str(caught.exception), reason)

    def saved(self, name):
        text = (self.output / name).read_text()
        self.assertTrue(text.endswith("}\n"), name)
        return json.loads(text)

    def of(self, kind):
        return [event for event in self.events if event[0] == kind]


class Success(Probe):
    def test_publishes_the_summary_and_retires_every_process(self):
        self.assertEqual(self.main(), 0)
        summary = {
            "schema": 1,
            "native_pass": True,
            "source_sha": SHA,
            "contract": "macos-native-application-notification-constructors",
            "passed": 9,
            "failed": 0,
            "skipped": 0,
            "notification_delivery": False,
            "callback_invocation": False,
            "native_process_retired": True,
        }
        self.assertEqual(self.saved("summary.json"), summary)
        self.assertEqual(json.loads(self.printed), summary)
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o700)
        self.assertEqual(
            self.saved("physical-group.json"),
            {
                "source_sha": SHA,
                "capabilities": [
                    {"name": "/usr/bin/defaults"},
                    {"name": "runtime"},
                    {"name": "/usr/bin/defaults"},
                ],
                "closed": True,
            },
        )
        self.assertFalse((self.output / "failure.json").exists())

    def test_launches_the_verified_runtime_with_a_clean_environment(self):
        self.main()
        launch = [e for e in self.of("acquire") if e[1][0] == "/app/bin"]
        startup = self.output / "init.lua"
        self.assertEqual(
            launch[0][1],
            ["/app/bin", "-MJConfigFile", str(startup), "-SUEnableAutomaticChecks", "NO",
             "-SUHasLaunchedBefore", "YES"],
        )  # fmt: skip
        options = launch[0][2]
        self.assertEqual(options["env"]["KEPT"], "y")
        self.assertEqual([name for name in REMOVED if name in options["env"]], [])
        self.assertEqual((options["stdout"], options["stderr"]), (-3, -3))
        value = json.loads(startup.read_text().split("<<")[1])
        self.assertEqual(len(value.pop("nonce")), 32)
        self.assertEqual(
            value,
            {
                "source_root": str(self.root),
                "source_sha": SHA,
                "source_hashes": {"a": "1"},
                "receipt": str(self.output / "receipt.json"),
                "native_notify_source": "/app/notify.lua",
            },
        )
        self.assertEqual(self.member.call_args.args, (Path("/x.app"), Path("/x.zip")))
        self.assertEqual(self.of("await")[0][1], self.output / "receipt.json")
        packet = self.validate.call_args.args
        self.assertEqual(packet[0], {"read": str(self.output / "receipt.json")})
        self.assertEqual((packet[1], packet[3], packet[4]), (SHA, 77, {"a": "1"}))
        self.assertEqual(self.runtime.waits, [5])

    def test_reads_the_preference_before_and_after_through_verified_modules(self):
        self.main()
        self.assertEqual(
            self.loaded,
            [
                (self.root / subject.PINS[4], "ownership"),
                (self.root / subject.PINS[5], "inventory"),
            ],
        )
        command = ["/usr/bin/defaults", "read", "org.domain", "MJConfigFile"]
        self.assertEqual(self.of("tool"), [("tool", command, (0, 1))] * 2)
        self.assertEqual(self.of("trusted"), [("trusted", self.output, "tok")])
        self.assertEqual(self.of("sources"), [("sources", self.root, SHA, subject.PINS)] * 4)
        self.assertEqual(len(self.of("zip")), 2)
        self.assertEqual(len(self.of("bundle")), 3)
        self.assertEqual(self.graphics.CGDisplayPixelsWide.call_args.args, (7,))
        self.cdll.assert_called_once_with(
            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
        )

    def test_restores_the_signal_handlers(self):
        def handler(_number, _frame):
            return None

        for number in (signal.SIGTERM, signal.SIGINT):
            signal.signal(number, handler)
        self.main()
        for number in (signal.SIGTERM, signal.SIGINT):
            self.assertIs(signal.getsignal(number), handler)

    def test_an_interrupt_during_the_wait_is_a_closed_failure(self):
        def await_interrupt(path, group):
            signal.getsignal(self.number)(self.number, None)

        for self.number in (signal.SIGTERM, signal.SIGINT):
            self.output = self.base / str(int(self.number))
            self.preference = [(b"v", b"", 0), (b"v", b"", 0)]
            inventory = self.inventory
            with mock.patch.object(
                self,
                "inventory",
                lambda: SimpleNamespace(**(vars(inventory()) | {"await_packet": await_interrupt})),
            ):
                self.refuses("native_probe_failed")
            self.assertEqual(self.saved("failure.json")["reason"], "native_probe_failed")

    def test_download_extracts_the_exact_archive(self):
        self.main("--download")
        archive = self.output / "Asset.zip"
        self.assertEqual(archive.read_bytes(), b"xxxxx")
        self.assertEqual(
            self.of("download"), [("download", "archive_download", "https://x.invalid/a", 30)]
        )
        ditto = ["/usr/bin/ditto", "-x", "-k", str(archive), str(self.output / "official")]
        self.assertEqual(self.of("tool")[0], ("tool", ditto, (0,)))
        self.assertEqual(self.of("bundle")[0][1], self.output / "official/Hammerspoon.app")
        self.assertEqual(len(self.of("zip")), 3)


class Refusals(Probe):
    def test_platform_and_identity_gates_allocate_nothing(self):
        for platform, version in (("linux", (3, 13)), ("darwin", (3, 12, 9))):
            self.assertEqual(self.main(platform=platform, version=version), 77)
            self.assertEqual(self.loaded, [])
            self.assertFalse(self.output.exists())
        for sha in ("a" * 39, "a" * 41, "g" * 40):
            self.refuses("source_sha_refused", sha=sha)
            self.assertFalse(self.output.exists())

    def test_a_missing_source_root_creates_no_output(self):
        self.root = self.base / "absent"
        with self.assertRaises(FileNotFoundError):
            self.main()
        self.assertFalse(self.output.exists())

    def test_a_newer_python_is_admitted(self):
        self.assertEqual(self.main(version=(3, 14)), 0)

    def test_every_argument_is_required(self):
        for missing in ("--source-root", "--source-sha", "--output"):
            arguments = ["--source-root", "/r", "--source-sha", SHA, "--output", "/o"]
            index = arguments.index(missing)
            del arguments[index : index + 2]
            errors = io.StringIO()
            with contextlib.redirect_stderr(errors), self.assertRaises(SystemExit):
                subject.main(arguments)
            self.assertIn(missing, errors.getvalue())

    def failure(self, reason, *extra):
        self.refuses(reason, *extra)
        self.assertEqual(
            self.saved("failure.json"),
            {
                "schema": 1,
                "source_sha": SHA,
                "native_pass": False,
                "reason": reason,
                "native_processes_retired": True,
            },
        )
        self.assertFalse((self.output / "summary.json").exists())

    def test_bootstrap_argument_combinations(self):
        for number, extra in enumerate(
            (
                ("--download", "--app", "/x"),
                ("--download", "--archive", "/x"),
                ("--app", "/x"),
                ("--archive", "/x"),
            )
        ):
            self.output = self.base / str(number)
            self.failure("bootstrap_arguments_refused", *extra)

    def test_a_short_or_long_download_is_refused(self):
        for self.payload in (4, 6):
            self.output = self.base / str(self.payload)
            self.failure("archive_size_refused", "--download")

    def test_no_window_server(self):
        self.width = 0
        self.failure("window_server_unavailable")

    def test_a_changed_route_or_source_is_refused(self):
        self.bundles = [("/app/bin", "org.domain"), ("/other", "org.domain")]
        self.failure("native_route_changed")
        for number, position, reason in (
            (1, 1, "source_prelaunch_drift"),
            (2, 2, "source_postrun_drift"),
            (3, 3, "source_final_drift"),
        ):
            self.output = self.base / str(number)
            self.preference = [(b"v", b"", 0), (b"v", b"", 0)]
            self.bundles = []
            self.sources = [{"a": "1"}] * position + [{"a": "2"}]
            self.failure(reason)

    def test_error_names_stay_closed(self):
        for number, error in enumerate((ValueError("Private /p"), RuntimeError("secret"))):
            self.output = self.base / str(number)
            self.preference = [(b"v", b"", 0), (b"v", b"", 0)]
            self.faults = {"validate": error}
            self.refuses("native_probe_failed")
            self.assertEqual(self.saved("failure.json")["reason"], "native_probe_failed")
        self.output = self.base / "value"
        self.preference = [(b"v", b"", 0), (b"v", b"", 0)]
        self.faults = {"await": ValueError("native_receipt_timeout")}
        self.failure("native_receipt_timeout")

    def test_a_changed_persistent_value_fails_the_probe(self):
        for number, after in enumerate(((b"w", b"", 0), (b"v", b"", 1))):
            self.output = self.base / str(number)
            self.preference = [(b"v", b"", 0), after]
            self.failure("persistent_configuration_changed")

    def test_a_failing_second_read_keeps_custody(self):
        for number, (error, reason) in enumerate(
            (
                (ValueError("native_tool_refused"), "native_tool_refused"),
                (RuntimeError("private"), None),
            )
        ):
            self.output = self.base / str(number)
            self.preference = [(b"v", b"", 0), (b"v", b"", 0)]
            self.faults = {"preference2": error}
            if reason:
                self.failure(reason)
            else:
                self.refuses("native_probe_failed")
            self.assertEqual(len(self.saved("physical-group.json")["capabilities"]), 3)

    def test_a_failing_first_read_skips_the_later_checks(self):
        self.faults = {"preference1": ValueError("native_tool_refused")}
        self.failure("native_tool_refused")
        self.assertEqual(len(self.of("tool")), 1)
        self.assertEqual(len(self.of("sources")), 1)

    def test_a_refused_retirement_overrides_success(self):
        self.settle = False
        self.refuses("native_retirement_refused")
        self.assertEqual(self.saved("failure.json")["reason"], "native_retirement_refused")

    def test_a_refused_retirement_of_the_second_read(self):
        real = subject.retire_registered

        def retire(inventory, owners, output):
            done = real(inventory, owners, output)
            self.retirements += 1
            return done and self.retirements != 2

        self.retirements = 0
        with mock.patch.object(subject, "retire_registered", retire):
            self.failure("native_retirement_refused")

    def test_a_failing_final_source_read_is_named(self):
        for number, (error, reason) in enumerate(
            ((ValueError("source_worktree_drift"), "source_worktree_drift"), (OSError(), None))
        ):
            self.output = self.base / str(number)
            self.preference = [(b"v", b"", 0), (b"v", b"", 0)]
            reads = []

            class Sources(list):
                def pop(inner, index=0):
                    reads.append(index)
                    if len(reads) == 4:
                        raise error
                    return {"a": "1"}

                def __bool__(inner):
                    return True

            self.sources = Sources()
            if reason:
                self.failure(reason)
            else:
                self.refuses("native_probe_failed")

    def test_the_runtime_must_exit_cleanly(self):
        self.runtime.process.returncode = 1
        self.refuses("native_runtime_status_refused")


if __name__ == "__main__":
    unittest.main()
