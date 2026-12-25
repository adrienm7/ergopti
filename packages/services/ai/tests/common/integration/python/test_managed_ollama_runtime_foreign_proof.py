# packages/services/ai/tests/common/integration/python/test_managed_ollama_runtime_foreign_proof.py

"""A response proof that is not ASCII is refused, not raised through.

Root cause encoded: hmac.compare_digest raises TypeError on non-ASCII text, so
one listener answering such a header ended the search for the owner.
"""

from pathlib import Path
import sys
import unittest

ADAPTERS = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"
sys.path.insert(0, str(ADAPTERS))
import managed_ollama_runtime as runtime  # noqa: E402

sys.path.remove(str(ADAPTERS))


class ForeignProofTests(unittest.TestCase):
    def test_a_non_ascii_proof_header_is_a_session_refusal(self):
        session = {"token": "a" * 64}
        original = runtime.private_session
        runtime.private_session = lambda value: value
        try:
            with self.assertRaisesRegex(runtime.RuntimeRefusal, "session"):
                runtime.authenticated_receipt(
                    session, [("X-Ergopti-Native-Proof", "é" * 64)], b"{}", "challenge", None
                )
        finally:
            runtime.private_session = original


if __name__ == "__main__":
    unittest.main()
