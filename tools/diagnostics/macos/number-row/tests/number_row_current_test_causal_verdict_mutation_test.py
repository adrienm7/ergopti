# tools/diagnostics/macos/number-row/tests/number_row_current_test_causal_verdict_mutation_test.py
"""The producer omission and both XCTest transcript verdicts."""

import unittest
from types import SimpleNamespace

from number_row_current_test_causal_support import (
    MUTATED,
    ORIGINAL,
    TESTS,
    Controlled,
    core,
    sha,
    subject,
)

SEVEN = sorted(core.METHODS[:6] + (core.TARGET,))
TIS = {"complete": True, "count": 7, "methods": SEVEN}
SUITE = "Test Suite 'Selected tests' {} at NOW"
SUMMARY = "  Executed 12 tests, with {} ({} unexpected) in 0.1 seconds"


def identity(method):
    return f"Suite.{core.CLASS}.{method}"


ASSERTION = (
    f"/x/{core.CLASS}.swift:339: error: {identity(core.TARGET)} : "
    "XCTAssertThrowsError failed: did not throw error"
)


def transcript(positive):
    lines = [SUITE.format("started")]
    for method in core.METHODS:
        lines.append(f"Test Case '{identity(method)}' started.")
        failed = method == core.TARGET and not positive
        if failed:
            lines.append(ASSERTION)
        word = "failed" if failed else "passed"
        lines.append(f"Test Case '{identity(method)}' {word} (0.1 seconds).")
    lines.append(SUITE.format("passed" if positive else "failed"))
    lines.append(SUMMARY.format("0 failures" if positive else "1 failure", 0))
    return "\n".join(lines) + "\n"


RED, GREEN = transcript(False), transcript(True)


def case(method, state):
    return f"Test Case '{identity(method)}' {state}"


class Omission(Controlled):
    def test_proof_names_both_images(self):
        self.assertEqual(
            subject.verify_current_mutation(core, ORIGINAL, MUTATED, TESTS),
            {
                "original_producer_sha256": sha(ORIGINAL),
                "counterfactual_producer_sha256": sha(MUTATED),
                "historical_test_sha256": core.TEST_SHA,
                "test_sha256": sha(TESTS),
                "causal_assertion_line": 339,
                "image_role": "private-current-test-counterfactual-not-canonical-product",
                "counterfactual_git_blob": None,
            },
        )

    def refuses(self, message, original=ORIGINAL, changed=MUTATED, tests=TESTS):
        self.refused(message, subject.verify_current_mutation, core, original, changed, tests)

    def test_refuses_other_sources(self):
        message = "reviewed producer/current-test source required"
        self.refuses(message, original=ORIGINAL + b" ", changed=MUTATED + b" ")
        self.refuses(message, tests=TESTS + b" ")

    def test_refuses_any_other_omission(self):
        message = "sole permitted final-byte omission refused"
        self.refuses(message, changed=ORIGINAL)
        for original in (b"", core.NEEDLE * 2):
            self.patch(core, "PRODUCER_SHA", sha(original))
            self.refuses(
                message, original=original, changed=original.replace(core.NEEDLE, b"true", 1)
            )

    def test_refuses_another_census(self):
        tests = TESTS + b"func testExtra() {}\n"
        self.patch(subject, "CURRENT_TEST_SHA", sha(tests))
        self.refuses("independent twelve-case census refused", tests=tests)


class Diagnostics(unittest.TestCase):
    def test_recognizes_compiler_and_assertion_failures(self):
        for line in (
            "error: x",
            "  fatal error: x",
            "a.swift:1: error: x",
            "a.swift:12:34: ERROR: x",
            "a.swift:1: fatal  error: x",
            "swift: error: x",
            "swiftc: error: x",
            "swift-frontend: fatal error: x",
            "swift-driver: error: x",
            "  clang++: error: x",
            "clang: ERROR: x",
            "ld: error: x",
            "lld:error: x",
            "XCTAssertTrue failed",
        ):
            with self.subTest(line=line):
                self.assertIs(subject.failure_diagnostic(line), True)

    def test_ignores_source_context_and_ordinary_lines(self):
        for line in (
            " 12 | error: x",
            "12| XCTAssertTrue failed",
            "warning: error: later",
            "errors: x",
            "XCTAssertTrue passed",
            "test failed",
            "go: error: x",
        ):
            with self.subTest(line=line):
                self.assertIs(subject.failure_diagnostic(line), False)


class Verdict(Controlled):
    def setUp(self):
        super().setUp()
        self.receipt = {
            "complete": False,
            "passed": False,
            "failures": [core.TARGET],
            "expected_count": 12,
            "received_count": 12,
            "source_sha": sha(TESTS),
        }
        self.good = {
            "complete": True,
            "passed": True,
            "failures": [],
            "expected_count": 12,
            "received_count": 12,
            "source_sha": sha(TESTS),
        }
        self.calls = []

    def receiver(self, answer):
        def evaluate(*arguments):
            self.calls.append(arguments)
            return answer

        fake = SimpleNamespace(__file__=core.positive.__file__, evaluate=evaluate)
        self.patch(core, "positive", fake)

    def red(self, log=RED, swift=1, capture=0, tis=TIS, tis_exit=0, tests=TESTS):
        return subject.evaluate(core, tests, log, swift, capture, tis, tis_exit)

    def green(self, log=GREEN, swift=0, capture=0, tis=TIS, tis_exit=0, tests=TESTS):
        return subject.evaluate_positive(core, tests, log, swift, capture, tis, tis_exit)


class Counterfactual(Verdict):
    def test_receives_the_single_expected_red(self):
        self.receiver(self.receipt)
        for swift in (1, 255):
            result = self.red(RED.replace("\n", "\r\n"), swift=swift)
            self.assertEqual(
                result,
                {
                    "schema": 1,
                    "scope": "number-row-current-test-final-byte-single-omission",
                    "expected_red_received": True,
                    "causal_method": core.TARGET,
                    "causal_assertion_line": 339,
                    "current_test_sha256": sha(TESTS),
                    "historical_test_sha256": core.TEST_SHA,
                    "passed_case_count": 11,
                    "failed_case_count": 1,
                    "skipped_case_count": 0,
                    "swift_exit": swift,
                    "capture_exit": 0,
                    "original_positive_receipt": self.receipt,
                    "tis": TIS,
                    "image_role": "private-current-test-counterfactual-not-canonical-product",
                    "canonical_product_source_qualified": False,
                    "physical_keyboard_qualified": False,
                    "application_launch_qualified": False,
                },
            )
        self.assertEqual(self.calls[-1][1:], (RED.replace("\n", "\r\n"), core.CLASS, 255, 0))
        self.assertEqual(self.calls[-1][0], TESTS.decode())

    def test_accepts_the_assertion_with_a_trailing_dash(self):
        self.receiver(self.receipt)
        for suffix in (" -", " - "):
            self.red(RED.replace(ASSERTION, ASSERTION + suffix))

    def test_refuses_the_commands_and_sources(self):
        self.receiver(self.receipt)
        for swift in (0, 256, True, 1.0):
            with self.subTest(swift=swift):
                self.refused("actual Swift expected-red status refused", self.red, swift=swift)
        for changes in ({"capture": 1}, {"capture": False}, {"tis_exit": 1}, {"tis_exit": False}):
            with self.subTest(changes=changes):
                self.refused("capture or TIS decoder failed", self.red, **changes)
        self.refused("reviewed current test source changed", self.red, tests=TESTS + b" ")
        self.patch(core, "POSITIVE_SHA", "0" * 64)
        self.refused("original positive receiver changed", self.red)

    def test_refuses_broken_starts_and_terminals(self):
        self.receiver(self.receipt)
        first, second = core.METHODS[0], core.METHODS[1]
        self.refused(
            "overlapping XCTest start",
            self.red,
            RED.replace(
                case(first, "started."),
                case(first, "started.") + "\n" * 1 + case(second, "started."),
            ),
        )
        self.refused(
            "XCTest terminal without exact start",
            self.red,
            RED.replace(case(first, "passed"), case(second, "passed")),
        )

    def test_refuses_foreign_assertions(self):
        self.receiver(self.receipt)
        message = "unrelated or unbound XCTest assertion"
        other = identity(core.METHODS[0])
        for log in (
            RED + "error: x\n",
            RED.replace(ASSERTION, ASSERTION.replace(identity(core.TARGET), other)),
            RED.replace(ASSERTION + "\n", "") + ASSERTION + "\n",
            RED.replace(".swift:339:", ".swift:338:"),
        ):
            with self.subTest(log=log[-200:]):
                self.refused(message, self.red, log)

    def test_refuses_another_cohort(self):
        self.receiver(self.receipt)
        message = "exact eleven-pass one-fail cohort refused"
        first = core.METHODS[0]
        block = f"{case(first, 'started.')}\n{case(first, 'passed (0.1 seconds).')}\n"
        for log in (
            RED.replace(block, ""),
            RED.replace(block, block + block),
            RED.replace(case(first, "passed ("), case(first, "skipped (")),
            RED + case(first, "started.") + "\n",
        ):
            with self.subTest(log=log[:200]):
                self.refused(message, self.red, log)

    def test_refuses_another_suite_outcome_or_missing_assertion(self):
        self.receiver(self.receipt)
        message = "exact named causal assertion refused"
        for log in (
            RED.replace(ASSERTION + "\n", ""),
            RED.replace(ASSERTION, ASSERTION + "\n" + ASSERTION),
            RED.replace(SUITE.format("started") + "\n", ""),
            RED + SUITE.format("started") + "\n",
            RED.replace(SUITE.format("failed") + "\n", ""),
            RED + SUITE.format("failed") + "\n",
            RED + SUITE.format("passed") + "\n",
        ):
            with self.subTest(log=log[-200:]):
                self.refused(message, self.red, log)

    def test_refuses_contradictory_summaries(self):
        self.receiver(self.receipt)
        summary = SUMMARY.format("1 failure", 0)
        for log in (
            RED.replace(summary, ""),
            RED + SUMMARY.format("0 failures", 0) + "\n",
            RED + summary.replace("12", "11") + "\n",
            RED + SUMMARY.format("1 failure", 1) + "\n",
            RED + "Test Suite 'Other' passed at NOW\n",
        ):
            with self.subTest(log=log[-200:]):
                self.refused("contradictory XCTest suite summary", self.red, log)

    def test_refuses_incomplete_tis_closures(self):
        self.receiver(self.receipt)
        for tis in (
            None,
            {**TIS, "complete": 1},
            {**TIS, "count": 7.0},
            {**TIS, "count": 8},
            {**TIS, "methods": SEVEN[:-1]},
        ):
            with self.subTest(tis=tis):
                self.refused("seven exact TIS closures unavailable", self.red, tis=tis)

    def test_refuses_a_receiver_that_disagrees(self):
        for field, value in (
            ("complete", True),
            ("passed", True),
            ("failures", []),
            ("expected_count", 11),
            ("expected_count", 13),
            ("received_count", 11),
            ("received_count", 13),
            ("source_sha", "0" * 64),
        ):
            self.receiver({**self.receipt, field: value})
            with self.subTest(field=field, value=value):
                self.refused(
                    "original positive receiver did not refuse the actual current counterfactual",
                    self.red,
                )


class Positive(Verdict):
    def test_receives_twelve_passes(self):
        self.receiver(self.good)
        log = GREEN.replace("\n", "\r\n")
        self.assertEqual(
            self.green(log),
            {
                "schema": 1,
                "scope": "number-row-current-positive",
                "positive_received": True,
                "current_test_sha256": sha(TESTS),
                "passed_case_count": 12,
                "failed_case_count": 0,
                "skipped_case_count": 0,
                "original_positive_receipt": self.good,
                "tis": TIS,
                "canonical_product_source_qualified": False,
                "physical_keyboard_qualified": False,
                "application_launch_qualified": False,
            },
        )
        self.assertEqual(self.calls, [(TESTS.decode(), log, core.CLASS, 0, 0)])

    def test_refuses_the_commands_sources_and_tis(self):
        self.receiver(self.good)
        for changes in (
            {"swift": 1},
            {"swift": False},
            {"capture": 1},
            {"tis_exit": 1},
        ):
            with self.subTest(changes=changes):
                self.refused(
                    "actual successful positive command statuses required", self.green, **changes
                )
        for tis in (
            None,
            {**TIS, "complete": 1},
            {**TIS, "count": 7.0},
            {**TIS, "count": 8},
            {**TIS, "methods": SEVEN[:-1]},
        ):
            with self.subTest(tis=tis):
                self.refused("seven exact positive TIS closures unavailable", self.green, tis=tis)
        self.refused(
            "reviewed current positive test source changed", self.green, tests=TESTS + b" "
        )
        self.patch(core, "POSITIVE_SHA", "0" * 64)
        self.refused("original positive receiver changed", self.green)

    def test_refuses_failures_and_broken_cases(self):
        self.receiver(self.good)
        first, second = core.METHODS[0], core.METHODS[1]
        failure = "positive XCTest assertion, compiler or suite failure"
        self.refused(failure, self.green, GREEN + "error: x\n")
        self.refused(failure, self.green, GREEN + "Test Suite 'Other' failed at NOW\n")
        start = case(first, "started.")
        self.refused(
            "overlapping positive XCTest start",
            self.green,
            GREEN.replace(start, start + "\n" + case(second, "started.")),
        )
        message = "positive XCTest terminal without exact passed start"
        passed = case(first, "passed (")
        for log in (
            GREEN.replace(passed, case(second, "passed (")),
            GREEN.replace(passed, case(first, "skipped (")),
        ):
            self.refused(message, self.green, log)

    def test_refuses_another_transcript(self):
        self.receiver(self.good)
        first = core.METHODS[0]
        block = f"{case(first, 'started.')}\n{case(first, 'passed (0.1 seconds).')}\n"
        summary = SUMMARY.format("0 failures", 0)
        for log in (
            GREEN.replace(block, ""),
            GREEN.replace(block, block + block),
            GREEN + case(first, "started.") + "\n",
            GREEN.replace(SUITE.format("started") + "\n", ""),
            GREEN + SUITE.format("started") + "\n",
            GREEN + SUITE.format("passed") + "\n",
            GREEN.replace(SUITE.format("passed") + "\n", ""),
            GREEN.replace(summary, ""),
            GREEN + SUMMARY.format("1 failure", 0) + "\n",
        ):
            with self.subTest(log=log[-200:]):
                self.refused("exact twelve-pass positive transcript refused", self.green, log)

    def test_refuses_a_receiver_that_disagrees(self):
        for field, value in (
            ("complete", 1),
            ("passed", 1),
            ("expected_count", 11),
            ("expected_count", 13),
            ("received_count", 11),
            ("received_count", 13),
            ("failures", ["x"]),
            ("source_sha", "0" * 64),
        ):
            self.receiver({**self.good, field: value})
            with self.subTest(field=field, value=value):
                self.refused("original positive receiver refused actual current cohort", self.green)


if __name__ == "__main__":
    unittest.main()
