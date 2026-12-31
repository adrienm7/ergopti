# tools/build/macos/managed-ollama/tests/build_macos_managed_ollama_gotests_mutation_test.py
"""Owned native Go receiving: cancellation, retirement and the published receipt.

The process owner is a scripted module written into a disposable repository, as
the producer loads it from there. No process is started.
"""

import contextlib
import io
import json
import os
import signal
import sys
import unittest
from types import SimpleNamespace
from unittest import mock

from build_macos_managed_ollama_mutation_support import (
    BUILDER,
    OWNER_SOURCE,
    ProducerCase,
    put,
    sha,
)

OWNER_SCRIPT = """import sys

WORLD = sys.modules["managed_ollama_world"]
WORLD.owner_name = __name__


class NativeProcessGroups:
    def __init__(self):
        WORLD.step("admit")


def acquire_owned(argv, native, register, **streams):
    WORLD.acquire(argv, register, streams)
"""
CANCELLED = "Owned native Go receiving was cancel+ed"
PACKAGE = "github.com/ollama/ollama/internal/ergoptinativehttp"
ASSET = "ollama-ergopti-native-http-darwin-arm64.tgz"


def cancel():
    """Delivers the signal to the installed handler, without a real signal."""
    signal.getsignal(signal.SIGTERM)(signal.SIGTERM, None)


class Group:
    def __init__(self, world):
        self.world = world
        self.observed = 0
        self.process = self

    @property
    def returncode(self):
        self.world.step("status")
        return self.world.code

    def observe_exit(self):
        self.observed += 1
        self.world.step("observe")
        return None if self.observed <= self.world.polls else 0

    def settle(self):
        self.world.step("settle")
        if isinstance(self.world.settled, BaseException):
            raise self.world.settled
        return self.world.settled

    def receipt(self):
        self.world.step("receipt")
        return {"group": "owned"}


class World:
    """What the scripted owner and clock do during one call."""

    def __init__(self):
        self.code, self.polls, self.settled = 0, 2, True
        self.hooks, self.steps, self.sleeps, self.clock = {}, [], [], []
        self.transcript, self.errors = b"", b""
        self.group, self.argv, self.streams, self.owner_name = None, None, None, ""

    def step(self, name):
        self.steps.append(name)
        if name in self.hooks:
            self.hooks[name]()

    def acquire(self, argv, register, streams):
        self.argv, self.streams = argv, streams
        streams["stdout"].write(self.transcript)
        streams["stderr"].write(self.errors)
        streams["stdout"].flush()
        streams["stderr"].flush()
        self.group = Group(self)
        register(self.group)
        self.step("acquire")

    def monotonic(self):
        return self.clock.pop(0) if self.clock else 0.0


def swallowing_cancel():
    """A callee that catches the cancellation, as a broad handler would."""
    with contextlib.suppress(BUILDER.NativeGoCancelled):
        cancel()


class Receiving(ProducerCase):
    def setUp(self):
        super().setUp()
        put(self.repository, OWNER_SOURCE, OWNER_SCRIPT)
        self.required = ["TestA"]
        self.contract["native_http_go_test_policy"] = {
            "timeout_seconds": 5,
            "maximum_log_bytes": 10000,
            "required_passes": self.required,
        }
        self.write_contract()
        self.output = self.tmp / "output"
        self.output.mkdir()
        self.world = World()
        events = [("start", None), ("run", "TestA"), ("pass", "TestA"), ("pass", None)]
        self.world.transcript = "".join(
            json.dumps({"Action": a, "Package": PACKAGE, **({"Test": t} if t else {})}) + "\n"
            for a, t in events
        ).encode()
        self.options = SimpleNamespace(repository=self.repository, output=self.output, go="/go")
        self.fingerprint = {OWNER_SOURCE: sha(OWNER_SCRIPT.encode())}
        self.printed = io.StringIO()

    def receive(self):
        def run(argv, cwd=None):
            self.assertEqual((argv, cwd), (["git", "rev-parse", "HEAD"], self.repository))
            self.world.step("commit")
            return "commit-id"

        with (
            mock.patch.dict(sys.modules, {"managed_ollama_world": self.world}),
            mock.patch.object(BUILDER, "run", run),
            mock.patch.object(BUILDER.time, "monotonic", self.world.monotonic),
            mock.patch.object(BUILDER.time, "sleep", self.world.sleeps.append),
            contextlib.redirect_stderr(self.printed),
        ):
            BUILDER.run_native_go_tests(
                self.options, self.tmp, {"E": "1"}, self.contract, self.fingerprint, "arm64"
            )

    def artifact(self, suffix):
        return self.output / (ASSET + suffix)

    def refused(self, reason, kind=ValueError):
        with self.assertRaisesRegex(kind, reason) as caught:
            self.receive()
        self.assertFalse(self.artifact(".go-tests.receipt.json").exists())
        return caught.exception

    def test_success_publishes_the_receipt_of_the_exact_run(self):
        handlers = signal.getsignal(signal.SIGTERM), signal.getsignal(signal.SIGINT)
        self.world.errors = b"warning\n"
        self.receive()
        self.assertEqual(
            self.world.argv,
            [
                "/go",
                "test",
                "-json",
                "-count=1",
                "-mod=readonly",
                "-modcacherw",
                "-timeout=5s",
                "./internal/ergoptinativehttp",
            ],
        )
        self.assertEqual(
            (self.world.streams["cwd"], self.world.streams["env"]), (self.tmp, {"E": "1"})
        )
        self.assertEqual(self.world.sleeps, [0.02, 0.02])
        self.assertEqual(self.world.owner_name, "ergopti_go_test_owner")
        self.assertEqual(self.artifact(".go-tests.jsonl").read_bytes(), self.world.transcript)
        self.assertEqual(self.artifact(".go-tests.stderr.txt").read_bytes(), b"warning\n")
        written = self.artifact(".go-tests.receipt.json").read_bytes()
        fact = json.loads(written)
        self.assertEqual(written, (json.dumps(fact, sort_keys=True, indent=2) + "\n").encode())
        self.assertEqual(
            fact,
            {
                "schema_version": 1,
                "passed": 1,
                "top_level_passed": 1,
                "subtests_passed": 0,
                "failed": 0,
                "skipped": 0,
                "package_completed": True,
                "transcript_sha256": sha(self.world.transcript),
                "transcript_bytes": len(self.world.transcript),
                "repository_commit": "commit-id",
                "repository_source_sha256": self.fingerprint,
                "runtime_contract_sha256": sha(
                    (self.repository / BUILDER.RUNTIME_CONTRACT).read_bytes()
                ),
                "source_commit": self.contract["source_commit"],
                "go_version": self.contract["go_version"],
                "platform": "darwin",
                "architecture": "arm64",
                "native_execution": True,
                "worker_owner": {"group": "owned"},
            },
        )
        self.assertEqual(
            (signal.getsignal(signal.SIGTERM), signal.getsignal(signal.SIGINT)), handlers
        )
        self.assertEqual(self.printed.getvalue(), "")

    def test_a_changed_process_owner_is_never_loaded(self):
        self.fingerprint[OWNER_SOURCE] = "0" * 64
        self.refused("^The native Go process owner source changed$")
        self.assertEqual(self.world.steps, [])

    def test_unusable_bounds_start_nothing(self):
        policy = self.contract["native_http_go_test_policy"]
        for key in ("timeout_seconds", "maximum_log_bytes"):
            good = policy[key]
            for value in (0, -1, True, "5", 5.0):
                with self.subTest(key=key, value=value):
                    policy[key] = value
                    self.refused("^The native Go receiving bounds are invalid$")
                    self.assertIsNone(self.world.argv)
            policy[key] = good

    def test_the_smallest_bounds_are_accepted(self):
        self.contract["native_http_go_test_policy"].update(timeout_seconds=1, maximum_log_bytes=1)
        self.world.transcript = b""
        self.refused("^The native Go package never completed$")

    def test_an_owned_output_is_never_overwritten(self):
        for suffix in (".go-tests.jsonl", ".go-tests.stderr.txt", ".go-tests.receipt.json"):
            with self.subTest(suffix=suffix):
                path = put(self.output, ASSET + suffix, "kept")
                with self.assertRaisesRegex(
                    ValueError, "^The native Go receiving output is already"
                ):
                    self.receive()
                self.assertEqual(path.read_text(), "kept")
                path.unlink()
                self.assertIsNone(self.world.argv)

    @unittest.skipIf(os.name == "nt", "creating a symbolic link needs a privilege on Windows")
    def test_a_dangling_output_link_is_refused(self):
        self.artifact(".go-tests.jsonl").symlink_to(self.tmp / "absent")
        self.refused("^The native Go receiving output is already owned$")

    def test_the_log_bound_stops_a_running_subject(self):
        self.world.errors = b"x" * 40
        total = len(self.world.transcript) + 40
        self.contract["native_http_go_test_policy"]["maximum_log_bytes"] = total - 1
        self.refused("^The native Go receiving bound expired$")
        self.assertEqual(self.world.sleeps, [])
        self.assertIn("settle", self.world.steps)

    def test_a_log_exactly_at_the_bound_is_accepted(self):
        self.world.errors = b"x" * 40
        total = len(self.world.transcript) + 40
        self.contract["native_http_go_test_policy"]["maximum_log_bytes"] = total
        self.receive()
        self.assertEqual(self.world.sleeps, [0.02, 0.02])

    def test_a_log_past_the_bound_after_exit_is_refused(self):
        self.world.polls = 0
        self.world.errors = b"x" * 40
        total = len(self.world.transcript) + 40
        self.contract["native_http_go_test_policy"]["maximum_log_bytes"] = total - 1
        self.refused("^The native Go receiving byte bound was exceeded$")

    def test_the_deadline_stops_a_running_subject(self):
        self.world.clock = [100.0, 105.0]
        self.refused("^The native Go receiving bound expired$")
        self.assertEqual(self.world.sleeps, [])

    def test_a_failed_process_reports_its_tests(self):
        self.world.code, self.world.errors = 1, b"go: failed\n"
        self.refused("^The genuine native Go receiving process failed$")
        self.assertIn("go: failed", self.printed.getvalue())

    def test_a_refused_acquisition_keeps_its_own_reason(self):
        def acquire(argv, register, streams):
            raise OSError("no process")

        self.world.acquire = acquire
        self.refused("^no process$", OSError)

    def test_unacknowledged_retirement_is_a_debt(self):
        self.world.settled = False
        self.refused(
            "^Native Go retirement remains unacknowledged$", BUILDER.NativeGoRetirementDebt
        )

    def test_a_failed_retirement_observation_is_a_debt(self):
        self.world.settled = OSError("census")
        error = self.refused(
            "^Native Go retirement observation failed$", BUILDER.NativeGoRetirementDebt
        )
        self.assertIs(error.__cause__, self.world.settled)

    def test_cancellation_while_running_retires_then_refuses(self):
        self.world.hooks["observe"] = cancel
        self.refused("^" + CANCELLED + "$", BUILDER.NativeGoCancelled)
        self.assertIn("settle", self.world.steps)

    def test_cancellation_during_retirement_is_deferred(self):
        self.world.hooks["settle"] = cancel
        self.refused("^" + CANCELLED + "$", BUILDER.NativeGoCancelled)
        self.assertNotIn("status", self.world.steps)

    def test_a_swallowed_cancellation_still_stops_at_the_next_step(self):
        # step where it is swallowed -> the first step that must never follow
        for swallowed, forbidden in (
            ("admit", "acquire"),
            ("acquire", "observe"),
            ("observe", "status"),
            ("status", "commit"),
            ("receipt", None),
        ):
            with self.subTest(swallowed=swallowed):
                for path in self.output.iterdir():
                    path.unlink()
                self.world.steps.clear()
                self.world.hooks = {swallowed: swallowing_cancel}
                self.refused("^" + CANCELLED + "$", BUILDER.NativeGoCancelled)
                self.assertNotIn(forbidden, self.world.steps)


class Cancellation(unittest.TestCase):
    def handlers(self):
        return signal.getsignal(signal.SIGTERM), signal.getsignal(signal.SIGINT)

    def test_both_signals_cancel_and_handlers_return(self):
        before = self.handlers()
        for signum in (signal.SIGTERM, signal.SIGINT):
            with (
                self.assertRaisesRegex(BUILDER.NativeGoCancelled, CANCELLED),
                BUILDER.NativeGoCancellation(),
            ):
                signal.getsignal(signum)(signum, None)
            self.assertEqual(self.handlers(), before)

    def test_a_signal_during_cleanup_is_reported_after_it(self):
        with (
            self.assertRaisesRegex(BUILDER.NativeGoCancelled, CANCELLED),
            BUILDER.NativeGoCancellation() as cancellation,
        ):
            cancellation.retiring = True
            cancel()

    def test_an_existing_failure_is_not_replaced(self):
        with (
            self.assertRaisesRegex(KeyError, "first"),
            BUILDER.NativeGoCancellation() as cancellation,
        ):
            cancellation.retiring = True
            cancel()
            raise KeyError("first")

    def test_a_signal_while_restoring_cannot_interrupt_the_restore(self):
        before = self.handlers()
        real = signal.signal
        owner = BUILDER.NativeGoCancellation()
        arrived = []

        def restoring(signum, handler):
            if owner.retiring or arrived:
                arrived.append(signum)
                owner.interrupt(signum, None)
            return real(signum, handler)

        with (
            self.assertRaisesRegex(BUILDER.NativeGoCancelled, CANCELLED),
            mock.patch.object(BUILDER.signal, "signal", restoring),
            owner,
        ):
            pass
        self.assertEqual(self.handlers(), before)

    def test_a_refused_installation_restores_the_first_handler(self):
        before = self.handlers()
        real = signal.signal
        owner = BUILDER.NativeGoCancellation()
        calls = []

        def refusing(signum, handler):
            calls.append(signum)
            if len(calls) == 2:
                raise OSError("refused")
            if len(calls) > 2:
                owner.interrupt(signum, None)
            return real(signum, handler)

        with (
            mock.patch.object(BUILDER.signal, "signal", refusing),
            self.assertRaisesRegex(OSError, "refused"),
            owner,
        ):
            self.fail("entered")
        self.assertEqual(self.handlers(), before)


if __name__ == "__main__":
    unittest.main()
