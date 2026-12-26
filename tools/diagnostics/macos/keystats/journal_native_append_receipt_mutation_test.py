#!/usr/bin/env python3
# tools/diagnostics/macos/keystats/journal_native_append_receipt_mutation_test.py
"""Check the limit bookkeeping of journal_native_append_receipt.py without a native child.

The kernel boundary (prlimit) is a fake; the native replays are not run here.
"""

import contextlib
import io
import json
import re
import runpy
import subprocess
import sys
import unittest
from unittest import mock

import journal_native_append_receipt as subject

resource = subject.resource
INFINITY = resource.RLIM_INFINITY
BOOTSTRAP_FIELDS = (
    "fault_mode", "raw_rows", "duration_ms", "outbox_empty", "header_bytes", "failed_write",
    "failed_close", "canonical_absent_after_refusal", "journal_absent_after_refusal",
    "retry_initialized", "native_limit_changes",
)  # fmt: skip
APPEND_FIELDS = (
    "fault_mode", "raw_rows", "aggregate_app_time_ms", "duration_ms", "rows_before_recovery",
    "append_streams", "native_limit_changes",
)  # fmt: skip


def exactly(message):
    return "^" + re.escape(message) + "$"


class Kernel:
    """One child's file-size limit, as prlimit reads and writes it."""

    def __init__(self, soft=INFINITY, hard=INFINITY, ignore_writes=False):
        self.limits = (soft, hard)
        self.ignore_writes = ignore_writes

    def __call__(self, pid, which, new=None):
        assert which == resource.RLIMIT_FSIZE
        previous = self.limits
        if new is not None and not self.ignore_writes:
            self.limits = new
        return previous


class Limits(unittest.TestCase):
    """The fault lowers the soft limit only, and gives the original back."""

    def setUp(self):
        patch = mock.patch.dict(subject.NativeLimitControl.original, {}, clear=True)
        patch.start()
        self.addCleanup(patch.stop)

    def under(self, kernel):
        return mock.patch.object(resource, "prlimit", kernel, create=True)

    def test_the_soft_limit_is_lowered_and_then_restored(self):
        for soft, hard, limit in ((INFINITY, INFINITY, 10), (100, 200, 99), (INFINITY, 50, 50)):
            kernel = Kernel(soft, hard)
            with self.under(kernel):
                subject.NativeLimitControl.set_limit(7, limit)
                self.assertEqual(kernel.limits, (limit, hard))
                self.assertEqual(subject.NativeLimitControl.original, {7: (soft, hard)})
                subject.NativeLimitControl.restore_limit(7)
            self.assertEqual(kernel.limits, (soft, hard))
            self.assertEqual(subject.NativeLimitControl.original, {})

    def test_a_second_fault_on_the_same_child_is_refused(self):
        with self.under(Kernel()):
            subject.NativeLimitControl.set_limit(7, 10)
            with self.assertRaisesRegex(
                AssertionError, exactly("native child already owns a size-limit receipt")
            ):
                subject.NativeLimitControl.set_limit(7, 5)
            subject.NativeLimitControl.set_limit(8, 5)

    def test_a_fault_that_would_not_lower_the_soft_limit_is_refused(self):
        kernel = Kernel(100, INFINITY)
        with (
            self.under(kernel),
            self.assertRaisesRegex(
                AssertionError, exactly("native fault must lower the child's soft limit")
            ),
        ):
            subject.NativeLimitControl.set_limit(7, 100)
        self.assertEqual(kernel.limits, (100, INFINITY))

    def test_a_fault_above_the_hard_limit_is_refused(self):
        kernel = Kernel(INFINITY, 20)
        with (
            self.under(kernel),
            self.assertRaisesRegex(
                AssertionError, exactly("requested native fault exceeds the child's hard limit")
            ),
        ):
            subject.NativeLimitControl.set_limit(7, 21)
        self.assertEqual(kernel.limits, (INFINITY, 20))

    def test_a_limit_the_kernel_did_not_apply_is_not_trusted(self):
        with (
            self.under(Kernel(ignore_writes=True)),
            self.assertRaisesRegex(
                AssertionError, exactly("native size fault was not established")
            ),
        ):
            subject.NativeLimitControl.set_limit(7, 10)

    def test_a_restoration_the_kernel_did_not_apply_keeps_the_receipt(self):
        kernel = Kernel()
        with self.under(kernel):
            subject.NativeLimitControl.set_limit(7, 10)
            kernel.ignore_writes = True
            with self.assertRaisesRegex(
                AssertionError, exactly("native child's original limits were not restored")
            ):
                subject.NativeLimitControl.restore_limit(7)
        self.assertEqual(subject.NativeLimitControl.original, {7: (INFINITY, INFINITY)})

    def test_the_file_size_signal_is_ignored(self):
        with mock.patch.object(subject.signal, "signal") as install:
            subject.NativeLimitControl.ignore_signal()
        install.assert_called_once_with(subject.signal.SIGXFSZ, subject.signal.SIG_IGN)


class NativeReceipts(unittest.TestCase):
    """The two native controls print exactly their receipt fields and leave no debt."""

    def run_control(self, name, replayer, fields, *, limits=None, debt=None, prlimit=True):
        replayed = []

        class Fake:
            def replay(self, mode, control):
                replayed.append((mode, control))
                if debt:
                    control.original[debt] = (1, 1)
                return {field: f"<{field}>" for field in fields} | {"private": "kept out"}

        reads = iter(limits or [(1, 2), (1, 2)])
        output = io.StringIO()
        case = subject.NativeJournalAppendReceiptTests(name)
        result = unittest.TestResult()
        with (
            mock.patch.object(subject, replayer, Fake),
            mock.patch.object(resource, "getrlimit", lambda which: next(reads)),
            mock.patch.object(resource, "prlimit", Kernel() if prlimit else None, create=True),
            mock.patch.dict(subject.NativeLimitControl.original, {}, clear=True),
            contextlib.redirect_stdout(output),
        ):
            case.run(result)
        return result, replayed, output.getvalue()

    CONTROLS = (
        (
            "test_actual_native_bootstrap_close_refusal_then_retry",
            "LedgerBootstrapTests",
            BOOTSTRAP_FIELDS,
            "NATIVE_LEDGER_BOOTSTRAP_RECEIPT ",
        ),
        (
            "test_actual_native_short_write_counts_one_event_and_duration",
            "JournalAppendReceiptTests",
            APPEND_FIELDS,
            "NATIVE_JOURNAL_APPEND_RECEIPT ",
        ),
    )

    def test_each_control_prints_its_own_receipt(self):
        for name, replayer, fields, label in self.CONTROLS:
            result, replayed, output = self.run_control(name, replayer, fields)
            self.assertTrue(result.wasSuccessful(), result.failures + result.errors)
            self.assertEqual(replayed, [("native", subject.NativeLimitControl)])
            self.assertTrue(output.startswith(label))
            self.assertEqual(
                json.loads(output.removeprefix(label)), {field: f"<{field}>" for field in fields}
            )

    def test_each_refusal_says_what_was_missing(self):
        bootstrap, append = self.CONTROLS
        for control, options, message in (
            (bootstrap, {"prlimit": False}, "native prlimit boundary required"),
            (bootstrap, {"debt": 9}, "the native child's exact limit receipt must settle"),
            (
                append,
                {"prlimit": False},
                "The Common Linux native control requires resource.prlimit",
            ),
            (append, {"debt": 9}, "the native child must restore its exact original limit receipt"),
        ):
            result, _, _ = self.run_control(*control[:3], **options)
            self.assertIn(message + "\n", result.failures[0][1].replace(" : ", "\n"))

    def test_the_script_selects_only_the_native_controls(self):
        listed = subprocess.run(
            [sys.executable, "-B", subject.__file__, "--help"],
            capture_output=True,
            check=False,
            timeout=60,
        )
        self.assertEqual(listed.returncode, 0)
        with mock.patch.object(unittest, "main") as main:
            runpy.run_path(subject.__file__, run_name="__main__")
        main.assert_called_once_with(defaultTest="NativeJournalAppendReceiptTests")

    def test_a_changed_parent_limit_a_debt_or_no_prlimit_fails_the_control(self):
        for name, replayer, fields, _ in self.CONTROLS:
            for options in ({"limits": [(1, 2), (1, 3)]}, {"debt": 9}, {"prlimit": False}):
                with self.subTest(name=name, options=options):
                    result, _, output = self.run_control(name, replayer, fields, **options)
                    self.assertFalse(result.wasSuccessful())
                    self.assertEqual(output, "")


if __name__ == "__main__":
    unittest.main()
