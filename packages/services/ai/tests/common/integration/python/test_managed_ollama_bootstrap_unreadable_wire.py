# packages/services/ai/tests/common/integration/python/test_managed_ollama_bootstrap_unreadable_wire.py

"""An unreadable session wire is refused as the session, not as the policy.

Root cause encoded: the JSON reader raises a policy refusal, which authenticate()
did not catch, so truncated or duplicate-keyed bytes named the wrong culprit.
"""

from pathlib import Path
import sys
import unittest

ADAPTERS = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"
sys.path.insert(0, str(ADAPTERS))
import managed_ollama_bootstrap as bootstrap  # noqa: E402

sys.path.remove(str(ADAPTERS))


class UnreadableWireTests(unittest.TestCase):
    def test_truncated_and_duplicate_keyed_wires_refuse_the_session(self):
        policy = bootstrap.BootstrapPolicy.__new__(bootstrap.BootstrapPolicy)
        policy.maximum_bytes = 4096
        for wire in (b"{", b'{"version":1,"version":1}'):
            with self.subTest(wire=wire):
                with self.assertRaises(bootstrap.BootstrapRefusal) as caught:
                    policy.authenticate(wire, b"session", "0" * 64)
                self.assertEqual(str(caught.exception), "session")


if __name__ == "__main__":
    unittest.main()
