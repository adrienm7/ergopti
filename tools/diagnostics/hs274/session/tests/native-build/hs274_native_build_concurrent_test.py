# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_concurrent_test.py
"""A retained concurrent phase: admission, wait, stream retirement and its receipt."""

from contextlib import redirect_stderr
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build

if os.name == "nt":
    raise unittest.SkipTest("owned directories, descriptors and process groups are POSIX only")


class Concurrent(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.owner = Path(directory.name).resolve()
        self.owner.chmod(0o700)
        self.log = io.StringIO()
        capture = redirect_stderr(self.log)
        capture.__enter__()
        self.addCleanup(capture.__exit__, None, None, None)
        self.registered = []
        self.addCleanup(self.close_retained)

    def close_retained(self):
        """Close what a phase deliberately retains as debt, after its test."""
        for operation in self.registered:
            for stream in operation.streams:
                stream.close()

    def begin(self, script="print('out')", seconds=60.0, name="p", args=None):
        return build.begin_phase(
            name,
            args or [sys.executable, "-c", script],
            self.owner,
            self.owner,
            build.time.monotonic() + seconds,
            self.registered.append,
        )

    def receipt(self):
        return json.loads((self.owner / "p.receipt.json").read_text(encoding="utf-8"))

    def refused(self, code, message, function, *args, **kwargs):
        with self.assertRaises(build.NativeBuildError) as caught:
            function(*args, **kwargs)
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))
        return caught.exception

    def open_descriptors(self):
        return len(os.listdir("/dev/fd"))

    def test_passed_phase_retires_streams_and_records_once(self):
        before = self.open_descriptors()
        operation = self.begin()
        self.assertEqual(self.registered, [operation])
        operation.process.wait()
        self.assertIs(build.phase_ready(operation), True)
        record = build.finish_phase(operation)
        self.assertEqual(
            {key: record[key] for key in ("schema", "phase", "status", "exit_status")},
            {"schema": 1, "phase": "p", "status": "passed", "exit_status": 0},
        )
        self.assertNotIn("refusal", record)
        self.assertEqual(self.receipt(), record)
        self.assertEqual((self.owner / "p.stdout").read_text(), "out\n")
        self.assertEqual((self.owner / "p.stdout").stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.open_descriptors(), before)
        self.assertEqual(
            (operation.finished, operation.debt, operation.secondary_failures),
            (True, False, ()),
        )
        self.assertIs(build.finish_phase(operation), record)
        self.assertIn("[native-phase] p: started\n", self.log.getvalue())
        self.assertRegex(self.log.getvalue(), r"\[native-phase\] p: passed in \d+\.\d s\n")

    def test_child_reads_no_input_and_running_child_is_not_ready(self):
        operation = self.begin("import sys,time; time.sleep(0.3); sys.exit(len(sys.stdin.read()))")
        self.assertIs(build.phase_ready(operation), False)
        self.assertEqual(build.finish_phase(operation)["status"], "passed")

    def test_only_the_phase_owner_type_is_accepted(self):
        for function in (build.phase_ready, build.finish_phase):
            self.refused("phase_failed", "Native phase owner differs", function, object())

    def test_registration_is_required_before_any_acquisition(self):
        self.refused(
            "unsafe_path",
            "Native phase needs its retaining coordinator",
            build.begin_phase,
            "p",
            ["x"],
            self.owner,
            self.owner,
            build.time.monotonic() + 60,
            None,
        )
        self.assertEqual(list(self.owner.iterdir()), [])

    def test_failing_child_is_refused_at_each_finish(self):
        operation = self.begin("raise SystemExit(3)")
        message = "Native phase exited unsuccessfully: p"
        first = self.refused("phase_failed", message, build.finish_phase, operation)
        record = self.receipt()
        self.assertEqual((record["status"], record["exit_status"]), ("failed", 3))
        self.assertIs(self.refused("phase_failed", message, build.finish_phase, operation), first)

    def test_overrunning_child_is_killed_and_recorded(self):
        operation = self.begin("import time; time.sleep(30)", seconds=0.5)
        self.refused(
            "phase_deadline",
            "Native phase exceeded the calibration deadline and was killed: p",
            build.finish_phase,
            operation,
        )
        record = self.receipt()
        self.assertEqual(
            (record["status"], record["refusal"], record["exit_status"]),
            ("refused", "phase_deadline_killed", -9),
        )
        self.assertTrue(operation.killed and operation.finished)

    def test_oversized_log_is_refused_after_the_receipt(self):
        operation = self.begin("print('x' * 9, end='')")
        with patch.object(build, "MAX_LOG_BYTES", 8):
            self.refused(
                "phase_log_limit",
                "Native phase output exceeded its retained evidence bound",
                build.finish_phase,
                operation,
            )
        with patch.object(build, "MAX_LOG_BYTES", 9):
            other = self.begin("print('x' * 9, end='')", name="q")
            self.assertEqual(build.finish_phase(other)["status"], "passed")

    def test_completion_after_the_deadline_is_refused(self):
        operation = self.begin()
        operation.process.wait()
        operation.deadline = build.time.monotonic() + 60
        clock = [operation.deadline + 1]
        with (
            patch.object(build, "wait_within_deadline", return_value=(0, False)),
            patch.object(build.time, "monotonic", lambda: clock[0]),
        ):
            self.refused(
                "phase_deadline",
                "Native phase completed after calibration deadline: p",
                build.finish_phase,
                operation,
            )
        self.assertEqual(self.receipt()["status"], "refused")

    def test_completion_exactly_at_the_deadline_passes(self):
        operation = self.begin()
        operation.process.wait()
        with (
            patch.object(build, "wait_within_deadline", return_value=(0, False)),
            patch.object(build.time, "monotonic", lambda: operation.deadline),
        ):
            self.assertEqual(build.finish_phase(operation)["status"], "passed")

    def test_replaced_output_is_refused(self):
        operation = self.begin()
        operation.process.wait()
        (self.owner / "p.stderr").unlink()
        (self.owner / "p.stderr").write_bytes(b"")
        self.refused(
            "phase_failed", "Native phase output was replaced", build.finish_phase, operation
        )
        self.assertEqual(self.receipt()["status"], "refused")

    def test_vanished_output_is_a_typed_evidence_failure(self):
        operation = self.begin()
        operation.process.wait()
        (self.owner / "p.stdout").unlink()
        self.refused(
            "phase_failed",
            "Native phase evidence or wait failed: p",
            build.finish_phase,
            operation,
        )

    def test_unsettled_wait_keeps_the_debt_and_refuses_a_second_wait(self):
        operation = self.begin()
        interrupt = KeyboardInterrupt()
        with patch.object(build, "wait_within_deadline", side_effect=interrupt):
            with self.assertRaises(KeyboardInterrupt):
                build.finish_phase(operation)
        self.assertEqual((operation.debt, operation.finished), (True, False))
        self.assertEqual(self.receipt()["status"], "launch_refused")
        self.assertEqual(operation.close_attempts, set())
        self.refused(
            "phase_failed",
            "Native phase wait retains unresolved debt",
            build.finish_phase,
            operation,
        )
        operation.process.wait()

    def test_replaced_stream_descriptor_is_not_closed_and_keeps_debt(self):
        operation = self.begin()
        operation.process.wait()
        spare = os.open(self.owner / "spare", os.O_WRONLY | os.O_CREAT, 0o600)
        operation.stamps[1] = build._phase_descriptor_identity(os.fstat(spare))
        os.close(spare)
        self.refused(
            "phase_failed", "Native phase output was replaced", build.finish_phase, operation
        )
        self.assertTrue(operation.debt)
        self.assertEqual(
            [str(error) for error in operation.secondary_failures],
            ["Native stream FD no longer has its original incarnation"],
        )
        self.assertFalse(operation.streams[1].closed)

    def test_a_close_failure_alone_refuses_the_phase(self):
        operation = self.begin()
        operation.process.wait()
        stream = operation.streams[1]
        failure = OSError("close")

        class Failing:
            def __getattr__(self, name):
                return getattr(stream, name)

            def close(self):
                raise failure

        operation.streams[1] = Failing()
        self.refused(
            "phase_failed",
            "Native phase stream retirement failed",
            build.finish_phase,
            operation,
        )
        self.assertEqual(operation.secondary_failures, (failure,))
        self.assertEqual(self.receipt()["status"], "refused")
        stream.close()
        operation.streams.pop()

    def test_launch_refusal_keeps_debt_and_reports_it(self):
        before = self.open_descriptors()
        self.refused(
            "phase_failed",
            "Native phase child acquisition failed: p",
            self.begin,
            args=[str(self.owner / "absent")],
        )
        operation = self.registered[0]
        self.assertIs(build.phase_ready(operation), True)
        self.refused(
            "phase_failed",
            "Native phase child acquisition failed: p",
            build.finish_phase,
            operation,
        )
        self.assertEqual(self.receipt()["status"], "launch_refused")
        self.assertEqual((operation.debt, operation.finished), (True, True))
        self.assertEqual(self.open_descriptors(), before)

    def test_unacquired_child_without_failure_is_not_a_success(self):
        operation = build._ConcurrentPhase(
            "p", ("x",), self.owner, self.owner, build.time.monotonic() + 60
        )
        self.refused(
            "phase_failed",
            "Native phase did not acquire its exact child",
            build.finish_phase,
            operation,
        )

    def test_unacquired_child_with_launch_debt_is_reported_as_debt(self):
        operation = build._ConcurrentPhase(
            "p", ("x",), self.owner, self.owner, build.time.monotonic() + 60
        )
        operation.launch_debt = True
        self.refused(
            "phase_failed",
            "Native phase retains unresolved acquisition debt",
            build.finish_phase,
            operation,
        )

    def test_deadline_reached_after_the_evidence_prevents_the_launch(self):
        moments = iter([1.0, 2.0, 100.0])
        with patch.object(build.time, "monotonic", lambda: next(moments)):
            with patch.object(build.subprocess, "Popen") as popen:
                self.refused(
                    "phase_deadline",
                    "Calibration deadline elapsed before native process acquisition",
                    build.begin_phase,
                    "p",
                    ["x"],
                    self.owner,
                    self.owner,
                    100.0,
                    self.registered.append,
                )
        popen.assert_not_called()

    def test_foreign_stream_incarnation_is_refused(self):
        with patch.object(build.os, "getuid", side_effect=[os.getuid(), os.getuid() + 1]):
            self.refused("phase_failed", "Native phase stream incarnation differs", self.begin)

    def test_descriptor_without_a_stream_is_closed_on_finish(self):
        with patch.object(build.os, "getuid", side_effect=[os.getuid(), os.getuid() + 1]):
            with self.assertRaises(build.NativeBuildError):
                self.begin()
        operation = self.registered[0]
        before = self.open_descriptors()
        with self.assertRaises(build.NativeBuildError):
            build.finish_phase(operation)
        self.assertEqual(self.open_descriptors(), before - 1)
        self.assertFalse(operation.debt)

    def test_interrupted_stream_transfer_leaves_a_close_debt(self):
        real = os.fdopen
        written = []

        def interrupted(descriptor, mode):
            if written:
                raise KeyboardInterrupt
            written.append(descriptor)
            return real(descriptor, mode)

        with patch.object(build.os, "fdopen", interrupted):
            with self.assertRaises(KeyboardInterrupt):
                self.begin()
        operation = self.registered[0]
        with self.assertRaises(KeyboardInterrupt):
            build.finish_phase(operation)
        self.assertTrue(operation.debt)
        self.assertEqual(
            [str(error) for error in operation.secondary_failures],
            ["Native stream transfer retains unknown close debt"],
        )
        os.close(operation.descriptors[0])


if __name__ == "__main__":
    unittest.main()
