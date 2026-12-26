"""Run the temporary approval account lifecycle against a fake directory service."""

from contextlib import redirect_stdout
import io
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import hs274_accounts as accounts

NAME = "hs274_abc"
PASSWORD = "Hs274!tok"


class Directory:
    """Answer dscl, sysadminctl and dseditgroup from an in-memory user table."""

    def __init__(self):
        self.users = ["root"]
        self.commands = []
        self.home = None
        self.member = "yes hs274_abc is a member of admin\n"
        self.create = self.delete = True

    def __call__(self, command, password):
        self.commands.append(command)
        self.passwords = password
        if command[:3] == ["dscl", ".", "-list"]:
            return "".join(user + "\n" for user in self.users)
        if "-addUser" in command:
            self.home = command[command.index("-home") + 1]
            if self.create:
                self.users.append(NAME)
        if "-read" in command:
            return f"NFSHomeDirectory: {self.home}\n"
        if "-deleteUser" in command and self.delete:
            self.users.remove(NAME)
        return self.member if command[0] == "dseditgroup" else ""


class AccountCommandMutationTests(unittest.TestCase):
    def run_command(self, answer):
        with patch.object(accounts.subprocess, "run", side_effect=[answer]) as run:
            self.run_mock = run
            return accounts.account_command(["dscl"], "secret")

    def test_success_returns_stdout_with_bounded_options(self):
        answer = SimpleNamespace(returncode=0, stdout="out", stderr="")
        self.assertEqual(self.run_command(answer), "out")
        self.assertEqual(
            self.run_mock.call_args.kwargs,
            {"capture_output": True, "text": True, "timeout": 30, "check": False},
        )

    def test_failure_is_redacted_and_bounded(self):
        answer = SimpleNamespace(returncode=2, stdout="secret tail", stderr="x" * 2000 + "secret ")
        with self.assertRaises(RuntimeError) as failure:
            self.run_command(answer)
        detail = ("x" * 2000 + "<redacted> <redacted> tail")[-1200:]
        self.assertEqual(
            str(failure.exception), f"Temporary approval account command failed (2): {detail}"
        )

    def test_timeout_hides_the_command(self):
        with self.assertRaises(RuntimeError) as failure:
            self.run_command(subprocess.TimeoutExpired(["secret"], 30))
        self.assertEqual(str(failure.exception), "Temporary approval account command timed out")
        self.assertTrue(failure.exception.__suppress_context__)


class AccountLifecycleMutationTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.output = Path(directory.name).resolve()
        self.directory = Directory()
        self.report = {}
        self.printed = io.StringIO()

    def own(self, platform="darwin", actions="true", output=None, body=None):
        environment = {"GITHUB_ACTIONS": actions, "RUNNER_TEMP": str(self.output)}
        with (
            patch.dict("os.environ", environment),
            patch.object(accounts.sys, "platform", platform),
            patch.object(accounts.secrets, "token_hex", lambda size: "abc" if size == 6 else "bad"),
            patch.object(
                accounts.secrets, "token_urlsafe", lambda size: "tok" if size == 24 else "bad"
            ),
            patch.object(accounts, "account_command", self.directory),
            redirect_stdout(self.printed),
        ):
            with accounts.approval_account(output or self.output, self.report) as owned:
                if body:
                    body()
                return owned

    def test_full_lifecycle(self):
        def body():
            self.assertEqual(
                self.report,
                {
                    "approval_account_name": NAME,
                    "approval_account_verified": True,
                    "approval_account_removed": False,
                },
            )

        self.assertEqual(self.own(body=body), (NAME, PASSWORD))
        self.assertEqual(self.printed.getvalue(), f"::add-mask::{PASSWORD}\n")
        home = str(self.output / ("hs274-approval-home-" + NAME))
        listing = ["dscl", ".", "-list", "/Users"]
        read = ["dscl", ".", "-read", "/Users/" + NAME, "NFSHomeDirectory"]
        add = ["sudo", "-n", "sysadminctl", "-addUser", NAME, "-fullName", "HS274 CI Approval"]
        add += ["-password", PASSWORD, "-home", home, "-admin"]
        self.assertEqual(
            self.directory.commands,
            [
                listing,
                add,
                listing,
                read,
                ["dseditgroup", "-o", "checkmember", "-m", NAME, "admin"],
                ["dscl", ".", "-authonly", NAME, PASSWORD],
                listing,
                read,
                ["sudo", "-n", "sysadminctl", "-deleteUser", NAME, "-keepHome"],
                listing,
            ],
        )
        self.assertEqual(self.directory.passwords, PASSWORD)
        self.assertEqual(
            self.report,
            {
                "approval_account_name": NAME,
                "approval_account_verified": True,
                "approval_account_removed": True,
                "approval_home_retained_until_runner_disposal": True,
            },
        )

    def test_mask_is_flushed_before_any_command(self):
        events = []

        class Stream(io.StringIO):
            def flush(self):
                events.append("flush")

        def command(arguments, password):
            events.append("command")
            return self.directory(arguments, password)

        self.printed = Stream()
        with patch.object(accounts, "account_command", command):
            environment = {"GITHUB_ACTIONS": "true", "RUNNER_TEMP": str(self.output)}
            with (
                patch.dict("os.environ", environment),
                patch.object(accounts.sys, "platform", "darwin"),
                patch.object(accounts.secrets, "token_hex", return_value="abc"),
                redirect_stdout(self.printed),
            ):
                with accounts.approval_account(self.output, self.report):
                    pass
        self.assertEqual(events[0], "flush")

    def assert_refused(self, message, **options):
        with self.assertRaisesRegex(RuntimeError, "^" + message + "$"):
            self.own(**options)

    def test_host_requirements(self):
        message = "Temporary approval accounts require a disposable macOS Actions runner"
        self.assert_refused(message, platform="linux")
        self.assert_refused(message, actions="false")
        self.assert_refused(
            "Approval account home must belong to the current runner temporary directory",
            output=self.output / "other",
        )
        self.assertEqual(self.directory.commands, [])

    def test_preexisting_identity_is_never_adopted(self):
        message = "Temporary approval account or home already exists"
        home = self.output / ("hs274-approval-home-" + NAME)
        self.directory.users.append(NAME)
        self.assert_refused(message)
        self.directory.users.remove(NAME)
        home.mkdir()
        self.assert_refused(message)
        home.rmdir()
        home.symlink_to(self.output / "absent")
        self.assert_refused(message)
        self.assertFalse(any("-deleteUser" in c for c in self.directory.commands))
        self.assertEqual(self.report, {})

    def test_uncreated_account(self):
        self.directory.create = False
        self.assert_refused("Temporary approval account was not created")
        self.assertFalse(self.report["approval_account_verified"])
        self.assertTrue(self.report["approval_account_removed"])

    def test_non_administrator_is_removed(self):
        self.directory.member = "no yes \n"
        self.assert_refused("Temporary approval account is not an administrator")
        self.assertNotIn(NAME, self.directory.users)
        self.assertFalse(self.report["approval_account_verified"])

    def test_foreign_home_is_not_deleted(self):
        class Foreign(Directory):
            def __call__(self, command, password):
                answer = super().__call__(command, password)
                return "NFSHomeDirectory: /Users/x\n" if "-read" in command else answer

        self.directory = Foreign()
        self.assert_refused("Cannot prove ownership of temporary approval account")
        self.assertIn(NAME, self.directory.users)
        self.assertFalse(self.report["approval_account_removed"])

    def test_failed_deletion_is_reported(self):
        self.directory.delete = False
        self.assert_refused("Temporary approval account cleanup did not complete")
        self.assertFalse(self.report["approval_account_removed"])


if __name__ == "__main__":
    unittest.main()
