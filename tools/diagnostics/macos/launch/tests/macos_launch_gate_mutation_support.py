# tools/diagnostics/macos/launch/tests/macos_launch_gate_mutation_support.py
"""Shared fixtures of the mutation tests of macos_launch_gate.py."""

from pathlib import Path
import subprocess
import tempfile
import unittest


done = subprocess.CompletedProcess


class Temporary(unittest.TestCase):
    """Give each test its own throwaway folder."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()


class Runner:
    """Record every command and answer it from a callable."""

    def __init__(self, answer=None):
        self.calls = []
        self.answer = answer or (lambda arguments: (0, "", ""))

    def __call__(self, arguments, **options):
        self.calls.append((list(arguments), options))
        code, stdout, stderr = self.answer(arguments)
        return done(arguments, code, stdout, stderr)


if __name__ == "__main__":
    unittest.main()
