# tools/diagnostics/macos/number-row/tests/number_row_current_test_causal_receiving_mutation_test.py
"""Run the current-fixture contract controls without their command-line receiving folder.

The controls name their scratch folder on the command line, which a plain test
run does not provide: without this module nothing runs them there.
"""

import tempfile
import unittest
from pathlib import Path

import test_number_row_current_test_causal as controls


class CurrentFixtureReceiving(controls.CurrentFixtureControls):
    """The inherited controls, with their receiving folder owned here.

    One folder per control: a runner that forks each case apart must not find
    the folder already removed by the previous one.
    """

    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        controls.RECEIVING = Path(scratch.name).resolve()
        super().setUp()


if __name__ == "__main__":
    unittest.main()
