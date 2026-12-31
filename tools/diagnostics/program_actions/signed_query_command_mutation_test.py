# tools/diagnostics/program_actions/signed_query_command_mutation_test.py
"""Build provenance, the pinned input census and the observer command."""

import contextlib
import hashlib
import io
import json
import runpy
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated projection)

import run_signed_query_probe as subject

SHA = "a" * 40
ID = "11111111-1111-1111-1111-111111111111"
LAUNCHER = rel("ergoptia.macos", "launcher", "")
FIXED = (
    rel("tools", "diagnostics/program_actions/run_signed_query_probe.py"),
    rel("tools", "diagnostics/program_actions/permission_observation.py"),
    rel("tools", "diagnostics/program_actions/test_permission_observation.py"),
    rel("tools", "diagnostics/macos/processes/macos_owned_process.py"),
    rel("ergoptia.macos", "shortcuts/adapters/apple_shortcuts_native.lua"),
    rel("ergoptia.macos", "shortcuts/adapters/apple_shortcuts.lua"),
)
NATIVE = LAUNCHER + "Sources/Main.swift"


class Refusing(unittest.TestCase):
    def refuses(self, reason, function, *arguments):
        with self.assertRaises(subject.Refused) as caught:
            function(*arguments)
        self.assertEqual(str(caught.exception), reason)


class Provenance(Refusing):
    def receipt(self, **changes):
        value = {
            "schema": 1,
            "contract": "signed-native-query-build",
            "source_sha": SHA,
            "source_hashes": {"a": "b"},
            "helper_sha256": "h",
            "ci_run_id": "17",
            "ci_run_attempt": "2",
        }
        value.update(changes)
        return value

    def verify(self, value, run="17", attempt="2"):
        raw = value if type(value) is bytes else json.dumps(value).encode()
        return subject.verify_build_receipt(raw, SHA, {"a": "b"}, "h", run, attempt)

    def test_each_clause(self):
        self.assertEqual(self.verify(self.receipt()), self.receipt())
        reason = "build_provenance_refused"
        for raw in (b"{", b"\xff", [1]):
            self.refuses(reason, self.verify, raw)
        for changes in (
            {"schema": True},
            {"schema": 1.0},
            {"schema": 2},
            {"contract": "x"},
            {"source_sha": "b" * 40},
            {"source_hashes": {}},
            {"helper_sha256": "x"},
            {"ci_run_id": "18"},
            {"ci_run_attempt": "3"},
            {"extra": 1},
        ):
            self.refuses(reason, self.verify, self.receipt(**changes))
        for bad in (None, 17, "0", "017", ""):
            self.refuses(reason, self.verify, self.receipt(ci_run_id=bad), bad)
            self.refuses(reason, self.verify, self.receipt(ci_run_attempt=bad), "17", bad)

    def test_the_census_covers_every_tracked_package_input(self):
        tracked = [
            NATIVE,
            LAUNCHER + "Sources/a.c",
            LAUNCHER + "Sources/a.h",
            LAUNCHER + "Package.swift",
            LAUNCHER + "Package.resolved",
            LAUNCHER + "README.md",
            LAUNCHER + "a.plist",
        ]
        with mock.patch.object(
            subject.subprocess, "check_output", return_value="\n".join(tracked).encode()
        ) as git:
            paths = subject.source_paths(Path("/r"), SHA)
        self.assertEqual(paths, sorted([*tracked[:5], *FIXED]))
        git.assert_called_once_with(
            ["git", "ls-tree", "-r", "--name-only", SHA, "--", LAUNCHER], cwd=Path("/r")
        )
        with mock.patch.object(subject.subprocess, "check_output", return_value=b""):
            self.refuses("source_refused", subject.source_paths, Path("/r"), SHA)


class Backend:
    """Records what the command asks of a signed query."""

    def __init__(self, test, helper, ownership, native):
        self.test, self.group = test, None
        self.receipts = ["receipt"]
        self.built = (helper, ownership, native)
        self.cancels = 0
        test.backends.append(self)

    def cancel(self):
        self.cancels += 1

    def observe(self, nonce):
        self.test.calls.append(("observe", nonce))
        self.test.hook("observe", self)
        return {"meta": 1}

    def query(self, operation, nonce, identifier=None, cancel_held=False):
        self.test.calls.append(("query", operation, nonce, identifier, cancel_held))
        self.test.hook(operation, self)
        if cancel_held:
            return None
        rows = self.test.rows if operation == "discover" else self.test.chosen
        return {"rows": rows, "truncated": True}


class Command(Refusing):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        for relative in (NATIVE, *FIXED):
            path = self.root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(relative.encode())
        self.app = self.root / "A.app"
        self.helper = self.app / "Contents/MacOS/ErgoptiAutomationQuery"
        self.helper.parent.mkdir(parents=True)
        self.helper.write_bytes(b"helper")
        self.helper.chmod(0o700)
        self.build = self.root / "build.json"
        self.output = self.root / "out" / "deep"
        for number in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, number, signal.getsignal(number))
        self.calls, self.backends = [], []
        self.hooks = {}
        self.rows = [{"id": ID}]
        self.chosen = [{"id": ID}]
        self.head = SHA
        self.verified = 0
        self.drift = None
        self.environment = {"GITHUB_SHA": SHA, "GITHUB_RUN_ID": "1", "GITHUB_RUN_ATTEMPT": "2"}
        self.receipt()

    def receipt(self, padding=0):
        value = {
            "schema": 1,
            "contract": "signed-native-query-build",
            "source_sha": SHA,
            "source_hashes": self.hashes(),
            "helper_sha256": hashlib.sha256(b"helper").hexdigest(),
            "ci_run_id": "1",
            "ci_run_attempt": "2",
        }
        self.raw = json.dumps(value).encode()
        self.raw += b" " * max(0, padding - len(self.raw))
        self.build.write_bytes(self.raw)
        resource = self.app / "Contents/Resources/automation-query-build.json"
        resource.parent.mkdir(parents=True, exist_ok=True)
        resource.write_bytes(self.raw)

    def hashes(self):
        return {r: hashlib.sha256(r.encode()).hexdigest() for r in (NATIVE, *FIXED)}

    def hook(self, stage, backend):
        if stage in self.hooks:
            self.hooks[stage](backend)

    def git(self, arguments, cwd):
        self.assertEqual(cwd, self.root)
        if arguments[1] == "rev-parse":
            self.assertEqual(arguments, ["git", "rev-parse", "HEAD"])
            return (self.head + "\n").encode()
        if arguments[1] == "ls-tree":
            return NATIVE.encode()
        self.assertEqual(arguments[:2], ["git", "show"])
        sha, relative = arguments[2].split(":", 1)
        self.assertEqual(sha, SHA)
        return relative.encode() + (b"x" if relative == self.drift else b"")

    def codesign(self, arguments, **options):
        self.calls.append(("codesign", arguments, options))
        self.hook("codesign", None)
        return SimpleNamespace(returncode=self.verified)

    def main(self, *extra, sha=SHA, platform="darwin", version=(3, 13)):
        argv = ["x", "--source-root", str(self.root), "--source-sha", sha, "--app", str(self.app)]
        argv += ["--output", str(self.output), "--build-receipt", str(self.build), *extra]
        ownership = SimpleNamespace(NativeProcessGroups=lambda: "native")
        self.ownership = ownership
        spec = SimpleNamespace(loader=SimpleNamespace(exec_module=lambda module: None))
        printed = io.StringIO()

        def query(helper, owner, native):
            return Backend(self, helper, owner, native)

        with (
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(subject.sys, "platform", platform),
            mock.patch.object(subject.sys, "version_info", version),
            mock.patch.dict(subject.os.environ, self.environment),
            mock.patch.object(subject.subprocess, "check_output", self.git),
            mock.patch.object(subject.subprocess, "run", self.codesign),
            mock.patch.object(
                subject.importlib.util, "spec_from_file_location", return_value=spec
            ) as located,
            mock.patch.object(subject.importlib.util, "module_from_spec", return_value=ownership),
            mock.patch.object(subject, "load_permission_query", return_value=query) as loaded,
            mock.patch.object(subject, "SignedQuery", query),
            contextlib.redirect_stdout(printed),
        ):
            try:
                status = subject.main()
            finally:
                self.loaded, self.located = loaded, located
        text = (self.output / "observation.json").read_text()
        self.assertEqual(text, printed.getvalue())
        self.result = json.loads(text)
        self.assertEqual(list(self.result), sorted(self.result))
        return status

    def test_a_full_observation_is_partial_and_exits_two(self):
        self.assertEqual(self.main("--fixture-id", ID), 2)
        self.assertEqual(
            self.result,
            {
                "schema": 1,
                "contract": "signed-native-shortcut-query",
                "source_sha": SHA,
                "source_hashes": self.hashes(),
                "result": "PARTIAL",
                "reason": "service_retirement_unqualified",
                "native_query_observed": True,
                "chosen_id_revalidated": True,
                "service_invocation_available": False,
                "automation_retirement_qualified": False,
                "native_catalogue_internal_allocation_bounded": False,
                "local_retired": True,
                "operations": ["receipt"],
                "helper_sha256": hashlib.sha256(b"helper").hexdigest(),
                "build_receipt_sha256": hashlib.sha256(self.raw).hexdigest(),
                "ci_build_provenance_observed": True,
                "app_signature_verified": True,
                "observed_choices": 1,
                "truncated": True,
                "sdk_permission_observation": {
                    "metadata": {"meta": 1},
                    "local_retired": True,
                    "operations": ["receipt"],
                },
            },
        )
        self.assertEqual(
            self.calls[1:],
            [
                ("observe", 3),
                ("query", "discover", 1, None, False),
                ("query", "revalidate", 2, ID, False),
            ],
        )
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o700)

    def test_the_signature_and_owner_are_checked_from_the_pinned_tree(self):
        self.main()
        self.assertEqual(
            self.calls[0],
            (
                "codesign",
                ["/usr/bin/codesign", "--verify", "--strict", "--all-architectures", "--deep",
                 str(self.app)],
                {"capture_output": True, "timeout": 10},
            ),
        )  # fmt: skip
        self.assertEqual(
            self.located.call_args.args,
            (
                "signed_query_native_owner",
                self.root / rel("tools", "diagnostics/macos/processes/macos_owned_process.py"),
            ),
        )
        self.assertEqual(self.loaded.call_args.args, (self.root, SHA, self.hashes()))
        for backend in self.backends:
            self.assertEqual(backend.built, (self.helper, self.ownership, "native"))
        self.assertIs(self.result["chosen_id_revalidated"], False)

    def test_a_held_cancellation_skips_the_diagnostic(self):
        self.assertEqual(self.main("--cancel-held"), 2)
        self.loaded.assert_not_called()
        self.assertEqual(self.calls[1:], [("query", "discover", 1, None, True)])
        self.assertIs(self.result["local_cancellation_observed"], True)
        self.assertIs(self.result["native_query_observed"], False)

    def test_platform_identity_and_fixture_gates_write_nothing(self):
        for options in ({"platform": "linux"}, {"version": (3, 12, 9)}):
            self.refuses("native_unavailable", lambda options=options: self.main(**options))
        for sha in ("a" * 39, "a" * 41, "g" * 40):
            self.refuses("source_refused", lambda sha=sha: self.main(sha=sha))
        for fixture in (ID + "0", "private"):
            self.refuses("fixture_refused", self.main, "--fixture-id", fixture)
        for head, environment in (("b" * 40, SHA), (SHA, "b" * 40)):
            self.head, self.environment["GITHUB_SHA"] = head, environment
            self.refuses("source_refused", self.main)
        self.head, self.environment["GITHUB_SHA"] = SHA, SHA
        self.drift = NATIVE
        self.refuses("source_refused", self.main)
        self.assertFalse(self.output.exists())
        self.assertEqual(self.calls, [])

    def test_a_newer_python_is_admitted_and_output_is_never_reused(self):
        self.assertEqual(self.main(version=(3, 14)), 2)
        with self.assertRaises(FileExistsError):
            self.main()

    def refused(self, reason, *extra):
        self.assertEqual(self.main(*extra), 1)
        self.assertEqual((self.result["result"], self.result["reason"]), ("REFUSED", reason))

    def test_a_refused_or_replaced_signature(self):
        self.verified = 1
        self.refused("signature_refused")
        self.assertEqual(self.backends, [])
        self.assertIs(self.result["local_retired"], False)
        self.assertNotIn("operations", self.result)

    def test_a_helper_replaced_while_verified(self):
        self.hooks["codesign"] = lambda backend: self.helper.write_bytes(b"replaced")
        self.refused("signature_refused")

    def test_the_build_receipt_is_bounded_and_sealed(self):
        self.receipt(padding=65536)
        self.assertEqual(self.main(), 2)
        self.output = self.root / "over"
        self.receipt(padding=65537)
        self.refused("build_provenance_refused")
        self.output = self.root / "unsealed"
        self.receipt()
        (self.app / "Contents/Resources/automation-query-build.json").write_bytes(b"{}")
        self.refused("build_provenance_refused")

    def test_interruption_and_replacement_refuse_each_stage(self):
        def interrupt(backend):
            signal.getsignal(signal.SIGTERM)(signal.SIGTERM, None)

        def replace(backend):
            self.helper.write_bytes(b"replaced")

        number = 0
        for stage, hook, reason in (
            ("codesign", interrupt, "interrupted"),
            ("observe", interrupt, "interrupted"),
            ("observe", replace, "identity_refused"),
            ("discover", interrupt, "interrupted"),
            ("discover", replace, "identity_refused"),
        ):
            number += 1
            self.output = self.root / str(number)
            self.helper.write_bytes(b"helper")
            self.hooks = {stage: hook}
            with self.subTest(stage=stage, reason=reason):
                self.refused(reason)

    def test_an_interrupt_cancels_the_running_query(self):
        for number in (signal.SIGTERM, signal.SIGINT):
            self.output = self.root / str(int(number))
            self.hooks = {
                "discover": lambda backend, number=number: signal.getsignal(number)(number, None)
            }
            self.refused("interrupted")
            self.assertEqual(self.backends[-1].cancels, 2)

    def test_the_handlers_are_restored(self):
        def handler(_number, _frame):
            return None

        for number in (signal.SIGTERM, signal.SIGINT):
            signal.signal(number, handler)
        self.main()
        for number in (signal.SIGTERM, signal.SIGINT):
            self.assertIs(signal.getsignal(number), handler)

    def test_a_retained_owner_at_discovery_is_reported(self):
        def retain(backend):
            backend.group = SimpleNamespace(receipt=lambda: {"pgid": 4})

        self.hooks["observe"] = retain
        self.refused("identity_refused")
        self.assertIs(self.result["local_retired"], False)
        self.assertEqual(self.result["pending_outer_owner"], {"pgid": 4})
        self.assertIs(self.result["inner_custody_unknown"], True)

    def test_a_missing_or_ambiguous_fixture_row(self):
        for number, rows in enumerate(([], [{"id": ID}, {"id": ID}])):
            self.output = self.root / str(number)
            self.rows = rows
            self.refused("safe_fixture_missing", "--fixture-id", ID)
        self.output = self.root / "stale"
        self.rows, self.chosen = [{"id": ID}], [{"id": ID, "name": "other"}]
        self.refused("stale_discovery", "--fixture-id", ID)

    def test_private_errors_and_changed_sources(self):
        def private(backend):
            raise OSError("private")

        self.hooks["discover"] = private
        self.refused("native_refused")
        self.output = self.root / "changed"
        self.hooks = {"discover": lambda backend: (self.root / NATIVE).write_bytes(b"new")}
        self.refused("source_changed")

    def test_a_source_changed_during_the_diagnostic_stops_the_business_query(self):
        self.hooks["observe"] = lambda backend: (self.root / NATIVE).write_bytes(b"new")
        self.refused("source_changed")
        self.assertNotIn("query", [call[0] for call in self.calls])


class Entry(unittest.TestCase):
    def test_a_refusal_prints_one_closed_verdict(self):
        argv = ["x", "--source-root", "/r", "--source-sha", SHA, "--app", "/a"]
        argv += ["--output", "/o", "--build-receipt", "/b"]
        printed = io.StringIO()
        with (
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(sys, "platform", "linux"),
            contextlib.redirect_stdout(printed),
            self.assertRaises(SystemExit) as leaving,
        ):
            runpy.run_path(subject.__file__, run_name="__main__")
        self.assertEqual(leaving.exception.code, 1)
        self.assertEqual(
            json.loads(printed.getvalue()),
            {
                "contract": "signed-native-shortcut-query",
                "result": "REFUSED",
                "reason": "native_unavailable",
            },
        )

    def test_every_path_argument_is_required(self):
        options = ["--source-root", "--source-sha", "--app", "--output", "--build-receipt"]
        for missing in options:
            argv = ["x"]
            for name in options:
                if name != missing:
                    argv += [name, "v"]
            errors = io.StringIO()
            with mock.patch.object(sys, "argv", argv), contextlib.redirect_stderr(errors):
                with self.assertRaises(SystemExit):
                    subject.main()
            self.assertIn(missing, errors.getvalue())

    def test_importing_runs_nothing(self):
        done = subprocess.run(
            [sys.executable, "-B", "-c", "import run_signed_query_probe"],
            cwd=Path(subject.__file__).parent,
            capture_output=True,
        )
        self.assertEqual((done.returncode, done.stdout), (0, b""))


if __name__ == "__main__":
    unittest.main()
