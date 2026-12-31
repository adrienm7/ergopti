# tools/diagnostics/hs274/target/tests/hs274_provider_verdict_test.py
"""The last listing decides activation, and the approval UI drives the owned provider only."""

from contextlib import contextmanager
import importlib.util
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "session"))
import hs274_services as services

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
SPEC = importlib.util.spec_from_file_location(
    "hs274_provider_verdict_under_test", Path(__file__).parents[1] / "hs274-provider.py"
)
provider = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(provider)

BUNDLE = "org.pqrs.Karabiner-DriverKit-VirtualHIDDevice"
ENABLED = f"* * TEAM {BUNDLE} (1) name [activated enabled]\n"
WAITING = f"* TEAM {BUNDLE} (1) name [activated waiting for user]\n"
LIST = (
    ["systemextensionsctl", "list"],
    {"check": True, "capture_output": True, "text": True, "timeout": 15},
)


class Verdict(unittest.TestCase):
    def main(self, listings, clock=(0.0,)):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        output = Path(directory.name)
        self.calls, queued, moments = [], list(listings), list(clock)

        def run(command, **options):
            self.calls.append((command, options))
            answer = queued.pop(0) if len(queued) > 1 else queued[0]
            if isinstance(answer, BaseException):
                raise answer
            return SimpleNamespace(returncode=0, stdout=answer, stderr="")

        @contextmanager
        def account(path, report):
            yield ("user", "secret")

        manager = SimpleNamespace(wait=lambda timeout: None, poll=lambda: None, returncode=0)

        @contextmanager
        def owner(command, log, report):
            yield manager

        with (
            patch.dict(provider.os.environ, {"GITHUB_ACTIONS": "true", "RUNNER_TEMP": str(output)}),
            patch.object(provider.sys, "platform", "darwin"),
            patch.object(provider, "activation_owner", owner),
            patch.object(provider.subprocess, "run", run),
            patch.object(provider, "approval_account", account),
            patch.object(provider, "observe_approval_ui", lambda *args: "ui"),
            patch.object(
                provider.time,
                "monotonic",
                lambda: moments.pop(0) if len(moments) > 1 else moments[0],
            ),
            patch.object(provider.time, "sleep", lambda seconds: None),
        ):
            status = provider.main()
        return status, json.loads((output / "hs274-provider.json").read_text(encoding="utf-8"))

    def test_a_refused_first_listing_claims_nothing(self):
        status, report = self.main([subprocess.CalledProcessError(1, "list")])
        self.assertEqual(status, 1)
        self.assertIs(report["extension_activated_and_enabled"], False)
        self.assertIn("CalledProcessError", report["observation_error"])

    def test_the_listing_after_account_cleanup_decides(self):
        status, report = self.main([WAITING, WAITING, ENABLED, WAITING])
        self.assertEqual(status, 1)
        self.assertIs(report["extension_activated_and_enabled"], False)
        self.assertNotIn("observation_error", report)
        self.assertEqual(self.calls[0], LIST)
        self.assertEqual(self.calls[1], LIST)
        self.assertEqual(self.calls[-1], LIST)
        self.assertEqual(self.calls[2], (LIST[0], {**LIST[1], "timeout": 3}))

    def test_an_error_after_enabled_still_fails(self):
        status, report = self.main([WAITING, WAITING, ENABLED, OSError("gone")])
        self.assertEqual(status, 1)
        self.assertIs(report["extension_activated_and_enabled"], True)
        self.assertEqual(report["observation_error"], "OSError: gone")

    def test_no_listing_is_polled_at_the_deadline_itself(self):
        status, report = self.main([WAITING], clock=(0.0, 10.0))
        self.assertEqual(status, 1)
        self.assertNotIn("extensions_after_ui", report)
        self.assertEqual(len(self.calls), 3)


class ApprovalScripts(unittest.TestCase):
    def test_each_inline_script_addresses_the_owned_provider(self):
        needed = {
            "visible_processes": ("visible is true",),
            "provider_notification": ("Karabiner-VirtualHIDDevice-Manager", "AXPress"),
            "settings_tree": ("Driver Extensions", BUNDLE),
        }
        scripts = []

        def run(command, **options):
            if command[0] == "osascript":
                self.assertEqual(command[1], "-e")
                scripts.append(command[2])
            refused = command[0] == "osascript" and "Driver Extensions" in command[2]
            return SimpleNamespace(returncode=1 if refused else 0, stdout="", stderr="")

        with patch.object(provider.subprocess, "run", run):
            results = provider.observe_approval_ui(Path("/out"), ("user", "secret"))
        self.assertEqual(results["quartz_click"], {"skipped_due_to": "settings_tree"})
        for script, parts in zip(scripts, needed.values()):
            for part in parts:
                self.assertIn(part, script)
        self.assertEqual(len(scripts), 3)


class Authentication(unittest.TestCase):
    def test_the_click_is_followed_by_the_inline_authentication_script(self):
        seen = []

        def run(command, **options):
            seen.append(command)
            text = "HS274_CLICK_TARGET 1 2 3 4\n" if command[0] == "osascript" else ""
            return SimpleNamespace(returncode=0, stdout=text, stderr="")

        with patch.object(provider.subprocess, "run", run):
            provider.observe_approval_ui(Path("/out"), ("user", "secret"))
        authenticate = [c for c in seen if c[0] == "osascript"][-1]
        self.assertEqual(authenticate[1], "-e")
        self.assertIn("HS274_APPROVAL_PASSWORD", authenticate[2])


class ForeignService(unittest.TestCase):
    def test_a_longer_label_does_not_count_as_the_owned_override(self):
        def listing(command):
            domain = command[-1]
            lines = [
                f'\t"com.example.{label}" => disabled\n'
                for owner, label in (t.rsplit("/", 1) for t in services.service_targets())
                if owner == domain
            ]
            return "".join(lines)

        report = {}
        with (
            patch.object(services.os, "getuid", return_value=501, create=True),
            patch.object(services, "require_success", listing),
        ):
            with self.assertRaisesRegex(RuntimeError, "fence was not retained"):
                services.verify_disabled(report)
        self.assertEqual(set(report["service_fence_checks"][0].values()), {False})


if __name__ == "__main__":
    unittest.main()
