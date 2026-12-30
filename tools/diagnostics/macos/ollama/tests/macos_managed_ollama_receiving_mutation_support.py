# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_mutation_support.py
"""Shared fixtures of the mutation tests of macos_managed_ollama_receiving.py."""

import io
from pathlib import Path
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner


class Temporary(unittest.TestCase):
    """Give each test its own private folder."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()

    def refuses(self, code, function, *arguments, **options):
        with self.assertRaises(RuntimeError) as caught:
            function(*arguments, **options)
        self.assertEqual(caught.exception.args, (code,))

    def receiver(self, **attributes):
        """A receiver without its filesystem construction."""
        value = owner.Receiver.__new__(owner.Receiver)
        value.receipt = {}
        value.daemon = None
        value.__dict__.update(attributes)
        return value


class Response(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *arguments):
        return False


if __name__ == "__main__":
    unittest.main()
