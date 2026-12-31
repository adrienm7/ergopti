#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_native_causal_fake_git_test.py
"""The Git-heavy controls of number_row_native_causal.py, with Git in memory.

The imported cases run unchanged: only the Git processes are replaced, so one
run takes seconds. Their own files still check them against the real Git.
"""

import unittest

import number_row_native_causal_mutation_test as inputs
import number_row_native_causal_projection_mutation_test as projection
import number_row_native_causal_receipt_mutation_test as receipt
from number_row_causal_fake_git_support import faked

FakeCurrentInputs = faked(inputs.CurrentInputs)
FakeProjections = faked(projection.Projections)
FakeUnpinned = faked(receipt.Unpinned)
FakeCommandLine = faked(receipt.CommandLine)


if __name__ == "__main__":
    unittest.main()
