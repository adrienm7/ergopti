# packages/services/ai/tests/macos/unit/python/test_suspended_image_cancel_blocked.py

"""A pipe full at the first write still receives the whole cancellation."""

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from suspended_image_host import load_module, owner_path
finally:
    sys.path.pop(0)


OWNER = load_module("suspended_image_owner_blocked_cancel", owner_path())


class BlockedCancelTests(unittest.TestCase):
    def test_nothing_written_at_first_sends_every_byte_afterwards(self):
        sent = []
        owner = SimpleNamespace(
            process=SimpleNamespace(stdin=SimpleNamespace(fileno=lambda: -1)),
            _send=lambda data, deadline: sent.append(data),
            _close_stream=lambda name: sent.append(name),
        )
        with mock.patch.object(OWNER.os, "write", side_effect=BlockingIOError):
            OWNER.SuspendedImageOwner._request_cancel(owner, 0)
        self.assertEqual(sent, [b"CANCEL\n", "stdin"])


if __name__ == "__main__":
    unittest.main()
