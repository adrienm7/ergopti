#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_current_network_causal_fake_git_test.py
"""The controls of number_row_current_network_causal.py, with Git in memory.

The imported cases run unchanged: only the Git processes are replaced, so one
run takes seconds. Their own files still check them against the real Git.
"""

import unittest

import number_row_current_network_causal_admission_mutation_test as admission
import number_row_current_network_causal_reasons_mutation_test as reasons
from number_row_causal_fake_git_support import faked

FakeAdmission = faked(admission.Admission)
FakeCommandLine = faked(admission.CommandLine)
FakeContract = faked(reasons.Contract)
FakeProjection = faked(reasons.Projection)
FakeRedirected = faked(reasons.Redirected)
FakePins = reasons.Pins


if __name__ == "__main__":
    unittest.main()
