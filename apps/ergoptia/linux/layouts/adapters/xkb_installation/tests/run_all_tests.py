"""Runner for the Ergopti XKB installer test suites.

Usage (from anywhere):

    python <xkb_installation folder>/tests/run_all_tests.py
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from checkout_paths import repo  # noqa: E402

if __name__ == "__main__":
    tests_dir = Path(__file__).resolve().parent
    contracts_dir = repo("ergoptia.linux", "tests", "unit", "layouts", "xkb_installation")
    suite = unittest.TestSuite()
    for folder in (tests_dir, contracts_dir):
        found = unittest.TestLoader().discover(start_dir=str(folder), top_level_dir=str(folder))
        if found.countTestCases() == 0:
            sys.exit(f"No test found in {folder}.")
        suite.addTests(found)
    runner = unittest.TextTestRunner(verbosity=2)
    result = runner.run(suite)
    sys.exit(0 if result.wasSuccessful() else 1)
