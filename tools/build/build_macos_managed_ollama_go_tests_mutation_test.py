"""The native Ollama producer on any host: Go, Xcode and signing are faked. Part: go tests."""

import contextlib
import io
import json
import signal
import unittest
from types import SimpleNamespace
from unittest import mock

from build_macos_managed_ollama_mutation_support import (
    CONTRACT_PATH,
    PACKAGE,
    PRODUCER,
    Base,
    Group,
    sha,
)
from mutation_support import DIAGNOSTICS


class Cancellation(unittest.TestCase):
    def setUp(self):
        for signum in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, signum, signal.getsignal(signum))

    def handlers(self):
        return [signal.getsignal(s) for s in (signal.SIGTERM, signal.SIGINT)]

    def test_signals_cancel_and_handlers_return(self):
        before = self.handlers()
        for signum in (signal.SIGTERM, signal.SIGINT):
            with self.assertRaises(PRODUCER.NativeGoCancelled):
                with PRODUCER.NativeGoCancellation() as cancellation:
                    cancellation.check()
                    signal.getsignal(signum)(signum, None)
            self.assertEqual(self.handlers(), before)
            self.assertTrue(cancellation.pending)

    def test_signal_during_retirement_is_deferred(self):
        with self.assertRaises(PRODUCER.NativeGoCancelled):
            with PRODUCER.NativeGoCancellation() as cancellation:
                cancellation.retiring = True
                cancellation.interrupt(15, None)
                with self.assertRaises(PRODUCER.NativeGoCancelled):
                    cancellation.check()
        with self.assertRaises(KeyError), PRODUCER.NativeGoCancellation() as cancellation:
            cancellation.pending = True
            raise KeyError()

    def test_late_signal_at_exit_is_not_raised_mid_restoration(self):
        cancellation = PRODUCER.NativeGoCancellation()
        with self.assertRaises(PRODUCER.NativeGoCancelled), cancellation:
            real = signal.signal

            def restore(signum, handler):
                real(signum, handler)
                cancellation.interrupt(signum, None)

            patcher = mock.patch.object(PRODUCER.signal, "signal", restore)
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_failed_installation_restores(self):
        before = self.handlers()
        real = signal.signal
        calls = []
        cancellation = PRODUCER.NativeGoCancellation()

        def install(signum, handler):
            calls.append(signum)
            if len(calls) == 2:
                raise OSError("no")
            real(signum, handler)
            if len(calls) > 2:
                cancellation.interrupt(signum, None)

        with mock.patch.object(PRODUCER.signal, "signal", install):
            with self.assertRaisesRegex(OSError, "^no$"):
                cancellation.__enter__()
        self.assertEqual(self.handlers(), before)


class GoTests(Base):
    """_run_native_go_tests with the genuine owner file replaced by a fake."""

    def setUp(self):
        super().setUp()
        owner = self.put(f"repo/{DIAGNOSTICS}/macos_owned_process.py", "# owner\n")
        self.fingerprint = {f"{DIAGNOSTICS}/macos_owned_process.py": sha(owner.read_bytes())}
        self.put("repo/" + CONTRACT_PATH, "{}")
        self.output = self.tmp / "out"
        self.output.mkdir()
        self.options = SimpleNamespace(
            repository=self.tmp / "repo", output=self.output, go="/go/bin/go"
        )
        self.contract = {
            "native_http_go_test_policy": {
                "timeout_seconds": 60,
                "maximum_log_bytes": 4000,
                "required_passes": ["TestA"],
            },
            "assets": {"macos-arm64": {"filename": "asset.tgz"}},
            "source_commit": "c" * 40,
            "go_version": "go1.2.3",
        }
        self.events = [
            {"Action": a, "Package": PACKAGE, **({"Test": t} if t else {})}
            for a, t in (("start", ""), ("run", "TestA"), ("pass", "TestA"), ("pass", ""))
        ]
        self.group = Group()
        self.stderr = ""
        self.launched = []
        self.clock = None

    def run_tests(self):
        world = self

        def acquire(arguments, native, register, **options):
            world.launched.append((arguments, native, options))
            options["stdout"].write("".join(json.dumps(e) + "\n" for e in world.events).encode())
            options["stderr"].write(world.stderr.encode())
            options["stdout"].flush()
            options["stderr"].flush()
            if world.group is not None:
                register(world.group)

        fake = SimpleNamespace(NativeProcessGroups=lambda: "groups", acquire_owned=acquire)
        spec = SimpleNamespace(loader=SimpleNamespace(exec_module=lambda module: None))
        patches = [
            mock.patch.object(PRODUCER.importlib.util, "spec_from_file_location", lambda *a: spec),
            mock.patch.object(PRODUCER.importlib.util, "module_from_spec", lambda s: fake),
            mock.patch.object(PRODUCER, "run", lambda argv, **o: "head-of-" + o["cwd"].name),
            mock.patch.object(PRODUCER.time, "sleep", lambda s: None),
        ]
        if self.clock:
            ticks = iter(self.clock)
            patches.append(mock.patch.object(PRODUCER.time, "monotonic", lambda: next(ticks)))
        with contextlib.redirect_stderr(io.StringIO()) as error:
            for patch in patches:
                patch.start()
            try:
                PRODUCER.run_native_go_tests(
                    self.options,
                    self.tmp / "candidate",
                    {"E": "1"},
                    self.contract,
                    self.fingerprint,
                    "arm64",
                )
            finally:
                for patch in reversed(patches):
                    patch.stop()
                self.printed = error.getvalue()

    def test_receipt_of_the_owned_run(self):
        self.group = Group(polls=3)
        self.run_tests()
        ((arguments, native, options),) = self.launched
        self.assertEqual(
            arguments,
            [
                "/go/bin/go",
                "test",
                "-json",
                "-count=1",
                "-mod=readonly",
                "-modcacherw",
                "-timeout=60s",
                "./internal/ergoptinativehttp",
            ],
        )
        self.assertEqual(native, "groups")
        self.assertEqual((options["cwd"], options["env"]), (self.tmp / "candidate", {"E": "1"}))
        self.assertEqual(self.group.settled, 1)
        transcript = self.output / "asset.tgz.go-tests.jsonl"
        self.assertEqual((self.output / "asset.tgz.go-tests.stderr.txt").read_bytes(), b"")
        text = (self.output / "asset.tgz.go-tests.receipt.json").read_text()
        fact = json.loads(text)
        self.assertEqual(text, json.dumps(fact, sort_keys=True, indent=2) + "\n")
        self.assertEqual(
            fact,
            {
                "passed": 1,
                "top_level_passed": 1,
                "subtests_passed": 0,
                "failed": 0,
                "skipped": 0,
                "package_completed": True,
                "transcript_sha256": sha(transcript.read_bytes()),
                "transcript_bytes": transcript.stat().st_size,
                "schema_version": 1,
                "repository_commit": "head-of-repo",
                "repository_source_sha256": self.fingerprint,
                "runtime_contract_sha256": sha(b"{}"),
                "source_commit": "c" * 40,
                "go_version": "go1.2.3",
                "platform": "darwin",
                "architecture": "arm64",
                "native_execution": True,
                "worker_owner": {"pgid": 1},
            },
        )

    def test_changed_owner_and_bounds(self):
        self.refused_run("The native Go process owner source changed", fingerprint=True)
        policy = self.contract["native_http_go_test_policy"]
        for key in ("timeout_seconds", "maximum_log_bytes"):
            for value in (0, True, "1"):
                original = policy[key]
                policy[key] = value
                self.refused_run("The native Go receiving bounds are invalid")
                policy[key] = original
        self.assertEqual(self.launched, [])

    def refused_run(self, reason, fingerprint=False, kind=ValueError):
        if fingerprint:
            saved, self.fingerprint = (
                self.fingerprint,
                {f"{DIAGNOSTICS}/macos_owned_process.py": "0"},
            )
        try:
            self.refused(reason, self.run_tests, kind=kind)
        finally:
            if fingerprint:
                self.fingerprint = saved

    def test_outputs_are_never_overwritten(self):
        for suffix in (".go-tests.jsonl", ".go-tests.stderr.txt", ".go-tests.receipt.json"):
            path = self.output / ("asset.tgz" + suffix)
            path.symlink_to(self.tmp / "nowhere")
            self.refused_run("The native Go receiving output is already owned")
            path.unlink()
            path.write_text("x")
            self.refused_run("The native Go receiving output is already owned")
            path.unlink()

    def fresh(self):
        for path in self.output.iterdir():
            path.unlink()

    def test_failed_process_prints_the_summary(self):
        self.group = Group(returncode=1)
        self.events = [{"Action": "fail", "Test": "TestX"}]
        self.stderr = "boom\n"
        self.refused_run("The genuine native Go receiving process failed")
        self.assertEqual(self.printed, "FAIL TestX\nboom\n")

    def test_unacknowledged_retirement(self):
        self.group = Group(closed=False)
        self.refused_run(
            "Native Go retirement remains unacknowledged", kind=PRODUCER.NativeGoRetirementDebt
        )
        self.fresh()
        self.group = Group(closed=OSError())
        self.refused_run(
            "Native Go retirement observation failed", kind=PRODUCER.NativeGoRetirementDebt
        )

    def test_a_signal_during_settlement_waits_for_the_acknowledgement(self):
        class Signalled(Group):
            def settle(inner):
                signal.getsignal(signal.SIGTERM)(signal.SIGTERM, None)
                return super().settle()

        self.group = Signalled()
        self.refused_run("Owned native Go receiving was cancelled", kind=PRODUCER.NativeGoCancelled)
        self.assertEqual(self.group.settled, 1)

    def test_live_run_is_bounded_in_time_and_bytes(self):
        expired = "The native Go receiving bound expired"
        self.group = Group(polls=99)
        self.clock = [0.0, 60.0]
        self.refused_run(expired)
        self.assertEqual(self.group.settled, 1)
        self.fresh()
        self.group = Group(polls=3)
        self.clock = [0.0, 59.0, 59.0]
        self.run_tests()
        self.fresh()
        self.clock = None
        size = sum(len(json.dumps(e)) + 1 for e in self.events)
        self.stderr = "e" * (4000 - size)
        self.group = Group(polls=3)
        self.run_tests()
        self.fresh()
        self.stderr += "e"
        self.group = Group(polls=3)
        self.refused_run(expired)
        self.fresh()
        self.group = Group()
        self.refused_run("The native Go receiving byte bound was exceeded")


if __name__ == "__main__":
    unittest.main()
