# tools/diagnostics/hs274/baseline/hs274_capture_edges_test.py
"""The smallest device identity is captured, and a capture client leaves no open pipe."""

import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from hs274_capture import MARKER, read_capture
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "session"))
import hs274_disconnect as disconnect


class SmallestIdentity(unittest.TestCase):
    def test_device_one_is_a_valid_capture(self):
        record = {
            "sequence": 1,
            "device": 1,
            "timestamp": 1,
            "value": 1,
            "has_page": True,
            "has_usage": True,
            "page": 7,
            "usage": 41,
            "rollover": False,
        }
        capture = {
            "coverage": "fixture_only",
            "seen": 1,
            "overflow": 0,
            "contention": 0,
            "records": [record],
        }
        read, rows = read_capture(MARKER + json.dumps(capture) + "\n", 1)
        self.assertEqual(read, capture)
        self.assertEqual([row["device"] for row in rows], [1])


class Pipe(unittest.TestCase):
    def test_both_ends_are_closed_after_the_client_failed(self):
        class Client:
            pid, returncode = 1, 1

            def __init__(self, command, stdout, stderr):
                stderr.write("Physical capture failed: Capture output disconnected\n")

            def wait(self, timeout):
                return self.returncode

            def poll(self):
                return self.returncode

        with tempfile.TemporaryDirectory() as directory:
            before = len(os.listdir("/dev/fd"))
            with patch.object(disconnect.subprocess, "Popen", Client):
                disconnect.disconnected_capture(["x"], Path(directory), {})
            self.assertEqual(len(os.listdir("/dev/fd")), before)


if __name__ == "__main__":
    unittest.main()
