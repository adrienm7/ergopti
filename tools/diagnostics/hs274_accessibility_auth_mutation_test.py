"""Pin the authentication command, admission verdict and receipts."""

from contextlib import contextmanager
from pathlib import Path
import subprocess
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import hs274_accessibility_auth as auth


class AuthMutationTests(unittest.TestCase):
    def authenticate(self, response, report):
        self.entered, self.accounts = [], []

        @contextmanager
        def account(output, state):
            self.accounts.append((output, state))
            yield "user", "secret"

        with (
            patch.dict("os.environ", {"RUNNER_TEMP": "/tmp/fixture", "KEEP": "1"}),
            patch.object(auth, "approval_account", account),
            patch.object(auth.subprocess, "run", side_effect=[response]) as self.run,
        ):
            with auth.authenticate_accessibility(report):
                self.entered.append(True)
        return report["hammerspoon_accessibility_authentication"]

    def response(self, code=0, stdout="authentication_submitted\n"):
        return SimpleNamespace(returncode=code, stdout=stdout, stderr="s")

    def test_confirmed_submission_admits_the_caller(self):
        report = {"hammerspoon_accessibility_authentication": {"earlier": True}}
        state = self.authenticate(self.response(), report)
        self.assertEqual(self.entered, [True])
        self.assertEqual(
            state,
            {"earlier": True, "exit": 0, "stdout": "authentication_submitted\n", "stderr": "s"},
        )
        self.assertEqual(self.accounts[0][0], Path("/tmp/fixture"))
        self.assertIs(self.accounts[0][1], state)
        arguments, options = self.run.call_args
        self.assertEqual(arguments[0], ["/usr/bin/osascript", "-e", auth.SCRIPT])
        environment = options.pop("env")
        self.assertEqual(options, {"capture_output": True, "text": True, "timeout": 10})
        self.assertEqual(environment["HS274_APPROVAL_USER"], "user")
        self.assertEqual(environment["HS274_APPROVAL_PASSWORD"], "secret")
        self.assertEqual(environment["KEEP"], "1")

    def test_unconfirmed_submission(self):
        for response in (self.response(1), self.response(0, "other")):
            with self.subTest(response):
                with self.assertRaisesRegex(
                    RuntimeError, "^Accessibility authentication was not confirmed$"
                ):
                    self.authenticate(response, {})
                self.assertEqual(self.entered, [])

    def test_timeout_message_and_cause(self):
        with self.assertRaises(RuntimeError) as failure:
            self.authenticate(subprocess.TimeoutExpired("osascript", 10), {})
        self.assertEqual(str(failure.exception), "Accessibility authentication timed out")
        self.assertTrue(failure.exception.__suppress_context__)


if __name__ == "__main__":
    unittest.main()
