"""The reused Apple silicon commit on the command line of the two-host staging."""

import contextlib
import io
import sys
import unittest
from unittest import mock

from mutation_support import HERE, load

TOOL = HERE / "stage-macos-managed-ollama-inputs.py"
INPUTS = load(TOOL, "managed_inputs_command_under_test")


class ReusedCommit(unittest.TestCase):
    def parsed(self, *extra):
        required = ["--inputs", "--source", "--official-archive", "--go", "--output"]
        arguments = [str(TOOL), "--release", "false", "--release-channel", "dev"]
        arguments += [item for name in required for item in (name, "/x")]
        seen = []
        with (
            mock.patch.object(sys, "argv", [*arguments, *extra]),
            mock.patch.object(INPUTS, "stage", seen.append),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            INPUTS.main()
        return seen[0]

    def test_no_commit_is_reused_unless_one_is_named(self):
        self.assertEqual(self.parsed().reused_arm64_commit, "")

    def test_the_named_commit_reaches_the_owner(self):
        options = self.parsed("--reused-arm64-commit", "a" * 40)
        self.assertEqual(options.reused_arm64_commit, "a" * 40)


if __name__ == "__main__":
    unittest.main()
