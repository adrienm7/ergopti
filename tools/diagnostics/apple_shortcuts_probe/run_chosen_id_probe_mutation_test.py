# tools/diagnostics/apple_shortcuts_probe/run_chosen_id_probe_mutation_test.py
"""Drive the hosted observer with a fake backend; no Shortcuts command is run."""

from contextlib import ExitStack, redirect_stderr, redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import run_chosen_id_probe as subject
from test_chosen_id_backend import ID1, ID2, ROOT

SCRIPT = Path(subject.__file__).resolve()
SHA = "a" * 40
CONTRACT = "macos-chosen-shortcut-id"


class FakeBackend:
    """Record the calls the observer makes and answer with scripted values."""

    def __init__(self, case):
        self.case = case
        self.choices = {key: ({"id": identifier}, None) for key, identifier in case.rows}
        self.receipts = [{"closed": True}]
        self.pending = []
        self.invocations = []

    def inventory(self):
        return ["inventory"]

    def discover(self):
        if self.case.discover_error:
            raise self.case.discover_error
        return {"choices": [1, 2, 3], "truncated": True}

    def resolve(self, key):
        return {"arguments": ["run", self.case.resolved or self.choices[key][0]["id"]]}

    def invoke(self, key, admitted, expected):
        self.invocations.append((key, admitted(), expected))
        if self.case.after_invoke:
            self.case.after_invoke()
        return {"fixture_output_verified": True}

    def cancel(self):
        if self.case.cancel_error:
            raise self.case.cancel_error
        return {"local_retired": True}


class Observer(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name).resolve()
        self.output = self.directory / "made" / "output"
        self.expected = self.directory / "expected"
        self.expected.write_bytes(b"fixture")
        self.rows = [("1:1", ID2), ("1:2", ID1)]
        self.discover_error = self.cancel_error = self.resolved = self.after_invoke = None
        self.backend = None
        self.handlers = {}
        self.shown = []
        self.foreign = None

    def git(self, arguments, cwd):
        self.assertEqual((arguments[:2], cwd), (["git", "show"], ROOT))
        revision, relative = arguments[2].split(":", 1)
        self.assertEqual(revision, SHA)
        self.shown.append(relative)
        raw = (ROOT / relative).read_bytes()
        return raw + b"x" if relative == self.foreign else raw

    def build(self, root):
        self.assertEqual(root, ROOT)
        self.backend = FakeBackend(self)
        return self.backend

    def run_main(self, sha=SHA, fixture=True, platform="darwin", version=(3, 13), **options):
        arguments = {
            "--source-root": str(ROOT),
            "--source-sha": sha,
            "--output": str(self.output),
        }
        if fixture:
            arguments["--fixture-id"] = ID1
            arguments["--expected-output"] = str(self.expected)
        for key in options.get("omit", ()):
            del arguments[key]
        argv = ["probe", *(item for pair in arguments.items() for item in pair)]
        self.stdout = io.StringIO()
        with ExitStack() as ports:
            for port in (
                patch.object(subject.sys, "argv", argv),
                patch.object(subject.sys, "platform", platform),
                patch.object(subject.sys, "version_info", version),
                patch.object(subject.subprocess, "check_output", self.git),
                patch.object(subject.signal, "signal", self.handlers.__setitem__),
                patch.object(subject, "NativeShortcuts", options.get("factory", self.build)),
                redirect_stdout(self.stdout),
                redirect_stderr(io.StringIO()),
            ):
                ports.enter_context(port)
            return subject.main()

    def published(self):
        text = (self.output / "observation.json").read_text()
        self.assertEqual(self.stdout.getvalue(), text)
        value = json.loads(text)
        self.assertEqual(text, json.dumps(value, sort_keys=True) + "\n")
        return value

    def refused(self, reason, **options):
        with self.assertRaises(subject.Refused) as raised:
            self.run_main(**options)
        self.assertEqual(str(raised.exception), reason)
        self.assertFalse(self.output.exists())

    def outcome(self, reason, **options):
        self.assertEqual(self.run_main(**options), 1)
        value = self.published()
        self.assertEqual((value["result"], value["reason"]), ("REFUSED", reason))
        return value

    def record(self, **changes):
        base = {
            "schema": 1,
            "contract": CONTRACT,
            "source_sha": SHA,
            "source_hashes": {
                relative: hashlib.sha256((ROOT / relative).read_bytes()).hexdigest()
                for relative in self.shown
            },
            "native_query_observed": False,
            "chosen_id_revalidated": False,
            "fixture_invocation_observed": False,
            "automation_retirement_qualified": False,
            "native_catalogue_internal_allocation_bounded": False,
            "local_retired": False,
            "result": "REFUSED",
            "reason": "native_unavailable",
            "operations": [],
        }
        base.update(changes)
        return base

    def test_safe_fixture_is_partial_with_the_full_record(self):
        self.assertEqual(self.run_main(), 2)
        self.assertEqual(
            self.published(),
            self.record(
                inventory=["inventory"],
                native_query_observed=True,
                observed_choices=3,
                truncated=True,
                chosen_id_revalidated=True,
                fixture_invocation_observed=True,
                local_retired=True,
                result="PARTIAL",
                reason="service_retirement_unqualified",
                operations=[{"closed": True}],
            ),
        )
        self.assertEqual(self.backend.invocations, [("1:2", True, b"fixture")])
        self.assertEqual(self.output.stat().st_mode & 0o777, 0o700)

    def test_the_pinned_sources_are_the_observer_and_its_owners(self):
        self.run_main()
        names = sorted(Path(relative).name for relative in self.shown)
        self.assertEqual(
            names,
            [
                "apple_shortcuts.lua",
                "apple_shortcuts_query.js",
                "chosen_id_backend.py",
                "macos_owned_process.py",
                "run_chosen_id_probe.py",
            ],
        )

    def test_refusals_before_any_output(self):
        self.refused("native_unavailable", platform="linux")
        self.refused("native_unavailable", version=(3, 12))
        self.refused("source_refused", sha="A" * 40)
        self.refused("fixture_refused", omit=("--fixture-id",))
        self.refused("fixture_refused", omit=("--expected-output",))
        self.foreign = str(SCRIPT.relative_to(ROOT))
        self.refused("source_refused")

    def test_required_arguments(self):
        for omit in ("--source-root", "--source-sha", "--output"):
            with self.subTest(omit=omit), self.assertRaises(SystemExit) as code:
                self.run_main(omit=(omit,))
            self.assertEqual(code.exception.code, 2)

    def test_existing_output_is_never_reused(self):
        self.output.mkdir(parents=True)
        with self.assertRaises(FileExistsError):
            self.run_main()

    def test_without_fixture_only_the_query_is_observed(self):
        value = self.outcome("safe_fixture_unavailable", fixture=False)
        self.assertIs(value["native_query_observed"], True)
        self.assertEqual(self.backend.invocations, [])

    def test_fixture_must_be_present_exactly_once_and_revalidate(self):
        for rows in ([("1:1", ID2)], [("1:1", ID1), ("1:2", ID1)]):
            with self.subTest(rows=rows):
                self.output = self.directory / str(len(rows))
                self.rows = rows
                self.outcome("safe_fixture_missing")
        self.output, self.rows, self.resolved = self.directory / "r", [("1:1", ID1)], ID2
        self.assertIs(self.outcome("chosen_id_refused")["chosen_id_revalidated"], False)

    def test_expected_output_is_nonempty_and_bounded(self):
        for size, result in ((65536, 2), (65537, 1), (0, 1), (1, 2)):
            with self.subTest(size=size):
                self.output = self.directory / str(size)
                self.expected.write_bytes(b"x" * size)
                self.assertEqual(self.run_main(), result)
                if result == 1:
                    self.assertEqual(self.published()["reason"], "fixture_refused")

    def test_failures_keep_a_closed_reason(self):
        for error, reason in (
            (subject.Refused("catalogue_limit"), "catalogue_limit"),
            (KeyError("private"), "native_refused"),
        ):
            self.output = self.directory / reason
            self.discover_error = error
            self.assertIs(self.outcome(reason)["local_retired"], True)

    def test_unavailable_backend_publishes_the_initial_record(self):
        def factory(root):
            raise OSError("private")

        self.assertEqual(self.run_main(factory=factory), 1)
        self.assertEqual(self.published(), self.record(reason="native_refused"))

    def test_refused_cancellation_reports_pending_owners(self):
        self.cancel_error = OSError("private")
        original = self.build

        def factory(root):
            backend = original(root)
            backend.pending.append(SimpleNamespace(receipt=lambda: {"closed": False}))
            return backend

        self.assertEqual(self.run_main(factory=factory), 2)
        value = self.published()
        self.assertEqual(
            (value["local_retired"], value["reason"], value["operations"]),
            (False, "cleanup_pending", [{"closed": True}, {"closed": False}]),
        )

    def test_source_changed_during_the_run_is_refused(self):
        real = Path.read_bytes
        changed = []
        self.after_invoke = lambda: changed.append(True)

        def read(path):
            raw = real(path)
            return raw + b"x" if changed and path == SCRIPT else raw

        with patch.object(Path, "read_bytes", read):
            self.outcome("source_changed")

    def test_both_signals_interrupt(self):
        self.run_main()
        self.assertEqual(sorted(self.handlers), sorted([signal.SIGINT, signal.SIGTERM]))
        for handler in self.handlers.values():
            with self.assertRaisesRegex(subject.Refused, "^interrupted$"):
                handler(signal.SIGTERM, None)


class ScriptEntry(unittest.TestCase):
    def run_script(self, *arguments):
        program = (
            "import runpy, sys\nsys.platform = 'linux'\n"
            f"sys.path.insert(0, {str(SCRIPT.parent)!r})\n"
            f"sys.argv = ['probe', *sys.argv[1:]]\n"
            f"runpy.run_path({str(SCRIPT)!r}, run_name='__main__')\n"
        )
        return subprocess.run(
            [sys.executable, "-B", "-c", program, *arguments],
            capture_output=True,
            text=True,
            timeout=30,
        )

    def test_refusal_is_printed_as_a_closed_record(self):
        result = self.run_script("--source-root", "r", "--source-sha", SHA, "--output", "o")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(
            json.loads(result.stdout),
            {"contract": CONTRACT, "result": "REFUSED", "reason": "native_unavailable"},
        )

    def test_success_status_is_passed_through(self):
        self.assertEqual(self.run_script("--help").returncode, 0)


if __name__ == "__main__":
    unittest.main()
