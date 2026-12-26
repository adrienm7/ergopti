#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/input_source_xctest_isolation_mutation_test.py
"""Pin process retirement, per-method receipts and statuses of input_source_xctest_isolation.py.

Signals, processes and Swift are fakes: no native process group is touched.
"""

import contextlib
import hashlib
import io
import json
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import ClassVar
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import input_source_xctest_isolation as subject

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))

from repo_paths import PRODUCTS

Timeout = subject.subprocess.TimeoutExpired
XCTEST = PRODUCTS["layout.display"] + "PlusTests"


class Clock:
    """Monotonic time that moves only when the code sleeps."""

    def __init__(self):
        self.now, self.sleeps = 100.0, []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds


class Group:
    """A process group that disappears after a chosen number of signals."""

    def __init__(self, dies_on=None, refuse=None, gone=None, lasts=0.0, clock=None):
        self.sent, self.dies_on, self.refuse, self.gone = [], dies_on, refuse, gone
        self.lasts, self.clock, self.died_at = lasts, clock, None

    def killpg(self, identifier, requested):
        assert identifier == 41
        if requested == 0:
            if self.died_at is not None and self.clock.now >= self.died_at:
                raise ProcessLookupError
            return
        self.sent.append(requested)
        if requested == self.refuse:
            raise PermissionError
        if requested == self.gone:
            raise ProcessLookupError
        if requested == self.dies_on:
            self.died_at = self.clock.now + self.lasts


class Groups(unittest.TestCase):
    def under(self, group, clock):
        return (
            mock.patch.object(subject.os, "killpg", group.killpg),
            mock.patch.object(subject.time, "monotonic", clock.monotonic),
            mock.patch.object(subject.time, "sleep", clock.sleep),
        )

    def retire(self, **options):
        clock = Clock()
        group = Group(clock=clock, **options)
        patches = self.under(group, clock)
        with patches[0], patches[1], patches[2]:
            return subject.retire_group(41), group.sent, clock

    def test_liveness_follows_the_signal_zero_answer(self):
        for error, alive in ((None, True), (ProcessLookupError, False), (PermissionError, True)):
            with mock.patch.object(subject.os, "killpg", side_effect=error) as kill:
                self.assertIs(subject.group_alive(41), alive)
            kill.assert_called_once_with(41, 0)

    def test_an_absent_group_is_retired_without_a_signal(self):
        with mock.patch.object(subject.os, "killpg", side_effect=ProcessLookupError) as kill:
            self.assertIs(subject.retire_group(41), True)
        self.assertEqual(kill.call_args_list, [mock.call(41, 0)])

    def test_term_is_enough_when_the_group_leaves_during_the_grace(self):
        retired, sent, clock = self.retire(dies_on=signal.SIGTERM, lasts=0.02)
        self.assertEqual((retired, sent), (True, [signal.SIGTERM]))
        self.assertEqual(clock.sleeps[0], 0.01)

    def test_kill_follows_a_half_second_of_grace(self):
        retired, sent, clock = self.retire(dies_on=signal.SIGKILL)
        self.assertEqual((retired, sent), (True, [signal.SIGTERM, signal.SIGKILL]))
        self.assertAlmostEqual(sum(clock.sleeps), 0.5, delta=0.011)

    def test_a_group_that_survives_both_is_not_retired_after_one_second(self):
        retired, sent, clock = self.retire()
        self.assertEqual((retired, sent), (False, [signal.SIGTERM, signal.SIGKILL]))
        self.assertAlmostEqual(sum(clock.sleeps), 1.0, delta=0.021)

    def test_a_group_leaving_after_the_last_grace_is_still_seen(self):
        retired, _, _ = self.retire(dies_on=signal.SIGKILL, lasts=0.4999999)
        self.assertIs(retired, True)

    def test_a_vanished_group_is_retired_and_a_refused_signal_is_not(self):
        self.assertEqual(self.retire(gone=signal.SIGTERM)[:2], (True, [signal.SIGTERM]))
        self.assertEqual(self.retire(refuse=signal.SIGTERM)[:2], (False, [signal.SIGTERM]))


class Grace(unittest.TestCase):
    def test_the_grace_ends_at_its_deadline_not_after_it(self):
        # Quarter seconds are exact, so the clock lands on the deadline itself.
        now, sleeps = [0.0], []

        def sleep(seconds):
            sleeps.append(seconds)
            now[0] += 0.25

        with (
            mock.patch.object(subject, "group_alive", return_value=True),
            mock.patch.object(subject.os, "killpg"),
            mock.patch.object(subject.time, "monotonic", lambda: now[0]),
            mock.patch.object(subject.time, "sleep", sleep),
        ):
            self.assertFalse(subject.retire_group(41))
        self.assertEqual(sleeps, [0.01] * 4)


class Receipt(unittest.TestCase):
    def test_both_identities_are_published_under_their_own_names(self):
        source = "func testA() {}\nfunc testB() {}\n"
        result = subject.selected_receipt(source, passing_log("C", "testA"), "C", "testA", 0, 0)
        self.assertEqual(result["selected_method"], "testA")
        self.assertEqual(result["source_sha"], hashlib.sha256(source.encode()).hexdigest())
        self.assertEqual(
            result["selection_metadata_sha"],
            hashlib.sha256(b"func testA() {}\n").hexdigest(),
        )
        for bad in ("func testB() {}", source + "func testA() {}"):
            with self.assertRaises(ValueError) as caught:
                subject.selected_receipt(bad, "", "C", "testA", 0, 0)
            self.assertEqual(str(caught.exception), "selected method unavailable")


class Child(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.log = Path(folder.name) / "log"

    def child(self, waits, *, alive=False, retired=True, kill=None):
        process = mock.Mock(pid=41)
        process.wait.side_effect = waits
        with (
            mock.patch.object(subject.subprocess, "Popen", return_value=process) as spawn,
            mock.patch.object(subject.os, "killpg", side_effect=kill) as sent,
            mock.patch.object(subject, "group_alive", return_value=alive),
            mock.patch.object(subject, "retire_group", return_value=retired) as retire,
        ):
            try:
                outcome = subject.run_child(["swift"], self.log)
            except subject.NativeChildRetirementError as error:
                outcome = (error.native_exit, error.retired, str(error))
        self.spawn, self.sent, self.retire, self.process = spawn, sent, retire, process
        return outcome

    def test_the_native_exit_is_returned_and_output_is_captured_together(self):
        self.assertEqual(self.child([3]), (3, 0))
        options = self.spawn.call_args.kwargs
        self.assertEqual(options["stderr"], subject.subprocess.STDOUT)
        self.assertEqual(options["stdout"].name, str(self.log))
        self.assertIs(options["start_new_session"], True)
        self.retire.assert_not_called()
        self.sent.assert_not_called()

    def test_an_existing_transcript_is_never_reused(self):
        self.log.write_text("old")
        with self.assertRaises(FileExistsError):
            self.child([0])

    def test_descendants_left_behind_are_reported_with_their_retirement(self):
        for retired in (True, False):
            self.log.unlink(missing_ok=True)
            self.assertEqual(
                self.child([0], alive=True, retired=retired),
                (0, retired, "unexpected native process descendants"),
            )
            self.retire.assert_called_once_with(41)

    def test_a_timeout_terminates_then_reaps(self):
        self.assertEqual(self.child([Timeout("swift", 120), 0]), (124, 0))
        self.assertEqual(self.sent.call_args_list, [mock.call(41, signal.SIGTERM)])
        self.retire.assert_called_once_with(41)

    def test_a_parent_that_only_leaves_after_kill_is_still_reaped_within_bounds(self):
        waits = [Timeout("swift", 120), Timeout("swift", 5), 0]
        self.assertEqual(self.child(waits), (124, 0))
        self.assertEqual(
            self.sent.call_args_list,
            [mock.call(41, signal.SIGTERM), mock.call(41, signal.SIGKILL)],
        )
        self.assertEqual(
            self.process.wait.call_args_list,
            [mock.call(timeout=120), mock.call(timeout=5), mock.call(timeout=5)],
        )

    def test_a_tool_that_cannot_start_is_127(self):
        with mock.patch.object(subject.subprocess, "Popen", side_effect=OSError):
            self.assertEqual(subject.run_child(["swift"], self.log), (127, 0))

    def test_a_refused_signal_or_an_unreaped_parent_or_group_is_unconfirmed(self):
        refused = (124, False, "unexpected native process descendants")
        self.assertEqual(self.child([Timeout("swift", 120), 0], kill=PermissionError), refused)
        self.log.unlink()
        waits = [Timeout("swift", 120), Timeout("swift", 5), Timeout("swift", 5)]
        self.assertEqual(self.child(waits), refused)
        self.retire.assert_not_called()
        self.log.unlink()
        self.assertEqual(self.child([Timeout("swift", 120), 0], retired=False), refused)


SOURCE_SIZES = {
    "NativeInputSourceSelectionTests": 4,
    "InputSourceSelectionWorkerTests": 7,
    "InputSourceUpgradeWorkerTests": 8,
    "EmbeddedFatalReportTests": 11,
}
LOCALIZATION = [
    "testCatalogInterpolationPreservesLiteralPlaceholdersInArguments",
    "testLocalizedRuntimeAlertPreservesPlaceholderTextInItsComponent",
]


def declarations(classname):
    """Controlled Swift declarations with the real census size."""
    names = [f"testCase{index}" for index in range(SOURCE_SIZES[classname])]
    if classname == "EmbeddedFatalReportTests":
        names[: len(LOCALIZATION)] = LOCALIZATION
    return names


def passing_log(classname, method):
    identity = f"{XCTEST}.{classname}.{method}"
    return (
        "Test Suite 'Selected tests' started at t\n"
        f"Test Case '{identity}' started.\nTest Case '{identity}' passed (0.1 seconds).\n"
        "Test Suite 'Selected tests' passed at t\n"
    )


class Run(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.evidence = Path(folder.name)
        for classname in SOURCE_SIZES:
            source = "".join(f"func {name}() {{}}\n" for name in declarations(classname))
            (self.evidence / f"{classname}.swift").write_text(source, encoding="utf-8")
        self.commands = []

    def run_phase(self, behaviour=None, phase="forward"):
        def child(command, transcript):
            self.commands.append(command)
            classname, method = command[-1][len("(^|[.])") : -1].split("[/.]")
            text = passing_log(classname, method)
            transcript.write_text(text, encoding="utf-8")
            if behaviour:
                return behaviour(len(self.commands), transcript)
            return 0, 0

        class Stream(io.StringIO):
            def flush(inner):
                inner.flushed.append(inner.getvalue().count("\n"))

        Stream.flushed = []
        output = Stream()
        with (
            mock.patch.object(subject, "run_child", side_effect=child),
            contextlib.redirect_stdout(output),
        ):
            status = subject.run(self.evidence, Path("pkg"), Path("scratch"), phase)
        self.output = output.getvalue().splitlines()
        self.flushed = list(Stream.flushed)
        destination = self.evidence / f"isolated-{phase}"
        self.summary = json.loads((destination / "summary.json").read_text())
        self.receipts = sorted(p for p in destination.glob("*.json") if p.name != "summary.json")
        for receipt in [*self.receipts, destination / "summary.json"]:
            text = receipt.read_text()
            self.assertTrue(text.endswith("}\n"), receipt.name)
            self.assertEqual(list(json.loads(text)), sorted(json.loads(text)), receipt.name)
        return status

    def test_the_census_is_twenty_one_methods_from_four_classes(self):
        cases = subject.inventory(self.evidence)
        self.assertEqual(
            [name for name, _, _ in cases],
            ["NativeInputSourceSelectionTests"] * 4
            + ["InputSourceSelectionWorkerTests"] * 7
            + ["InputSourceUpgradeWorkerTests"] * 8
            + ["EmbeddedFatalReportTests"] * 2,
        )
        self.assertEqual([m for _, m, _ in cases][-2:], LOCALIZATION)

    def test_a_drifted_census_is_named(self):
        path = self.evidence / "NativeInputSourceSelectionTests.swift"
        original = path.read_text()
        for changed in (
            original + "func testMore() {}",
            original + "func testCase0() {}",
            original.replace("testCase1", "testCase0"),
        ):
            path.write_text(changed)
            with self.assertRaises(ValueError) as caught:
                subject.inventory(self.evidence)
            self.assertEqual(str(caught.exception), "owned source census changed")
        path.write_text(original)
        fatal = self.evidence / "EmbeddedFatalReportTests.swift"
        fatal.write_text(fatal.read_text().replace(LOCALIZATION[1], "testForeign"))
        with self.assertRaises(ValueError) as caught:
            subject.inventory(self.evidence)
        self.assertEqual(str(caught.exception), "owned method unavailable")

    def test_each_method_runs_alone_and_leaves_a_complete_receipt(self):
        self.assertEqual(self.run_phase(), 0)
        first = self.commands[0]
        self.assertEqual(
            first,
            [
                "swift",
                "test",
                "--package-path",
                "pkg",
                "--scratch-path",
                "scratch",
                "--filter",
                "(^|[.])NativeInputSourceSelectionTests[/.]testCase0$",
            ],
        )
        self.assertEqual(self.receipts[0].name, "01-NativeInputSourceSelectionTests.testCase0.json")
        self.assertEqual(self.receipts[-1].name[:3], "21-")
        receipt = json.loads(self.receipts[0].read_text())
        log = self.receipts[0].with_suffix(".log")
        source = (self.evidence / "NativeInputSourceSelectionTests.swift").read_bytes()
        self.assertEqual(receipt["phase"], "forward")
        self.assertEqual(receipt["selected_method"], "testCase0")
        self.assertEqual(receipt["source_sha"], hashlib.sha256(source).hexdigest())
        self.assertEqual(receipt["log_bytes"], len(log.read_bytes()))
        self.assertEqual(receipt["log_sha256"], hashlib.sha256(log.read_bytes()).hexdigest())
        self.assertEqual(
            self.output[0], "forward NativeInputSourceSelectionTests.testCase0 passed=True"
        )
        self.assertEqual(
            {k: self.summary[k] for k in ("phase", "expected_count", "received_count", "passed")},
            {"phase": "forward", "expected_count": 21, "received_count": 21, "passed": True},
        )
        self.assertEqual(self.summary["order"][0], "NativeInputSourceSelectionTests.testCase0")
        self.assertFalse((self.evidence / "isolation-retirement-refused.json").exists())
        # Each progress line is flushed as soon as it is written.
        self.assertEqual(self.flushed[:3], [1, 2, 3])

    def test_the_reverse_phase_runs_the_same_methods_backwards(self):
        self.run_phase()
        forward = list(self.summary["order"])
        self.assertEqual(self.run_phase(phase="reverse"), 0)
        self.assertEqual(self.summary["order"], forward[::-1])
        self.assertEqual(self.summary["phase"], "reverse")

    def test_a_standing_retirement_marker_blocks_the_phase(self):
        (self.evidence / "isolation-retirement-refused.json").write_text("{}")
        with mock.patch.object(subject, "run_child", side_effect=AssertionError):
            self.assertEqual(subject.run(self.evidence, Path("p"), Path("s"), "forward"), 75)
        self.assertFalse((self.evidence / "isolated-forward").exists())

    def test_a_single_failing_method_makes_the_phase_fail(self):
        def behaviour(index, transcript):
            return (1 if index == 5 else 0), 0

        self.assertEqual(self.run_phase(behaviour), 1)
        self.assertEqual(self.summary["received_count"], 21)
        self.assertFalse(self.summary["passed"])

    def test_confirmed_descendant_retirement_fails_but_continues(self):
        def behaviour(index, transcript):
            if index == 1:
                raise subject.NativeChildRetirementError(3, True)
            return 0, 0

        self.assertEqual(self.run_phase(behaviour), 1)
        self.assertEqual(len(self.commands), 21)
        receipt = json.loads(self.receipts[0].read_text())
        self.assertEqual(
            {k: receipt[k] for k in ("scope", "selected_method", "passed", "test_exit")},
            {
                "scope": "NativeInputSourceSelectionTests",
                "selected_method": "testCase0",
                "passed": False,
                "test_exit": 3,
            },
        )
        self.assertEqual(receipt["capture_exit"], 0)
        source = (self.evidence / "NativeInputSourceSelectionTests.swift").read_bytes()
        self.assertEqual(receipt["source_sha"], hashlib.sha256(source).hexdigest())
        self.assertEqual(receipt["reason"], "unexpected_native_descendants")
        self.assertIs(receipt["retirement_confirmed"], True)
        self.assertFalse((self.evidence / "isolation-retirement-refused.json").exists())

    def test_unconfirmed_retirement_stops_and_leaves_its_marker(self):
        def behaviour(index, transcript):
            raise subject.NativeChildRetirementError(0, False)

        self.assertEqual(self.run_phase(behaviour), 75)
        self.assertEqual(len(self.commands), 1)
        marker = json.loads((self.evidence / "isolation-retirement-refused.json").read_text())
        self.assertIs(marker["retirement_confirmed"], False)

    def test_an_undecodable_or_foreign_transcript_is_a_refusal_of_that_method(self):
        def behaviour(index, transcript):
            if index == 1:
                transcript.write_bytes(b"\xff")
                return 4, 5
            if index == 2:
                transcript.write_text("Test Case 'Other.testX' started.\n")
            return 0, 0

        self.assertEqual(self.run_phase(behaviour), 1)
        first = json.loads(self.receipts[0].read_text())
        self.assertEqual(
            (first["passed"], first["test_exit"], first["capture_exit"]), (False, 4, 5)
        )
        self.assertEqual(first["selected_method"], "testCase0")
        self.assertEqual(first["scope"], "NativeInputSourceSelectionTests")
        self.assertFalse(json.loads(self.receipts[1].read_text())["passed"])


class CommandLine(unittest.TestCase):
    ARGV: ClassVar = [
        "x",
        "--evidence",
        "e",
        "--package-path",
        "p",
        "--scratch-path",
        "s",
        "--phase",
    ]

    def test_the_four_options_reach_run(self):
        for phase in ("forward", "reverse"):
            with (
                mock.patch.object(subject.sys, "argv", [*self.ARGV, phase]),
                mock.patch.object(subject, "run", return_value=75) as run,
            ):
                self.assertEqual(subject.main(), 75)
            run.assert_called_once_with(Path("e"), Path("p"), Path("s"), phase)

    def test_an_expected_failure_returns_one(self):
        for error in (OSError, ValueError, Timeout("swift", 1)):
            with (
                mock.patch.object(subject.sys, "argv", [*self.ARGV, "forward"]),
                mock.patch.object(subject, "run", side_effect=error),
            ):
                self.assertEqual(subject.main(), 1)

    def test_the_script_exits_with_the_status_of_the_run(self):
        result = subprocess.run(
            [sys.executable, "-B", subject.__file__, "--evidence", "/nonexistent",
             "--package-path", "p", "--scratch-path", "s", "--phase", "forward"],
            capture_output=True,
            check=False,
            timeout=60,
        )  # fmt: skip
        self.assertEqual(result.returncode, 1, result.stderr)

    def test_each_option_is_required_and_the_phase_is_closed(self):
        full = [*self.ARGV, "forward"]
        broken = [full[:at] + full[at + 2 :] for at in (1, 3, 5, 7)] + [[*self.ARGV, "sideways"]]
        for argv in broken:
            with (
                mock.patch.object(subject.sys, "argv", argv),
                contextlib.redirect_stderr(io.StringIO()),
                self.assertRaises(SystemExit) as caught,
            ):
                subject.main()
            self.assertEqual(caught.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
