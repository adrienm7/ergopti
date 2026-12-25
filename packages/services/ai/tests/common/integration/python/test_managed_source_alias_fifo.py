"""A FIFO planted where the source alias expects a file is opened at once.

Root cause encoded: the file was opened read-only without O_NONBLOCK, so a FIFO
with no writer blocked the admission before its type check could refuse it.
"""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ADAPTERS = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"

# The open runs in a child so a regression times out instead of hanging the run.
CHILD = """
import sys
from types import SimpleNamespace
sys.path.insert(0, sys.argv[1])
import managed_source_alias as alias
context = SimpleNamespace(progress=lambda: None, _fds={}, _snapshots={})
alias.AliasContext._open(context, "planted", sys.argv[2])
sys.exit(0)
"""


class AliasFifoTests(unittest.TestCase):
    def test_a_fifo_without_a_writer_does_not_block_the_open(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "planted")
            os.mkfifo(path, 0o600)
            result = subprocess.run(
                [sys.executable, "-B", "-c", CHILD, str(ADAPTERS), path],
                timeout=20,
                capture_output=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
