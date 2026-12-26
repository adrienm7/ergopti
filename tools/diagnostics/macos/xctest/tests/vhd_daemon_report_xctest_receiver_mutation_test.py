#!/usr/bin/env python3
# tools/diagnostics/macos/xctest/tests/vhd_daemon_report_xctest_receiver_mutation_test.py
"""Catalogue, verdict and include closure boundaries of vhd_daemon_report_xctest_receiver.py."""

import contextlib
import io
import json
import subprocess
import unittest
from pathlib import Path
from typing import ClassVar
from unittest import mock

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import vhd_daemon_report_xctest_receiver as subject
from vhd_daemon_report_mutation_support import (
    NAMES,
    REQUIRED,
    SHA,
    VALUE,
    XCTEST,
    frame,
    judge,
    transcript,
)


class Catalogue(unittest.TestCase):
    def refused(self, value):
        with self.assertRaises(ValueError) as caught:
            subject.catalogue(json.dumps(value))
        self.assertEqual(str(caught.exception), "daemon-report receiving refused")

    def test_the_envelope_and_types_are_exact(self):
        for change in (
            {"schema": 2},
            {"schema": True},
            {"schema": 1.0},
            {"extra": 1},
            {"additional_cases": {}},
            {"additional_cases": [5]},
            {"additional_cases": [subject.CLASSES[0] + ".test"]},
            {"additional_cases": [subject.CLASSES[0] + ".testA.more"]},
        ):
            with self.subTest(change=change):
                self.refused({**VALUE, **change})

    def test_the_cases_are_listed_originals_first(self):
        added = subject.CLASSES[3] + ".testZ_1"
        value = {**VALUE, "additional_cases": [added]}
        self.assertEqual(subject.catalogue(json.dumps(value)), (*VALUE["original_cases"], added))

    def test_the_closed_constants(self):
        self.assertEqual(subject.MAX_LOG_BYTES, 33554432)
        self.assertEqual(subject.EXECUTION_SECONDS, 600)
        for name in subject.CLASSES:
            self.assertRegex(f"{XCTEST}.{name}/testA", subject.FILTER)
        self.assertNotRegex("OtherOwnedVirtualHIDDaemonReportTests", subject.FILTER)

    def test_both_case_spellings_need_a_test_method(self):
        for value in (
            "A.testB",
            f"{XCTEST}.A.testB",
            "-[A testB]",
            f"-[{XCTEST}.A testB]",
        ):
            self.assertEqual(subject.case_identity(value), "A.testB")
        for value in ("A.other", "Other.A.testB", "-[Other.A testB]"):
            with self.assertRaises(ValueError):
                subject.case_identity(value)


class SourceFrame(unittest.TestCase):
    def test_only_a_closed_frame_of_unique_hashed_files_is_valid(self):
        subject.valid_source_frame(frame(), SHA)
        row = frame()["files"][0]
        bad = [
            {**frame(), "extra": 1},
            {"head": SHA},
            {**frame(), "files": tuple(frame()["files"])},
            {**frame(), "files": frame()["files"] + [row]},
        ]
        for change in (
            {"blob": "b" * 39},
            {"sha256": "c" * 63},
            {"blob": 4},
            {"extra": "x"},
        ):
            value = frame()
            value["files"][0] = {**row, **change}
            bad.append(value)
        for missing in REQUIRED:
            value = frame()
            value["files"] = [r for r in value["files"] if r["path"] != missing]
            bad.append(value)
        for value in bad:
            with self.assertRaises(ValueError):
                subject.valid_source_frame(value, SHA)
        with self.assertRaises(ValueError):
            subject.valid_source_frame(frame(), "d" * 40)


class Judge(unittest.TestCase):
    def test_the_published_verdict_of_a_pass(self):
        self.assertEqual(
            judge(),
            {
                "schema": 1,
                "scope": "vhd-daemon-report-xctest",
                "passed": True,
                "reason": "exact-source-bound-cases-passed",
                "expected_count": len(NAMES),
                "received_count": len(NAMES),
                "swift_status": 0,
                "capture_status": 0,
                "retired": True,
                "architecture": "arm64",
                "source_sha": SHA,
                "wrapper_used": False,
                "helper_product_qualified": False,
                "sdk_qualified": False,
                "installation_qualified": False,
                "physical_qualified": False,
            },
        )

    def test_a_refusal_keeps_its_counts_and_says_why(self):
        result = judge(transcript(NAMES[1:], summary=transcript().decode().splitlines()[-1]))
        self.assertEqual(
            (result["passed"], result["reason"], result["received_count"]),
            (False, "evidence-refused", len(NAMES) - 1),
        )

    def test_the_log_bound_is_inclusive(self):
        log = transcript()
        padding = subject.MAX_LOG_BYTES - len(log)
        self.assertTrue(judge(b"x" * (padding - 1) + b"\n" + log)["passed"])
        self.assertFalse(judge(b"x" * padding + b"\n" + log)["passed"])

    def test_blank_lines_before_the_summary_are_allowed_but_other_lines_are_not(self):
        marker = b"passed at t\n\t Executed"
        self.assertTrue(
            judge(transcript().replace(marker, b"passed at t\n\n  \n\t Executed"))["passed"]
        )
        self.assertFalse(
            judge(transcript().replace(marker, b"passed at t\nnote\n\t Executed"))["passed"]
        )

    def test_the_summary_must_count_exactly_and_report_no_failure(self):
        for text in (
            f"Executed {len(NAMES)} tests, with 1 failure (0 unexpected) in 1.0 (1.1) seconds",
            f"Executed {len(NAMES) + 1} tests, with 0 failures (0 unexpected) in 1.0 (1.1) seconds",
        ):
            self.assertFalse(judge(transcript(summary=text))["passed"])

    def test_a_missing_summary_after_the_last_suite_line_is_refused(self):
        log = transcript()
        twice = log + b"Test Suite 'Selected tests' passed at t\n"
        self.assertFalse(judge(twice)["passed"])

    def test_stray_control_characters_are_refused(self):
        for extra in (b"a\rb\n", b"\x1b[0m\n"):
            self.assertFalse(judge(extra + transcript())["passed"])

    def test_no_row_may_precede_or_follow_the_selected_suite(self):
        lines = transcript().split(b"\n")
        self.assertFalse(judge(b"\n".join([lines[1], lines[2], lines[0], *lines[3:]]))["passed"])

    def test_fewer_than_thirty_two_or_repeated_expectations_are_refused(self):
        self.assertFalse(judge(transcript(NAMES[:31]), NAMES[:31])["passed"])
        self.assertTrue(judge(transcript(NAMES[:32]), NAMES[:32])["passed"])
        self.assertFalse(judge(transcript(NAMES[:32]), (*NAMES[:32], NAMES[0]))["passed"])

    def test_the_requested_commit_must_be_a_full_digest(self):
        self.assertFalse(
            judge(requested_sha="z" * 40, before=frame("z" * 40), after=frame("z" * 40))["passed"]
        )


class Includes(unittest.TestCase):
    PUBLIC = subject.PACKAGE + "/Sources/CPOSIXCompatibility/include"

    def test_every_compiler_suffix_is_followed_and_only_those(self):
        for suffix in (".c", ".h", ".cpp", ".hpp", ".m", ".mm", ".cc", ".hxx", ".CPP"):
            sources = {"d/a" + suffix: b'#include "b.h"\n', "d/b.h": b""}
            with self.subTest(suffix=suffix), self.assertRaises(ValueError):
                subject.quoted_include_closure(
                    {"d/a" + suffix: b'#include "absent.h"\n'}, self.missing
                )
            self.assertEqual(
                set(subject.quoted_include_closure(sources, self.missing)), set(sources)
            )
        ignored = {"d/a.swift": b'#include "absent.h"\n'}
        self.assertEqual(subject.quoted_include_closure(ignored, self.missing), ignored)

    @staticmethod
    def missing(name):
        raise FileNotFoundError(name)

    def closure(self, text, files=None):
        files = files or {}
        asked = []

        def read(name):
            asked.append(name)
            if name not in files:
                raise FileNotFoundError(name)
            return files[name]

        return set(subject.quoted_include_closure({"d/a.c": text}, read)), asked

    def test_comments_are_ignored_and_continuations_and_imports_followed(self):
        text = b'/*\n#include "no.h"\n*/\n// #include "no.h"\n  #  import \\\n"yes.h"\n'
        self.assertEqual(self.closure(text, {"d/yes.h": b""})[0], {"d/a.c", "d/yes.h"})

    def test_the_local_folder_wins_and_the_public_headers_are_the_fallback(self):
        files = {"d/x.h": b"local", self.PUBLIC + "/x.h": b"public"}
        self.assertEqual(self.closure(b'#include "x.h"\n', files)[1], ["d/x.h"])
        names, asked = self.closure(b'#include "y.h"\n', {self.PUBLIC + "/y.h": b""})
        self.assertEqual(asked, ["d/y.h", self.PUBLIC + "/y.h"])
        self.assertIn(self.PUBLIC + "/y.h", names)

    def test_absolute_backslashed_and_escaping_includes_are_refused(self):
        for include in (b"/etc/x.h", b"a\\\\b.h", b"../" * 2 + b"x.h", b"../" + b".."):
            with self.subTest(include=include), self.assertRaises(ValueError):
                subject.quoted_include_closure(
                    {"d/a.c": b'#include "' + include + b'"\n'}, lambda name: b""
                )


class CommandLine(unittest.TestCase):
    ARGV: ClassVar = ["x", "--source-sha", SHA, "--architecture", "arm64", "--output", "/o"]

    def run_main(self, argv=None, **options):
        output, errors = io.StringIO(), io.StringIO()
        with (
            mock.patch.object(subject.sys, "argv", argv or self.ARGV),
            mock.patch.object(subject, "receive", **options) as receive,
            contextlib.redirect_stdout(output),
            contextlib.redirect_stderr(errors),
        ):
            status = subject.main()
        return status, output.getvalue(), errors.getvalue(), receive

    def test_the_verdict_decides_the_status_and_line(self):
        status, output, _, receive = self.run_main(return_value={"passed": True})
        self.assertEqual((status, output), (0, "PASS exact daemon-report XCTest roster\n"))
        receive.assert_called_once_with(SHA, "arm64", Path("/o"))
        self.assertEqual(
            self.run_main(return_value={"passed": False})[:2],
            (1, "FAIL daemon-report XCTest receiving\n"),
        )

    def test_a_refused_prerequisite_returns_one(self):
        for error in (OSError, ValueError, RuntimeError, subprocess.SubprocessError):
            self.assertEqual(
                self.run_main(side_effect=error)[:3],
                (1, "", "Daemon-report XCTest prerequisites refused\n"),
            )

    def test_options_are_required_and_the_architecture_is_closed(self):
        for argv in (
            ["x", *self.ARGV[3:]],
            ["x", *self.ARGV[1:3], *self.ARGV[5:]],
            self.ARGV[:5],
            [*self.ARGV[:4], "amd64", *self.ARGV[5:]],
        ):
            with self.assertRaises(SystemExit):
                self.run_main(argv)
        self.assertEqual(
            self.run_main(
                [*self.ARGV[:4], "x86_64", *self.ARGV[5:]], return_value={"passed": True}
            )[0],
            0,
        )


if __name__ == "__main__":
    unittest.main()
