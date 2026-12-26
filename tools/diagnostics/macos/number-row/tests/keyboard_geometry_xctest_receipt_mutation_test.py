#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/keyboard_geometry_xctest_receipt_mutation_test.py
"""Pin each boundary and published field of keyboard_geometry_xctest_receipt.py."""

import contextlib
import hashlib
import io
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import keyboard_geometry_xctest_receipt as subject

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))

from repo_paths import PRODUCTS

CLASS = "KeyboardGeometryTests"
XCTEST = PRODUCTS["layout.display"] + "PlusTests"
NATIVE = "testActualNativeCarbonCanonicalAndOlderModels"
SOURCE = "func testOne() {}\n"
NATIVE_SOURCE = f"func {NATIVE}() {{}}\n"


def rows(name, status="passed", prefix=f"{XCTEST}."):
    identity = f"{prefix}{CLASS}.{name}"
    return f"Test Case '{identity}' started.\nTest Case '{identity}' {status} (0.001 seconds).\n"


def transcript(name="testOne", body="", status="passed", prefix=f"{XCTEST}."):
    return (
        "Test Suite 'Selected tests' started at t\n"
        + rows(name, status, prefix)
        + body
        + "Test Suite 'Selected tests' passed at t\n"
    )


def observation(ranges=2, size=10, elapsed=5, limit=11):
    return (
        f"KEYBOARD_GEOMETRY_OBSERVATION ranges={ranges} env_bytes={size} "
        f"elapsed_ns={elapsed} arg_max={limit} physical_qualified=false\n"
    )


def evaluate(source=SOURCE, log=None, test=0, capture=0):
    return subject.evaluate(source, transcript() if log is None else log, CLASS, test, capture)


class Evaluation(unittest.TestCase):
    """What one selected XCTest receipt says."""

    def test_a_complete_receipt_publishes_every_field(self):
        self.assertEqual(
            evaluate(),
            {
                "schema": 1,
                "scope": CLASS,
                "source_sha": hashlib.sha256(SOURCE.encode()).hexdigest(),
                "expected_count": 1,
                "received_count": 1,
                "failures": [],
                "test_exit": 0,
                "capture_exit": 0,
                "complete": True,
                "passed": True,
                "native_map_observation": None,
                "physical_keyboard_qualified": False,
                "application_launch_qualified": False,
            },
        )

    def test_an_empty_or_duplicated_inventory_is_refused(self):
        for source in ("", SOURCE + SOURCE):
            with self.subTest(source=source), self.assertRaises(ValueError) as caught:
                evaluate(source)
            self.assertEqual(str(caught.exception), "invalid expected method inventory")

    def test_the_class_may_be_written_without_its_module_and_with_crlf(self):
        self.assertTrue(evaluate(log=transcript(prefix="").replace("\n", "\r\n"))["passed"])

    def test_the_objective_c_spelling_is_read_with_and_without_its_module(self):
        for module in (f"{XCTEST}.", ""):
            identity = f"-[{module}{CLASS} testOne]"
            log = transcript().replace(f"{XCTEST}.{CLASS}.testOne", identity)
            self.assertEqual(evaluate(log=log)["received_count"], 1, module)
            self.assertTrue(evaluate(log=log)["passed"])

    def test_an_unregistered_start_or_terminal_row_is_not_complete(self):
        for line in rows("testMore").splitlines(keepends=True):
            log = transcript(body=line)
            self.assertFalse(evaluate(log=log)["complete"], line)

    def test_a_missing_start_or_terminal_of_a_registered_method_is_not_complete(self):
        for line in rows("testOne").splitlines(keepends=True):
            self.assertFalse(evaluate(log=transcript().replace(line, ""))["complete"], line)

    def test_a_foreign_class_is_refused(self):
        with self.assertRaises(ValueError) as caught:
            evaluate(log=transcript().replace(CLASS, "OtherTests"))
        self.assertEqual(str(caught.exception), "foreign XCTest class")

    def test_a_failed_or_skipped_method_is_listed(self):
        for status in ("failed", "skipped"):
            result = evaluate(log=transcript(status=status))
            self.assertEqual(result["failures"], ["testOne"])
            self.assertEqual(result["received_count"], 1)
            self.assertFalse(result["complete"])

    def test_the_selected_suite_must_start_and_pass_exactly_once(self):
        for line in (
            "Test Suite 'Selected tests' started at t\n",
            "Test Suite 'Selected tests' passed at t\n",
        ):
            for log in (transcript().replace(line, ""), transcript() + line):
                with self.subTest(log=log):
                    self.assertFalse(evaluate(log=log)["complete"])

    def test_each_exit_status_refuses_without_hiding_a_complete_transcript(self):
        for test, capture in ((1, 0), (0, 1)):
            result = evaluate(test=test, capture=capture)
            self.assertTrue(result["complete"])
            self.assertFalse(result["passed"])


class NativeObservation(unittest.TestCase):
    """The native map measurement is required, once, inside its bounds."""

    def judge(self, body):
        return evaluate(NATIVE_SOURCE, transcript(NATIVE, body))

    def test_values_at_the_edges_are_accepted(self):
        for ranges, size, elapsed, limit in (
            (1, 1, 0, 2),
            (32768, 10, 2**64 - 1, 11),
        ):
            result = self.judge(observation(ranges, size, elapsed, limit))
            self.assertTrue(result["passed"])
            self.assertEqual(
                result["native_map_observation"],
                {
                    "range_count": ranges,
                    "environment_bytes": size,
                    "elapsed_ns": elapsed,
                    "argument_limit": limit,
                },
            )

    def test_values_past_the_edges_are_refused(self):
        for values in (
            (0, 10, 5, 11),
            (32769, 10, 5, 11),
            (2, 0, 5, 11),
            (2, 11, 5, 11),
            (2, 10, 2**64, 11),
        ):
            with self.subTest(values=values):
                result = self.judge(observation(*values))
                self.assertFalse(result["complete"])
                self.assertIsNone(result["native_map_observation"])

    def test_a_missing_repeated_or_trailing_text_measurement_is_refused(self):
        for body in (
            "",
            observation() * 2,
            observation().replace("\n", " extra\n"),
            "x " + observation(),
        ):
            with self.subTest(body=body):
                self.assertFalse(self.judge(body)["complete"])

    def test_a_crlf_measurement_is_read(self):
        log = transcript(NATIVE, observation()).replace("\n", "\r\n")
        self.assertTrue(evaluate(NATIVE_SOURCE, log)["passed"])


class CommandLine(unittest.TestCase):
    """The receipt file and the exit status the workflow reads."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        (self.folder / "source").write_text(SOURCE, encoding="utf-8")
        (self.folder / "log").write_text(transcript(), encoding="utf-8")

    def run_main(self, *extra, source="source", log="log", test=0, capture=0):
        receipt = self.folder / f"receipt{len(list(self.folder.iterdir()))}"
        argv = [
            "x",
            "--class",
            CLASS,
            "--source",
            str(self.folder / source),
            "--log",
            str(self.folder / log),
            "--receipt",
            str(receipt),
            "--test-exit",
            str(test),
            "--capture-exit",
            str(capture),
        ]
        with mock.patch.object(subject.sys, "argv", argv):
            status = subject.main()
        text = receipt.read_text(encoding="utf-8")
        self.assertTrue(text.endswith("}\n"))
        self.receipt = receipt
        return status, json.loads(text)

    def test_a_pass_returns_zero_and_records_the_log_identity(self):
        status, receipt = self.run_main()
        data = (self.folder / "log").read_bytes()
        self.assertEqual(status, 0)
        self.assertTrue(receipt["passed"])
        self.assertEqual(receipt["log_bytes"], len(data))
        self.assertEqual(receipt["log_sha256"], hashlib.sha256(data).hexdigest())
        self.assertEqual(list(receipt), sorted(receipt))

    def test_a_refusal_returns_the_first_nonzero_status_or_one(self):
        self.assertEqual(self.run_main(test=7, capture=9)[0], 7)
        self.assertEqual(self.run_main(capture=9)[0], 9)
        (self.folder / "log").write_text("", encoding="utf-8")
        self.assertEqual(self.run_main()[0], 1)

    def test_an_unreadable_input_still_writes_a_refusal(self):
        status, receipt = self.run_main(log="absent", test=0, capture=3)
        self.assertEqual(status, 3)
        self.assertEqual(
            receipt,
            {
                "schema": 1,
                "scope": CLASS,
                "passed": False,
                "complete": False,
                "reason": "selected_receipt_unavailable",
                "test_exit": 0,
                "capture_exit": 3,
                "physical_keyboard_qualified": False,
                "application_launch_qualified": False,
            },
        )

    def test_an_undecodable_or_invalid_source_is_refused(self):
        (self.folder / "bad").write_bytes(b"\xff")
        (self.folder / "empty").write_bytes(b"")
        for name in ("bad", "empty"):
            self.assertEqual(
                self.run_main(source=name)[1]["reason"], "selected_receipt_unavailable"
            )

    def test_an_existing_receipt_is_never_overwritten(self):
        self.run_main()
        argv = [
            "x", "--class", CLASS, "--source", str(self.folder / "source"),
            "--log", str(self.folder / "log"), "--receipt", str(self.receipt),
            "--test-exit", "0", "--capture-exit", "0",
        ]  # fmt: skip
        with mock.patch.object(subject.sys, "argv", argv), self.assertRaises(FileExistsError):
            subject.main()

    def test_every_option_is_required(self):
        pairs = [
            ("--class", CLASS),
            ("--source", str(self.folder / "source")),
            ("--log", str(self.folder / "log")),
            ("--receipt", str(self.folder / "never")),
            ("--test-exit", "0"),
            ("--capture-exit", "0"),
        ]
        for missing, _ in pairs:
            argv = ["x"] + [word for pair in pairs if pair[0] != missing for word in pair]
            with (
                mock.patch.object(subject.sys, "argv", argv),
                contextlib.redirect_stderr(io.StringIO()),
                self.assertRaises(SystemExit) as caught,
            ):
                subject.main()
            self.assertEqual(caught.exception.code, 2, missing)
        self.assertFalse((self.folder / "never").exists())

    def test_the_script_exits_with_the_receipt_status(self):
        receipt = self.folder / "script-receipt"
        result = subprocess.run(
            [
                sys.executable, "-B", subject.__file__, "--class", CLASS,
                "--source", str(self.folder / "source"), "--log", str(self.folder / "log"),
                "--receipt", str(receipt), "--test-exit", "6", "--capture-exit", "0",
            ],
            capture_output=True,
            check=False,
            timeout=60,
        )  # fmt: skip
        self.assertEqual(result.returncode, 6)
        self.assertEqual(json.loads(receipt.read_text())["test_exit"], 6)


if __name__ == "__main__":
    unittest.main()
