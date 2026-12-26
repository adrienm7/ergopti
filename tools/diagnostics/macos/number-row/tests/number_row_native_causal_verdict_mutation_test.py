#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_native_causal_verdict_mutation_test.py
"""The expected-red verdict and the omission check of number_row_native_causal.py.

Every transcript is synthetic parser input, never native evidence.
"""

import re
import unittest
from pathlib import Path
from unittest import mock

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import number_row_native_causal as core
from number_row_causal_mutation_support import (
    AUXILIARY,
    CHANGED,
    CLASS,
    FIXTURES,
    NEEDLE,
    ORIGINAL,
    REMAP,
    SEVEN,
    TARGET,
    TESTS_SOURCE,
    XCTEST,
    Refusals,
    sha,
)


def red_log(methods=core.METHODS, line=321, tail="did not throw error", target=TARGET):
    rows = ["Test Suite 'Selected tests' started at t"]
    for method in methods:
        identity = f"{XCTEST}.{CLASS}.{method}"
        rows.append(f"Test Case '{identity}' started.")
        if method == target:
            rows.append(
                f"/x/{CLASS}.swift:{line}: error: {identity} : XCTAssertThrowsError failed: {tail}"
            )
        state = "failed" if method == target else "passed"
        rows.append(f"Test Case '{identity}' {state} (0.001 seconds).")
    rows += [
        "Test Suite 'Selected tests' failed at t",
        "\t Executed 12 tests, with 1 failure (0 unexpected) in 0.1 seconds",
    ]
    return "\n".join(rows) + "\n"


def closures(**changes):
    return {"complete": True, "count": 7, "methods": SEVEN, **changes}


class Verdict(Refusals):
    def evaluate(self, log=None, swift=1, capture=0, tis=None, tis_exit=0, source=TESTS_SOURCE):
        return core.evaluate(
            source,
            red_log() if log is None else log,
            swift,
            capture,
            closures() if tis is None else tis,
            tis_exit,
        )

    def test_the_complete_verdict(self):
        result = self.evaluate(swift=255)
        positive = result.pop("original_positive_receipt")
        self.assertEqual(
            (positive["passed"], positive["failures"], positive["scope"]), (False, [TARGET], CLASS)
        )
        self.assertEqual((positive["test_exit"], positive["capture_exit"]), (255, 0))
        self.assertEqual(
            result,
            {
                "schema": 1,
                "scope": "number-row-final-byte-single-omission",
                "expected_red_received": True,
                "causal_method": TARGET,
                "passed_case_count": 11,
                "failed_case_count": 1,
                "skipped_case_count": 0,
                "swift_exit": 255,
                "capture_exit": 0,
                "tis": closures(),
                "image_role": "private-counterfactual-not-canonical-product",
                "canonical_product_source_qualified": False,
                "physical_keyboard_qualified": False,
                "application_launch_qualified": False,
            },
        )

    def test_crlf_and_the_dash_suffix_are_read(self):
        log = red_log(tail="did not throw error - ").replace("\n", "\r\n")
        self.assertTrue(self.evaluate(log)["expected_red_received"])

    def test_the_pinned_identities(self):
        self.assertEqual(core.TARGET, TARGET)
        self.assertEqual(core.CLASS, CLASS)
        self.assertEqual(core.NEEDLE, NEEDLE)
        self.assertEqual(core.PRODUCER_SHA, sha(ORIGINAL))
        self.assertEqual(core.TEST_SHA, sha(TESTS_SOURCE))
        self.assertEqual(
            core.MANIFEST_SHA,
            sha((FIXTURES / "projection-manifest.original-c15.json.raw").read_bytes()),
        )
        self.assertEqual(core.POSITIVE_SHA, sha(Path(core.positive.__file__).read_bytes()))
        self.assertEqual(
            sorted(core.METHODS),
            sorted(m.decode() for m in re.findall(rb"\bfunc (test\w+)\(\)", TESTS_SOURCE)),
        )
        self.assertEqual(core.AUXILIARY_PATH, AUXILIARY)
        self.assertEqual(core.COMPOSABLE_AUXILIARY_PATHS, {AUXILIARY, *REMAP})
        self.assertEqual(core.SHA(b"x"), sha(b"x"))

    def test_the_transport_script_names_the_seven_fixtures(self):
        for method in SEVEN:
            self.assertIn(method + ": 'com.apple.keylayout.", core.TIS_SCRIPT)

    def test_a_changed_receiver_is_refused(self):
        with mock.patch.object(core, "POSITIVE_SHA", "0" * 64):
            self.refused("original positive receiver changed", self.evaluate)

    def test_statuses_are_real_integers_in_range(self):
        for swift in (0, 256, -1, True, "1", None):
            self.refused("actual Swift expected-red status refused", self.evaluate, swift=swift)
        for name in ("capture", "tis_exit"):
            for bad in (1, False, 0.0, None):
                self.refused("capture or TIS decoder failed", self.evaluate, **{name: bad})

    def test_another_test_source_is_refused(self):
        self.refused("original test source changed", self.evaluate, source=TESTS_SOURCE + b" ")

    def test_pairing_defects_are_refused(self):
        first, second = (f"{XCTEST}.{CLASS}.{m}" for m in core.METHODS[:2])
        log = red_log()
        overlapping = log.replace(
            f"Test Case '{first}' started.",
            f"Test Case '{first}' started.\nTest Case '{second}' started.",
        )
        self.refused("overlapping XCTest start", self.evaluate, overlapping)
        unpaired = log.replace(f"Test Case '{first}' started.\n", "")
        self.refused("XCTest terminal without exact start", self.evaluate, unpaired)

    def test_any_other_error_or_assertion_is_refused(self):
        message = "unrelated or unbound XCTest assertion"
        for line in (
            "x.swift:3:1: error: cannot find value",
            "something XCTAssertEqual failed here",
        ):
            self.refused(message, self.evaluate, line + "\n" + red_log())
        self.refused(message, self.evaluate, red_log(line=320))
        self.refused(message, self.evaluate, red_log(tail="threw"))
        other = f"{XCTEST}.{CLASS}.{core.METHODS[0]}"
        named = red_log().replace(f"error: {XCTEST}.{CLASS}.{TARGET} :", f"error: {other} :")
        self.refused(message, self.evaluate, named)
        assertion = next(row for row in red_log().splitlines() if "error:" in row)
        self.refused(message, self.evaluate, red_log() + assertion + "\n")

    def test_the_cohort_is_exactly_eleven_passes_and_the_target_failure(self):
        message = "exact eleven-pass one-fail cohort refused"
        last = f"{XCTEST}.{CLASS}.{core.METHODS[-2]}"
        self.refused(message, self.evaluate, red_log(core.METHODS[1:]))
        self.refused(message, self.evaluate, red_log((*core.METHODS, core.METHODS[0])))
        self.refused(
            message,
            self.evaluate,
            red_log().replace(f"'{last}' passed (", f"'{last}' skipped ("),
        )
        open_start = red_log() + f"Test Case '{last}' started.\n"
        self.refused(message, self.evaluate, open_start)

    def test_the_selected_suite_and_the_one_assertion_are_required(self):
        message = "exact named causal assertion refused"
        log = red_log()
        for changed in (
            log.replace("Test Suite 'Selected tests' started at t\n", ""),
            log.replace("Test Suite 'Selected tests' failed at t\n", ""),
            log + "Test Suite 'Selected tests' passed at t\n",
            log + "Test Suite 'Selected tests' started at t\n",
            log + "Test Suite 'Selected tests' failed at t\n",
            "\n".join(row for row in log.splitlines() if "error:" not in row),
        ):
            self.refused(message, self.evaluate, changed)

    def test_the_summaries_agree_and_no_suite_passed(self):
        message = "contradictory XCTest suite summary"
        log = red_log()
        summary = "\t Executed 12 tests, with 1 failure (0 unexpected) in 0.1 seconds\n"
        self.refused(message, self.evaluate, log.replace(summary, ""))
        self.refused(
            message, self.evaluate, log + "Executed 1 test, with 0 failures (0 unexpected)\n"
        )
        self.refused(message, self.evaluate, log + "Test Suite 'Other' passed at t\n")

    def test_seven_exact_closures_are_required(self):
        message = "seven exact TIS closures unavailable"
        for tis in (
            [],
            closures(complete=1),
            closures(count=6),
            closures(count=7.0),
            closures(methods=SEVEN[:6]),
        ):
            self.refused(message, self.evaluate, tis=tis)

    def test_the_positive_receiver_must_refuse_the_counterfactual_exactly(self):
        message = "original positive receiver unexpectedly admitted counterfactual"
        real = core.positive.evaluate(TESTS_SOURCE.decode(), red_log(), CLASS, 1, 0)
        for change in (
            {"complete": True},
            {"passed": True},
            {"failures": []},
            {"expected_count": 11},
            {"received_count": 11},
        ):
            with mock.patch.object(core.positive, "evaluate", return_value={**real, **change}):
                self.refused(message, self.evaluate)

    def test_both_identity_spellings_of_an_enrolled_method(self):
        method = core.METHODS[0]
        for text in (
            f"{CLASS}.{method}",
            f"Mod.{CLASS}.{method}",
            f"-[{CLASS} {method}]",
            f"-[Mod.{CLASS} {method}]",
        ):
            self.assertEqual(core.method_identity(text), method)
        for text in (f"Other.{method}", f"{CLASS}.testOther", f"-[Other {method}]"):
            self.refused("foreign XCTest identity", core.method_identity, text)


class Mutation(Refusals):
    def test_the_frozen_pair_is_described(self):
        self.assertEqual(
            core.verify_mutation(ORIGINAL, CHANGED, TESTS_SOURCE),
            {
                "original_producer_sha256": sha(ORIGINAL),
                "counterfactual_producer_sha256": sha(CHANGED),
                "test_sha256": sha(TESTS_SOURCE),
                "image_role": "private-counterfactual-not-canonical-product",
                "counterfactual_git_blob": None,
            },
        )

    def test_other_images_omissions_or_census_are_refused(self):
        unavailable = "original producer/test source unavailable"
        self.refused(unavailable, core.verify_mutation, ORIGINAL + b" ", CHANGED, TESTS_SOURCE)
        self.refused(unavailable, core.verify_mutation, ORIGINAL, CHANGED, TESTS_SOURCE + b" ")
        omission = "sole permitted final-byte omission refused"
        self.refused(omission, core.verify_mutation, ORIGINAL, CHANGED + b" ", TESTS_SOURCE)
        for original in (b"none", NEEDLE + NEEDLE):
            with mock.patch.object(core, "PRODUCER_SHA", sha(original)):
                changed = original.replace(NEEDLE, b"true", 1)
                self.refused(omission, core.verify_mutation, original, changed, TESTS_SOURCE)
        fewer = TESTS_SOURCE.replace(b"func " + TARGET.encode(), b"func helper")
        with mock.patch.object(core, "TEST_SHA", sha(fewer)):
            self.refused(
                "independent twelve-case census refused",
                core.verify_mutation,
                ORIGINAL,
                CHANGED,
                fewer,
            )


if __name__ == "__main__":
    unittest.main()
