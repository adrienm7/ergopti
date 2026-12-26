#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_helper_registration_mutation_test.py
"""Pin every admission, command and refusal of the guardian registration gate.

launchctl and the helper executable are a fake job table at the subprocess
boundary. Each refusal is produced by exactly one wrong reply, so dropping any
single condition changes the verdict or its message.
"""

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS

APP = PRODUCTS["app.file_stem"]
SLUG = PRODUCTS["app.folder"]
DNS = PRODUCTS["reverse_dns"]

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

SOURCE = Path(__file__).resolve().parents[1] / "macos_helper_registration.py"
SPEC = importlib.util.spec_from_file_location("macos_helper_registration", SOURCE)
registration = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(registration)

PRINT, BOOTOUT = "/bin/launchctl print", "/bin/launchctl bootout"
REGISTER = "--register-remap-guardian"
UNREGISTER = "--unregister-remap-guardian"
STATUS = "--remap-guardian-status"


class Launchd:
    """A job table whose Nth reply of one kind may be overridden."""

    def __init__(self, inode):
        self.inode = inode
        self.registered = False
        self.calls = []
        self.replies = {}
        self.counts = {}

    def override(self, kind, occurrence, **reply):
        self.replies[(kind, occurrence)] = reply

    def __call__(self, command, **options):
        self.calls.append((command, options))
        if command[0] == "/bin/launchctl":
            kind = " ".join(command[:2])
        else:
            kind = command[1]
        self.counts[kind] = self.counts.get(kind, 0) + 1
        code, out, err = 0, "", ""
        if kind == PRINT:
            code = 0 if self.registered else 113
        elif kind == BOOTOUT:
            self.registered = False
        elif options["env"]["ERGOPTI_LAUNCHER_INODE"] != str(self.inode):
            code = 64
        elif kind == REGISTER:
            self.registered, out = True, "ready\n"
        elif kind == STATUS:
            out = "ready\n"
        elif kind == UNREGISTER:
            self.registered, out = False, "unregistered\n"
        reply = self.replies.get((kind, self.counts[kind]), {})
        if "raises" in reply:
            raise OSError(reply["raises"])
        if "registered" in reply:
            self.registered = reply["registered"]
        return SimpleNamespace(
            returncode=reply.get("code", code),
            stdout=reply.get("out", out),
            stderr=reply.get("err", err),
        )


class Observation(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.app = self.root / "A.app"
        self.executable = self.app / f"Contents/MacOS/{APP}"
        self.executable.parent.mkdir(parents=True)
        self.executable.write_bytes(b"x")
        self.output = self.root / "receipt.json"
        self.launchd = Launchd(self.executable.stat().st_ino)

    def observe(self, platform="darwin", runner="github-hosted"):
        with (
            mock.patch.object(registration.sys, "platform", platform),
            mock.patch.object(registration.subprocess, "run", self.launchd),
            mock.patch.dict(os.environ, {"RUNNER_ENVIRONMENT": runner}),
        ):
            return registration.observe(str(self.app), str(self.output))

    def receipt(self):
        return json.loads(self.output.read_bytes())

    def test_success_receipt_and_exact_commands(self):
        returned = self.observe()
        ready = {"exit": 0, "stdout": "ready\n", "stderr": ""}
        refused = {"exit": 64, "stdout": "", "stderr": ""}
        gone = {"exit": 0, "stdout": "unregistered\n", "stderr": ""}
        expected = {
            "kind": "native-helper-registration",
            "full_git_bootstrap_verified": False,
            "initial_job_status": 113,
            "rejected": refused,
            "registered": ready,
            "observed": ready,
            "repeated": ready,
            "rejected_unregister": refused,
            "job_status_after_rejected_unregister": 0,
            "unregistered": gone,
            "job_status_after_unregister": 113,
            "repeated_unregister": gone,
            "job_status_after_repeated_unregister": 113,
            "unregistration_verified": True,
            "final_job_status": 113,
            "job_absent_after_cleanup": True,
            "cleanup_errors": [],
        }
        self.assertEqual(returned, expected)
        self.assertEqual(self.output.read_bytes(), (json.dumps(expected, indent=2) + "\n").encode())
        label = f"gui/{os.getuid()}/{DNS}.{SLUG}.remap-guardian"
        info = self.executable.stat()
        for command, options in self.launchd.calls:
            environment = options.pop("env", None)
            if command[0] == "/bin/launchctl":
                self.assertEqual(command, ["/bin/launchctl", "print", label])
                self.assertEqual(options, {"capture_output": True, "text": True, "timeout": 10})
                continue
            self.assertEqual(command[0], str(self.executable))
            self.assertEqual(options, {"capture_output": True, "text": True, "timeout": 15})
            self.assertEqual(environment["ERGOPTI_LAUNCHER_EXECUTABLE"], str(self.executable))
            self.assertEqual(environment["ERGOPTI_LAUNCHER_DEVICE"], str(info.st_dev))
            self.assertIn(
                environment["ERGOPTI_LAUNCHER_INODE"], (str(info.st_ino), str(info.st_ino + 1))
            )
        self.assertNotIn(BOOTOUT, self.launchd.counts)

    def test_both_developer_adhoc_replies_are_ready(self):
        adhoc = "ready\ndeveloper_adhoc_legacy_only\n"
        self.launchd.override(REGISTER, 2, out=adhoc)
        self.launchd.override(REGISTER, 3, out=adhoc)
        self.assertEqual(self.observe()["registered"]["stdout"], adhoc)

    def test_only_hosted_macos_may_register(self):
        for platform, runner in (("linux", "github-hosted"), ("darwin", "self-hosted")):
            with self.assertRaisesRegex(
                RuntimeError, "^Helper registration acceptance requires hosted macOS$"
            ):
                self.observe(platform, runner)
        self.assertEqual(self.launchd.calls, [])
        self.assertFalse(self.output.exists())

    def refused(self, message):
        with self.assertRaises(RuntimeError) as caught:
            self.observe()
        self.assertEqual(str(caught.exception), message)
        receipt = self.receipt()
        self.assertEqual(receipt["primary_error"], message.split("; ")[0])
        self.assertNotIn("unregistration_verified", receipt)
        return receipt

    def test_a_present_job_is_never_touched(self):
        self.launchd.registered = True
        self.launchd.override(PRINT, 2, code=113)
        receipt = self.refused("Exact guardian absence was not confirmed before registration")
        self.assertEqual(receipt["initial_job_status"], 0)
        self.assertNotIn(REGISTER, self.launchd.counts)

    def test_each_single_wrong_reply_names_its_refusal(self):
        adhoc_wrong = "Native helper did not register a ready guardian: "
        cases = (
            (
                REGISTER,
                1,
                {"code": 0, "registered": False},
                "Invalid helper identity caused registration",
            ),
            (PRINT, 2, {"code": 0}, "Invalid helper identity caused registration"),
            (
                REGISTER,
                2,
                {"code": 1},
                adhoc_wrong + repr({"exit": 1, "stdout": "ready\n", "stderr": ""}),
            ),
            (
                REGISTER,
                2,
                {"out": "no"},
                adhoc_wrong + repr({"exit": 0, "stdout": "no", "stderr": ""}),
            ),
            (STATUS, 1, {"code": 1}, "Independent guardian readiness readback failed"),
            (STATUS, 1, {"out": "ready"}, "Independent guardian readiness readback failed"),
            (REGISTER, 3, {"code": 1}, "Repeated registration did not preserve readiness"),
            (REGISTER, 3, {"out": "no"}, "Repeated registration did not preserve readiness"),
            (UNREGISTER, 1, {"code": 0}, "Invalid helper identity removed the registered guardian"),
            (PRINT, 3, {"code": 113}, "Invalid helper identity removed the registered guardian"),
            (UNREGISTER, 2, {"code": 1}, "Native helper did not acknowledge guardian removal"),
            (UNREGISTER, 2, {"out": "no"}, "Native helper did not acknowledge guardian removal"),
            (PRINT, 4, {"code": 0}, "Native guardian removal did not prove exact job absence"),
            (
                UNREGISTER,
                3,
                {"code": 1},
                "Repeated native guardian removal did not acknowledge absence",
            ),
            (
                UNREGISTER,
                3,
                {"out": "no"},
                "Repeated native guardian removal did not acknowledge absence",
            ),
            (PRINT, 5, {"code": 0}, "Repeated native guardian removal left an unknown job state"),
        )
        for kind, occurrence, reply, message in cases:
            with self.subTest(kind=kind, occurrence=occurrence, reply=reply):
                self.launchd = Launchd(self.executable.stat().st_ino)
                self.launchd.override(kind, occurrence, **reply)
                self.refused(message)

    def test_owned_job_is_booted_out_after_a_failure(self):
        self.launchd.override(STATUS, 1, code=1)
        receipt = self.refused("Independent guardian readiness readback failed")
        self.assertEqual(receipt["cleanup"], {"exit": 0, "stderr": ""})
        self.assertEqual(receipt["cleanup_errors"], [])
        self.assertIs(receipt["job_absent_after_cleanup"], True)
        label = f"gui/{os.getuid()}/{DNS}.{SLUG}.remap-guardian"
        bootout = [call for call in self.launchd.calls if call[0][1] == "bootout"]
        self.assertEqual(
            bootout,
            [
                (
                    ["/bin/launchctl", "bootout", label],
                    {"capture_output": True, "text": True, "timeout": 10},
                )
            ],
        )

    def test_refused_bootout_and_remaining_job_are_reported(self):
        self.launchd.override(STATUS, 1, code=1)
        self.launchd.override(BOOTOUT, 1, code=5, err="busy", registered=True)
        receipt = self.refused(
            "Independent guardian readiness readback failed; "
            "Owned guardian safety bootout was refused; "
            "Owned guardian absence after cleanup was not confirmed"
        )
        self.assertEqual(receipt["cleanup"], {"exit": 5, "stderr": "busy"})
        self.assertEqual(receipt["final_job_status"], 0)
        self.assertIs(receipt["job_absent_after_cleanup"], False)

    def test_unknown_cleanup_observation_is_reported(self):
        # Observation 3 is the retained-job check, 4 the cleanup one.
        self.launchd.override(STATUS, 1, code=1)
        self.launchd.override(PRINT, 3, code=9)
        receipt = self.refused(
            "Independent guardian readiness readback failed; "
            "Guardian cleanup observation did not confirm presence or absence; "
            "Owned guardian absence after cleanup was not confirmed"
        )
        self.assertNotIn("cleanup", receipt)

    def test_cleanup_and_final_observation_failures_are_reported(self):
        self.launchd.override(STATUS, 1, code=1)
        self.launchd.override(PRINT, 3, raises="gone")
        self.launchd.override(PRINT, 4, raises="later")
        receipt = self.refused(
            "Independent guardian readiness readback failed; "
            "Guardian cleanup failed: gone; Final guardian observation failed: later"
        )
        self.assertIs(receipt["job_absent_after_cleanup"], False)

    def test_publication_failure_is_chained_with_and_without_other_errors(self):
        self.output.mkdir()
        for primary in ([], ["Independent guardian readiness readback failed"]):
            self.launchd = Launchd(self.executable.stat().st_ino)
            if primary:
                self.launchd.override(STATUS, 1, code=1)
            with self.assertRaises(RuntimeError) as caught:
                self.observe()
            cause = caught.exception.__cause__
            self.assertIsInstance(cause, OSError)
            published = "Native helper receipt publication failed: " + str(cause)
            self.assertEqual(str(caught.exception), "; ".join(primary + [published]))

    def test_a_missing_application_is_named_before_any_command(self):
        self.app = self.root / "Missing.app"
        with self.assertRaises(FileNotFoundError) as caught:
            self.observe()
        self.assertEqual(caught.exception.filename, str(self.app))
        self.assertEqual(self.launchd.calls, [])


class CommandLine(unittest.TestCase):
    def run_script(self, *arguments):
        with tempfile.TemporaryDirectory() as folder:
            return subprocess.run(
                [sys.executable, str(SOURCE), *arguments],
                capture_output=True,
                text=True,
                check=False,
                cwd=folder,
                env={**os.environ, "RUNNER_ENVIRONMENT": "local"},
            )

    def test_requires_application_and_output(self):
        for arguments in ((), ("a",), ("a", "b", "c")):
            result = self.run_script(*arguments)
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stderr, "Expected helper application and receipt output path\n")

    def test_two_arguments_reach_the_gate(self):
        result = self.run_script("missing.app", "out")
        self.assertEqual(result.returncode, 1)
        self.assertIn("Helper registration acceptance requires hosted macOS", result.stderr)


if __name__ == "__main__":
    unittest.main()
