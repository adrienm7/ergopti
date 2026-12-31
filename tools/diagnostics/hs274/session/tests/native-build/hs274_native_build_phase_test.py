# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_phase_test.py
"""One foreground native phase: deadline, progress, retained evidence and tree kill."""

from contextlib import redirect_stderr
import io
import json
import math
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build

if os.name == "nt":
    raise unittest.SkipTest("owned directories, descriptors and process groups are POSIX only")


class Owned(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.owner = Path(directory.name).resolve()
        self.owner.chmod(0o700)
        self.log = io.StringIO()
        capture = redirect_stderr(self.log)
        capture.__enter__()
        self.addCleanup(capture.__exit__, None, None, None)

    def receipt(self, name):
        return json.loads((self.owner / (name + ".receipt.json")).read_text(encoding="utf-8"))


class Progress(Owned):
    def test_last_action_is_the_newest_unindented_line(self):
        path = self.owner / "out"
        path.write_bytes(b"first\nsecond\n  detail\n\n")
        self.assertEqual(build._last_action(path), "second")
        path.write_bytes(b"  only indented\n")
        self.assertEqual(build._last_action(path), "")
        path.write_bytes(b"x" * 161)
        self.assertEqual(build._last_action(path), "x" * 160)
        path.write_bytes(b"old\n" + b" " * 65536 + b"\n")
        self.assertEqual(build._last_action(path), "")
        path.write_bytes(b"old\nkept\n" + (b" " * 100 + b"\n") * 700)
        self.assertEqual(build._last_action(path), "")
        self.assertEqual(
            build._last_action(self.owner / "absent"), "output unreadable: FileNotFoundError"
        )

    def test_swap_is_reported_on_darwin_only(self):
        with patch.object(build.sys, "platform", "linux"):
            with patch.object(build.subprocess, "run") as run:
                self.assertEqual(build._swap_usage(), "")
        run.assert_not_called()
        answer = SimpleNamespace(stdout=b" total = 1M \n")
        with patch.object(build.sys, "platform", "darwin"):
            with patch.object(build.subprocess, "run", return_value=answer) as run:
                self.assertEqual(build._swap_usage(), ", swap total = 1M")
            self.assertEqual(run.call_args.args[0], ["sysctl", "-n", "vm.swapusage"])
            self.assertEqual(run.call_args.kwargs["timeout"], 10)
            for error in (OSError(), subprocess.TimeoutExpired("sysctl", 10)):
                with patch.object(build.subprocess, "run", side_effect=error):
                    self.assertEqual(
                        build._swap_usage(), ", swap unavailable: " + type(error).__name__
                    )

    def test_progress_line_states_time_load_size_and_action(self):
        path = self.owner / "out"
        path.write_bytes(b"Compiling\n")
        with (
            patch.object(build.time, "monotonic", return_value=40.0),
            patch.object(build.os, "getloadavg", return_value=(1.5, 0, 0)),
            patch.object(build, "_swap_usage", return_value=", swap S"),
        ):
            self.assertEqual(
                build._progress_line(10.0, 100.0, path),
                "running 30 s, 60 s of budget left, load 1.50, swap S, stdout 10 bytes, "
                "last: Compiling",
            )
            self.assertIn(
                "stdout -1 bytes, last: output unreadable",
                build._progress_line(10.0, 100.0, self.owner / "absent"),
            )


def table(rows):
    return SimpleNamespace(stdout="".join(row + "\n" for row in rows).encode())


class ProcessTree(Owned):
    def test_descendants_are_collected_from_one_table_read(self):
        rows = ["2 1", "3 2", "4 3", "5 1", "6 9", "x 2", "7", "8 2 extra", "1 4"]
        with patch.object(build.subprocess, "run", return_value=table(rows)) as run:
            self.assertEqual(build.process_tree(2), {2, 3, 4, 1, 5})
        self.assertEqual(run.call_args.args[0], ["ps", "-A", "-o", "pid=", "-o", "ppid="])
        self.assertIs(run.call_args.kwargs["check"], True)
        self.assertEqual(run.call_args.kwargs["timeout"], 10)
        with patch.object(build.subprocess, "run", return_value=table(["3 2"])):
            self.assertEqual(build.process_tree(9), {9})

    def test_signalling_a_vanished_process_is_not_a_failure(self):
        with patch.object(build.os, "kill", side_effect=ProcessLookupError):
            build._signal(1, signal.SIGKILL)
        with patch.object(build.os, "kill", side_effect=PermissionError):
            with self.assertRaises(PermissionError):
                build._signal(1, signal.SIGKILL)

    def kill(self, trees):
        sent, waits = [], []
        process = SimpleNamespace(pid=10, wait=lambda timeout: waits.append(timeout) or -9)
        answers = iter(trees)

        def walk(pid):
            self.assertEqual(pid, 10)
            answer = next(answers)
            if isinstance(answer, Exception):
                raise answer
            return answer

        with (
            patch.object(build, "process_tree", walk),
            patch.object(build, "_signal", lambda pid, number: sent.append((pid, number))),
        ):
            try:
                result = build.kill_process_tree(process)
            except OSError as error:
                result = error
        return sent, waits, result

    def test_every_member_is_stopped_before_any_is_killed(self):
        sent, waits, result = self.kill([{10, 11}, {10, 11, 12}, {10, 11, 12}])
        stops = [pid for pid, number in sent if number == signal.SIGSTOP]
        kills = [pid for pid, number in sent if number == signal.SIGKILL]
        self.assertEqual(sorted(stops), [10, 11, 12])
        self.assertEqual(sorted(kills), [10, 11, 12])
        self.assertEqual(
            [number for _, number in sent], [signal.SIGSTOP] * 3 + [signal.SIGKILL] * 3
        )
        self.assertEqual((waits, result), ([30], -9))

    def test_the_walk_is_bounded(self):
        sent, _, _ = self.kill([{pid} for pid in range(100, 300)])
        self.assertEqual(sum(number == signal.SIGSTOP for _, number in sent), 64)

    def test_a_failed_walk_still_kills_the_child(self):
        failure = OSError("table")
        sent, waits, result = self.kill([failure])
        self.assertEqual(sent, [(10, signal.SIGKILL)])
        self.assertIs(result, failure)
        self.assertEqual(waits, [])


class Waiting(Owned):
    def wait(self, clock, outcomes):
        """Run the wait loop against a scripted clock and child."""
        calls = []
        moments = iter(clock)
        answers = iter(outcomes)

        def child_wait(timeout):
            calls.append(timeout)
            answer = next(answers)
            if answer is None:
                raise subprocess.TimeoutExpired("child", timeout)
            return answer

        process = SimpleNamespace(wait=child_wait)
        with (
            patch.object(build.time, "monotonic", lambda: next(moments)),
            patch.object(build, "kill_process_tree", return_value=-9) as kill,
            patch.object(build, "_progress_line", return_value="progress"),
        ):
            result = build.wait_within_deadline(process, "p", 100.0, self.owner / "out")
        return result, calls, kill

    def test_child_that_ends_is_returned_without_a_kill(self):
        result, calls, kill = self.wait([0.0, 0.0], [3])
        self.assertEqual((result, calls), ((3, False), [30.0]))
        kill.assert_not_called()

    def test_wait_never_extends_past_the_deadline(self):
        result, calls, _ = self.wait([80.0, 80.0], [0])
        self.assertEqual(calls, [20.0])
        result, calls, _ = self.wait([99.995, 99.995], [0])
        self.assertEqual(calls, [0.01])

    def test_progress_is_reported_every_period(self):
        clock = [0.0, 0.0, 29.0, 29.0, 30.0, 30.0, 60.0, 60.0]
        result, calls, _ = self.wait(clock, [None, None, None, 0])
        self.assertEqual(result, (0, False))
        self.assertEqual(calls, [30.0, 1.0, 30.0, 30.0])
        self.assertEqual(self.log.getvalue(), "[native-phase] p: progress\n" * 2)

    def test_child_alive_at_the_deadline_is_killed(self):
        result, calls, kill = self.wait([10.0, 100.0], [])
        self.assertEqual((result, calls), ((-9, True), []))
        kill.assert_called_once()
        self.assertEqual(
            self.log.getvalue(),
            "[native-phase] p: calibration deadline reached after 90 s; killing its process tree\n",
        )


class RunPhase(Owned):
    def run_phase(self, script, name="p", seconds=60.0, cwd=None):
        args = [sys.executable, "-c", script]
        return build.run_phase(
            name, args, cwd or self.owner, self.owner, build.time.monotonic() + seconds
        )

    def refused(self, code, message, *args, **kwargs):
        with self.assertRaises(build.NativeBuildError) as caught:
            self.run_phase(*args, **kwargs)
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))

    def test_passed_child_retains_output_and_receipt(self):
        work = self.owner / "work"
        work.mkdir()
        record = self.run_phase(
            "import os,sys; print(os.getcwd()); sys.stderr.write('warn')", cwd=work
        )
        self.assertEqual(
            {key: record[key] for key in ("schema", "phase", "status", "exit_status")},
            {"schema": 1, "phase": "p", "status": "passed", "exit_status": 0},
        )
        self.assertTrue(0 <= record["elapsed_seconds"] < 60)
        self.assertNotIn("refusal", record)
        self.assertEqual(self.receipt("p"), record)
        self.assertEqual((self.owner / "p.stdout").read_text().strip(), str(work))
        self.assertEqual((self.owner / "p.stderr").read_text(), "warn")
        self.assertEqual((self.owner / "p.stdout").stat().st_mode & 0o777, 0o600)
        self.assertEqual((self.owner / "p.stderr").stat().st_mode & 0o777, 0o600)
        self.assertEqual(
            json.loads((self.owner / "p.begin.json").read_text()),
            {"schema": 1, "phase": "p", "status": "pending"},
        )
        lines = self.log.getvalue().splitlines()
        self.assertEqual(lines[0], "[native-phase] p: started")
        self.assertRegex(lines[1], r"^\[native-phase\] p: passed in \d+\.\d s$")

    def test_the_child_reads_no_input(self):
        with patch.object(build.subprocess, "Popen", wraps=subprocess.Popen) as popen:
            self.run_phase("import sys; sys.exit(len(sys.stdin.read()))")
        self.assertIs(popen.call_args.kwargs["stdin"], subprocess.DEVNULL)

    def test_failing_child_is_refused_and_recorded(self):
        self.refused("phase_failed", "Native phase exited unsuccessfully: p", "raise SystemExit(3)")
        record = self.receipt("p")
        self.assertEqual((record["status"], record["exit_status"]), ("failed", 3))

    def test_overrunning_child_is_killed_and_recorded(self):
        self.refused(
            "phase_deadline",
            "Native phase exceeded the calibration deadline and was killed: p",
            "import time; time.sleep(30)",
            seconds=0.5,
        )
        record = self.receipt("p")
        self.assertEqual(
            (record["status"], record["refusal"], record["exit_status"]),
            ("refused", "phase_deadline_killed", -9),
        )

    def test_child_ending_after_the_deadline_is_refused_not_passed(self):
        def late(process, name, deadline, output):
            process.wait()
            clock.value = deadline + 1
            return 0, False

        clock = SimpleNamespace(value=10.0)
        with (
            patch.object(build, "wait_within_deadline", late),
            patch.object(build.time, "monotonic", lambda: clock.value),
        ):
            with self.assertRaises(build.NativeBuildError) as caught:
                build.run_phase("p", [sys.executable, "-c", ""], self.owner, self.owner, 20.0)
        self.assertEqual(
            str(caught.exception), "Native phase completed after calibration deadline: p"
        )
        self.assertEqual(self.receipt("p")["status"], "refused")
        self.assertEqual(self.receipt("p")["elapsed_seconds"], 11.0)

    def test_child_ending_exactly_at_the_deadline_passes(self):
        def exact(process, name, deadline, output):
            process.wait()
            clock.value = deadline
            return 0, False

        clock = SimpleNamespace(value=10.0)
        with (
            patch.object(build, "wait_within_deadline", exact),
            patch.object(build.time, "monotonic", lambda: clock.value),
        ):
            record = build.run_phase("p", [sys.executable, "-c", ""], self.owner, self.owner, 20.0)
        self.assertEqual(record["status"], "passed")

    def test_each_retained_log_is_bounded(self):
        for name, script in (
            ("out", "print('x' * 9, end='')"),
            ("err", "import sys; sys.stderr.write('x' * 9)"),
        ):
            with patch.object(build, "MAX_LOG_BYTES", 8):
                self.refused(
                    "phase_log_limit",
                    "Native phase output exceeded its retained evidence bound",
                    script,
                    name=name,
                )
            with patch.object(build, "MAX_LOG_BYTES", 9):
                self.assertEqual(self.run_phase(script, name=name + "2")["status"], "passed")

    def test_child_that_cannot_start_is_recorded_as_refused_launch(self):
        with self.assertRaises(build.NativeBuildError) as caught:
            build.run_phase(
                "p",
                [str(self.owner / "absent")],
                self.owner,
                self.owner,
                build.time.monotonic() + 60,
            )
        self.assertEqual(
            (caught.exception.code, str(caught.exception)),
            ("phase_failed", "Native phase child acquisition failed: p"),
        )
        record = self.receipt("p")
        self.assertEqual(sorted(record), ["elapsed_seconds", "phase", "schema", "status"])
        self.assertEqual(record["status"], "launch_refused")

    def test_existing_evidence_refuses_the_launch_without_leaking_a_descriptor(self):
        (self.owner / "p.stderr").write_bytes(b"old")
        before = len(os.listdir("/dev/fd"))
        self.refused("phase_failed", "Native phase child acquisition failed: p", "")
        self.assertEqual(len(os.listdir("/dev/fd")), before)
        self.assertEqual((self.owner / "p.stderr").read_bytes(), b"old")


class Admission(Owned):
    """Both phase entry points refuse the same foreign names, directories and arguments."""

    def entries(self, name="p", args=("x",), cwd=None, deadline=None):
        cwd = self.owner if cwd is None else cwd
        deadline = build.time.monotonic() + 60 if deadline is None else deadline
        yield lambda: build.run_phase(name, list(args), cwd, self.owner, deadline)
        yield lambda: build.begin_phase(name, list(args), cwd, self.owner, deadline, self.fail)

    def refused(self, code, message, **options):
        for entry in self.entries(**options):
            with self.assertRaises(build.NativeBuildError) as caught:
                entry()
            self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))
        self.assertEqual(list(self.owner.glob("*.begin.json")), [])

    def test_phase_name_must_be_an_evidence_basename(self):
        for name in ("", "P", "1p", "a/b", "a" * 65, None, "a-b"):
            self.refused(
                "unsafe_path", "Phase name is not an ordinary evidence basename", name=name
            )

    def test_working_directory_stays_owned(self):
        outside = tempfile.TemporaryDirectory()
        self.addCleanup(outside.cleanup)
        link = self.owner / "link"
        link.symlink_to(outside.name)
        plain = self.owner / "file"
        plain.write_bytes(b"")
        missing = self.owner / "missing"
        others = (Path(outside.name).resolve(), Path("relative"), self.owner.parent)
        for cwd in (link, plain, missing, *others):
            self.refused("unsafe_path", "Phase working directory escapes ownership", cwd=cwd)

    def test_arguments_are_ordinary_strings(self):
        for args in ((), ("a\0",), (1,)):
            self.refused(
                "unsafe_path", "Phase child arguments are not exact ordinary strings", args=args
            )

    def test_elapsed_or_malformed_deadline(self):
        message = "Calibration deadline elapsed before child acquisition"
        with patch.object(build.time, "monotonic", return_value=50.0):
            for deadline in (50.0, 1.0, math.inf, True, "100"):
                self.refused("phase_deadline", message, deadline=deadline)


if __name__ == "__main__":
    unittest.main()
