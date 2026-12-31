"""Core SDK receiving logic on any host: the native compiler boundary is faked."""

import hashlib
import os
import runpy
import shutil
import signal
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from receive_core_sdk_mutation_support import (
    MIB,
    RECEIVE,
    AttemptCase,
    Backend,
    operation,
    temporary,
)

from mutation_support import DIAGNOSTICS, ROOT


class OwnerLoad(unittest.TestCase):
    def test_the_committed_guardian_is_admitted_by_digest(self):
        self.addCleanup(sys.modules.pop, "core_sdk_original_native_process_guardian", None)
        module, (path, before, data) = RECEIVE._load_owner(ROOT)
        self.assertEqual(path, ROOT / f"{DIAGNOSTICS}/macos/processes/macos_owned_process.py")
        self.assertEqual(data, path.read_bytes())
        self.assertEqual(before.st_ino, path.stat().st_ino)
        self.assertEqual(module.__file__, str(path))
        self.assertTrue(hasattr(module, "OwnedProcessInterrupted"))

    def test_redirected_or_changed_guardian_is_refused(self):
        repository = temporary(self)
        target = repository / f"{DIAGNOSTICS}/macos/processes/macos_owned_process.py"
        target.parent.mkdir(parents=True)
        real = ROOT / f"{DIAGNOSTICS}/macos/processes/macos_owned_process.py"
        target.symlink_to(real)
        with self.assertRaisesRegex(RuntimeError, "^Process guardian redirects$"):
            RECEIVE._load_owner(repository)
        target.unlink()
        target.mkdir()
        with self.assertRaisesRegex(RuntimeError, "^Process guardian redirects$"):
            RECEIVE._load_owner(repository)
        target.rmdir()
        target.write_bytes(real.read_bytes() + b"\n")
        with self.assertRaisesRegex(RuntimeError, "^Original process guardian changed$"):
            RECEIVE._load_owner(repository)
        body = f"import os\nos.utime({str(target)!r}, ns=(1, 1))\n"
        target.write_text(body)
        with mock.patch.object(RECEIVE, "OWNER_SHA", hashlib.sha256(body.encode()).hexdigest()):
            self.addCleanup(sys.modules.pop, "core_sdk_original_native_process_guardian", None)
            with self.assertRaisesRegex(RuntimeError, "^Guardian changed during loading$"):
                RECEIVE._load_owner(repository)


class SourceOwner(unittest.TestCase):
    def test_a_source_owner_replaced_while_read_is_not_executed(self):
        # On a copy: the other suites compare the dates of the real source while they run.
        copy = temporary(self)
        for name in (Path(RECEIVE.__file__).name, RECEIVE._source_path.name):
            shutil.copyfile(RECEIVE._source_path.with_name(name), copy / name)
        real = Path.read_bytes
        owner = copy / RECEIVE._source_path.name

        def read(path):
            data = real(path)
            if path == owner:
                os.utime(path, ns=(1, 1))
            return data

        with mock.patch.object(Path, "read_bytes", read):
            with self.assertRaisesRegex(RuntimeError, "^Fixed operational source owner changed$"):
                runpy.run_path(str(copy / Path(RECEIVE.__file__).name))


class Phase(AttemptCase):
    def test_a_finished_phase_returns_status_and_streams(self):
        result = operation(process=SimpleNamespace(pid=os.getpid(), returncode=3))
        backend = Backend(result, ready=(False, True))
        self.assertEqual(self.phase(backend), (3, "stdout", "stderr"))
        self.assertEqual(backend.calls[0][0], "a_b")
        self.assertEqual(self.attempt.statuses, [("a_b", 3)])
        self.assertEqual((self.owner / "a_b.status").read_text(), "3\n")
        self.assertEqual(self.attempt.phases, [result])

    def test_nonzero_commands_keep_their_status(self):
        result = operation(process=SimpleNamespace(pid=os.getpid(), returncode=255))
        backend = Backend(result, after={"record": {"status": "failed"}}, error="phase_failed")
        self.assertEqual(self.phase(backend)[0], 255)

    def test_other_finish_refusals(self):
        reason = "Original phase closure or evidence refused"
        failed = {"record": {"status": "failed"}}
        for after, code in (
            (failed, "other"),
            ({**failed, "finished": False}, "phase_failed"),
            ({**failed, "waited": False}, "phase_failed"),
            ({**failed, "debt": True}, "phase_failed"),
            ({**failed, "secondary_failures": ["x"]}, "phase_failed"),
            ({"record": None}, "phase_failed"),
            ({"record": {"status": "ok"}}, "phase_failed"),
        ):
            with self.subTest(after=after, code=code):
                self.refused(reason, self.phase, Backend(after=after, error=code))

    def test_remaining_debt(self):
        for after in (
            {"finished": False},
            {"waited": False},
            {"debt": True},
            {"secondary_failures": ["x"]},
            {"record": None},
        ):
            with self.subTest(after=after):
                self.refused("Original phase debt remains", self.phase, Backend(after=after))

    def test_status_must_be_a_normal_exit(self):
        for status in (-1, 256, None, True):
            result = operation(process=SimpleNamespace(pid=os.getpid(), returncode=status))
            self.refused("Compiler did not exit normally", self.phase, Backend(result))

    def test_custody_and_group(self):
        self.refused("Actual original phase owner missing", self.phase, None)
        self.refused(
            "Native child escaped original owned group",
            self.phase,
            Backend(operation(process=None)),
        )
        with mock.patch.object(RECEIVE.os, "getpgid", return_value=os.getpgrp() + 1):
            self.refused("Native child escaped original owned group", self.phase, Backend())

    def test_deadlines(self):
        exhausted = "Original absolute SDK deadline exhausted"
        clock = mock.patch.object(RECEIVE.time, "monotonic", return_value=10.0)
        with clock:
            self.refused(exhausted, self.phase, Backend(), deadline=10.0)
        ticks = iter([0.0, 10.0])
        with mock.patch.object(RECEIVE.time, "monotonic", lambda: next(ticks)):
            self.refused(exhausted, self.phase, Backend(ready=(False,)), deadline=10.0)
        ticks = iter([0.0, 10.0])
        with mock.patch.object(RECEIVE.time, "monotonic", lambda: next(ticks)):
            self.assertEqual(self.phase(Backend(), deadline=10.0)[0], 0)
        ticks = iter([0.0, 10.5])
        with mock.patch.object(RECEIVE.time, "monotonic", lambda: next(ticks)):
            self.refused(
                "Compiler finished after absolute SDK deadline",
                self.phase,
                Backend(),
                deadline=10.0,
            )

    def test_waiting_never_sleeps_past_the_deadline(self):
        naps = []
        for now, expected in ((0.0, 0.02), (9.99, 10.0 - 9.99), (11.0, 0)):
            ticks = iter([0.0, 0.0, now, 0.0])
            with (
                mock.patch.object(RECEIVE.time, "monotonic", lambda: next(ticks)),
                mock.patch.object(RECEIVE.time, "sleep", naps.append),
            ):
                self.phase(Backend(ready=(False, True)), deadline=10.0)
            self.assertEqual(naps.pop(), expected)

    def test_stream_bound(self):
        for stream in ("stdout", "stderr"):
            path = self.owner / f"a_b.{stream}"
            with path.open("wb") as handle:
                handle.truncate(16 * MIB)
            self.assertEqual(self.phase(Backend())[0], 0)
            with path.open("r+b") as handle:
                handle.truncate(16 * MIB + 1)
            self.refused("Compiler stream bound exceeded", self.phase, Backend())
            path.unlink()

    def test_guardian_is_rechecked_before_and_after(self):
        self.guardian.write_text("h")
        backend = Backend()
        self.refused("Original guardian input changed", self.phase, backend)
        self.assertEqual(backend.calls, [])
        self.guardian.write_text("g")
        self.attempt.owner_input = (self.guardian, self.guardian.lstat(), b"g")

        class Changing(Backend):
            def finish_phase(inner, result):
                super().finish_phase(result)
                self.guardian.write_text("h")

        self.refused("Original guardian input changed", self.phase, Changing())


class Settle(AttemptCase):
    def setUp(self):
        super().setUp()
        for sig in (signal.SIGINT, signal.SIGTERM):
            self.addCleanup(signal.signal, sig, signal.getsignal(sig))

    def test_handlers_interrupt_and_are_restored(self):
        before = {s: signal.getsignal(s) for s in (signal.SIGINT, signal.SIGTERM)}
        self.attempt.install_handlers()
        for sig in before:
            self.refused("Core SDK receiving interrupted", signal.getsignal(sig), sig, None)
        self.attempt.receipt = "kept"
        self.assertTrue(self.attempt.settle())
        self.assertEqual({s: signal.getsignal(s) for s in before}, before)
        self.assertEqual((self.attempt.receipt, self.attempt.failure), ("kept", None))
        self.assertEqual(RECEIVE._REFUSED, [])

    def settle(self, operations, backend):
        self.attempt.backend, self.attempt.phases = backend, operations
        self.attempt.receipt = "r"
        return self.attempt.settle()

    def test_unfinished_ready_phase_is_finished_once(self):
        pending = operation()
        self.assertTrue(self.settle([pending], Backend()))
        self.assertTrue(pending.finished)
        failing = operation()
        self.assertTrue(self.settle([failing], Backend(error="phase_failed")))
        finished = operation(finished=True, process=None)
        backend = Backend(error="never")
        backend.finish_phase = mock.Mock()
        self.assertTrue(self.settle([finished], backend))
        backend.finish_phase.assert_not_called()

    def test_each_kind_of_debt_refuses_and_retains(self):
        done = dict(finished=True, waited=True)
        cases = [
            (operation(finish_started=True), Backend()),
            (operation(), Backend(ready=(False,))),
            (operation(), Backend(after={"finished": False})),
            (operation(**done, debt=True), Backend()),
            (operation(**done, launch_debt=True), Backend()),
            (operation(finished=True), Backend()),
            (operation(**done, secondary_failures=["x"]), Backend()),
            (SimpleNamespace(), Backend()),
        ]
        for pending, backend in cases:
            self.attempt.handlers = {}
            self.attempt.install_handlers()
            with self.subTest(pending=pending):
                self.assertFalse(self.settle([pending], backend))
                self.assertEqual(
                    (self.attempt.receipt, self.attempt.failure),
                    (None, "original_custody_refused"),
                )
                # Custody is unknown: further signals stay ignored.
                self.assertEqual(signal.getsignal(signal.SIGINT), signal.SIG_IGN)
        self.assertEqual(RECEIVE._REFUSED, [self.attempt])

    def test_one_refusal_does_not_stop_the_others(self):
        second = operation()
        self.assertFalse(self.settle([SimpleNamespace(), second], Backend()))
        self.assertTrue(second.finished)

    def test_restoration_refusal(self):
        self.attempt.handlers = {signal.SIGINT: object()}
        self.assertFalse(self.attempt.settle())
        self.assertEqual(self.attempt.failure, "original_custody_refused")


if __name__ == "__main__":
    unittest.main()
