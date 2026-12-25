# packages/services/ai/tests/common/integration/python/test_managed_operation_receipt_fifo.py

"""A FIFO planted at the receipt path is refused at once.

Root cause encoded: the receipt was opened write-only without O_NONBLOCK, so a
FIFO with no reader blocked the open and the regular-file check never ran.
"""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ADAPTERS = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"

# The constructor runs in a child so a regression times out instead of hanging the run.
CHILD = """
import sys
sys.path.insert(0, sys.argv[1])
import managed_operation_receipt as receipt
try:
    receipt.ReservedReceipt(sys.argv[2])
except OSError:
    sys.exit(3)
sys.exit(0)
"""


class ReceiptFifoTests(unittest.TestCase):
    def test_a_fifo_without_a_reader_is_refused_without_waiting(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "receipt")
            os.mkfifo(path, 0o600)
            result = subprocess.run(
                [sys.executable, "-B", "-c", CHILD, str(ADAPTERS), path],
                timeout=20,
                capture_output=True,
            )
            self.assertEqual(result.returncode, 3, result.stderr)


if __name__ == "__main__":
    unittest.main()
