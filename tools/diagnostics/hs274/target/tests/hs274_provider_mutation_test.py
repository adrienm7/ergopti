"""Drive the provider activation observation with fake native processes."""

from contextlib import contextmanager
import importlib.util
import io
import json
from pathlib import Path
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
SOURCE = Path(__file__).parents[1] / "hs274-provider.py"
sys.path.insert(0, str(SOURCE.parent))
SPEC = importlib.util.spec_from_file_location("hs274_provider_under_test", SOURCE)
provider = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(provider)

BUNDLE = "org.pqrs.Karabiner-DriverKit-VirtualHIDDevice"
ENABLED = f"* * TEAM {BUNDLE} (1) name [activated enabled]\n"
WAITING = f"* TEAM {BUNDLE} (1) name [activated waiting for user]\n"
TARGET = "HS274_CLICK_TARGET 10 20 4 6\n"


def done(stdout="", code=0, stderr=""):
    return SimpleNamespace(returncode=code, stdout=stdout, stderr=stderr)


class Manager:
    """An activation request that needs a chosen escalation to exit."""

    def __init__(self, needs=None, returncode=0):
        self.needs, self.code = needs, returncode
        self.returncode, self.calls, self.alive = None, [], True

    def wait(self, timeout):
        self.calls.append(("wait", timeout))
        if self.needs:
            raise subprocess.TimeoutExpired("manager", timeout)
        self.returncode = self.code

    def terminate(self):
        self.calls.append("terminate")
        if self.needs == "terminate":
            self.needs = None

    def kill(self):
        self.calls.append("kill")
        self.needs = None

    def poll(self):
        return None if self.alive else 0


class OwnerMutationTests(unittest.TestCase):
    def own(self, process):
        report = {}
        with patch.object(provider.subprocess, "Popen", return_value=process) as launch:
            with provider.activation_owner(["m"], "log", report) as owned:
                self.assertIs(owned, process)
                self.assertEqual(report, {"activation_forced_cleanup": False})
        self.assertEqual(launch.call_args.args, (["m"],))
        self.assertEqual(launch.call_args.kwargs, {"stdout": "log", "stderr": subprocess.STDOUT})
        return report

    def test_escalation(self):
        wait = ("wait", 3)
        for needs, calls, forced in (
            (None, [wait], False),
            ("terminate", [wait, "terminate", wait], True),
            ("kill", [wait, "terminate", wait, "kill", wait], True),
        ):
            process = Manager(needs, returncode=5)
            with self.subTest(needs):
                self.assertEqual(
                    self.own(process),
                    {"activation_forced_cleanup": forced, "activation_exit": 5},
                )
                self.assertEqual(process.calls, calls)

    def test_enabled_state_is_exact(self):
        self.assertIs(provider.provider_enabled("x\n" + ENABLED, BUNDLE), True)
        self.assertIs(provider.provider_enabled(WAITING, BUNDLE), False)
        other = ENABLED.replace(BUNDLE, BUNDLE + ".other")
        self.assertIs(provider.provider_enabled(other, BUNDLE), False)


class ApprovalMutationTests(unittest.TestCase):
    def setUp(self):
        self.answers = {
            "processes": done("list secret"),
            "notification": done(),
            "open": done(),
            "tree": done(TARGET),
            "quartz": done(),
            "auth": done("HS274_CLICK_TARGET 1.5 2 3 5\n", stderr="secret"),
            "confirm": done(),
            "shot": done(),
        }
        self.calls = []

    def run_native(self, command, **options):
        if command[0] == "osascript":
            script = command[2]
            name = (
                "processes"
                if "visible is true" in script
                else "notification"
                if "UserNotificationCenter" in script
                else "auth"
                if "SecurityAgent" in script
                else "tree"
            )
        elif command[0] == "open":
            name = "open"
        elif command[0] == "screencapture":
            name = "shot"
        else:
            name = "confirm" if any(n == "quartz" for n, *_ in self.calls) else "quartz"
        self.calls.append((name, command, options))
        answer = self.answers[name]
        if isinstance(answer, BaseException):
            raise answer
        return answer

    def observe(self):
        with patch.object(provider.subprocess, "run", self.run_native):
            return provider.observe_approval_ui(Path("/o"), ("user", "secret"))

    def command(self, name):
        return next(command for n, command, _ in self.calls if n == name)

    def test_full_flow(self):
        results = self.observe()
        self.assertEqual(
            list(results),
            [
                "visible_processes",
                "provider_notification",
                "open_settings",
                "settings_tree",
                "quartz_click",
                "authenticate",
                "auth_confirm",
                "screenshot",
            ],
        )
        self.assertEqual(
            results["visible_processes"], {"exit": 0, "stdout": "list <redacted>", "stderr": ""}
        )
        self.assertEqual(results["authenticate"]["stderr"], "<redacted>")
        click = "/o/hs274-provider-click"
        self.assertEqual(self.command("quartz"), [click, "12.0", "23.0"])
        self.assertEqual(self.command("confirm"), [click, "3.0", "4.5"])
        self.assertEqual(
            self.command("open"),
            ["open", "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"],
        )
        self.assertEqual(
            self.command("shot"), ["screencapture", "-x", "/o/hs274-provider-settings.png"]
        )
        self.assertEqual(self.command("processes")[:2], ["osascript", "-e"])
        for name, _, options in self.calls:
            environment = options.pop("env")
            self.assertEqual(
                options,
                {"capture_output": True, "text": True, "timeout": 20, "check": False},
            )
            if name == "auth":
                self.assertEqual(environment["HS274_APPROVAL_USER"], "user")
                self.assertEqual(environment["HS274_APPROVAL_PASSWORD"], "secret")
            else:
                self.assertIsNone(environment)

    def test_failed_tree_skips_the_click_and_authentication(self):
        self.answers["tree"] = done(code=1)
        results = self.observe()
        self.assertEqual(results["quartz_click"], {"skipped_due_to": "settings_tree"})
        self.assertEqual(results["authenticate"], {"skipped_due_to": "no_quartz_click"})
        self.assertEqual(results["auth_confirm"], {"skipped_due_to": "authenticate"})
        self.assertEqual(results["screenshot"]["exit"], 0)

    def test_already_enabled_needs_no_click(self):
        self.answers["tree"] = done("HS274_ALREADY_ENABLED\n")
        results = self.observe()
        self.assertEqual(results["quartz_click"], {"already_enabled": True})
        self.assertEqual(results["authenticate"], {"skipped_due_to": "no_quartz_click"})

    def test_geometry_is_verified(self):
        unverified = "^No verified control geometry was returned$"
        for text in ("HS274_CLICK_TARGET 1 2 3\n", "OTHER 1 2 3 4\n", "HS274_CLICK_TARGET\n"):
            self.answers["tree"] = done(text)
            with self.subTest(text), self.assertRaisesRegex(RuntimeError, unverified):
                self.observe()
        for numbers in ("1 2 0 4", "1 2 4 0", "nan 2 3 4", "1 2 inf 4"):
            self.answers["tree"] = done("HS274_CLICK_TARGET " + numbers)
            with self.subTest(numbers):
                with self.assertRaisesRegex(RuntimeError, "^Invalid control geometry$"):
                    self.observe()
        self.answers["tree"] = done("HS274_CLICK_TARGET 0 0 1 1")
        self.observe()

    def test_timeout_is_retained(self):
        self.answers["tree"] = subprocess.TimeoutExpired("osascript", 20)
        results = self.observe()
        self.assertEqual(results["settings_tree"], {"timed_out": True})
        self.assertEqual(results["quartz_click"], {"skipped_due_to": "settings_tree"})


class MainMutationTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.output = Path(directory.name)
        self.manager = Manager()
        self.listings = [WAITING, ENABLED]
        self.listing_calls, self.ui, self.sleeps = [], [], []
        self.clock, self.step = 0.0, 1.0

    def list_extensions(self, command, **options):
        self.listing_calls.append((command, options))
        text = self.listings.pop(0) if len(self.listings) > 1 else self.listings[0]
        return done(text)

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.clock += self.step

    @contextmanager
    def account(self, output, report):
        yield ("user", "secret")

    def main(self, platform="darwin", actions="true"):
        environment = {"GITHUB_ACTIONS": actions, "RUNNER_TEMP": str(self.output)}

        def launch(command, stdout, stderr):
            self.launched = (command, stdout.name)
            return self.manager

        with (
            patch.dict("os.environ", environment),
            patch.object(provider.sys, "platform", platform),
            patch.object(provider.subprocess, "Popen", launch),
            patch.object(provider.subprocess, "run", self.list_extensions),
            patch.object(provider, "approval_account", self.account),
            patch.object(
                provider, "observe_approval_ui", lambda o, c: self.ui.append((o, c)) or "ui"
            ),
            patch.object(provider.time, "monotonic", lambda: self.clock),
            patch.object(provider.time, "sleep", self.sleep),
        ):
            return provider.main()

    def report(self):
        data = (self.output / "hs274-provider.json").read_bytes()
        self.assertTrue(data.startswith(b'{\n  "hs274_fixed"'))
        self.assertTrue(data.endswith(b"}\n"))
        return json.loads(data)

    def test_host_requirements(self):
        message = "^This observation requires a disposable macOS Actions runner$"
        for options in ({"platform": "linux"}, {"actions": "false"}):
            with self.assertRaisesRegex(RuntimeError, message):
                self.main(**options)
        self.assertEqual(self.listing_calls, [])

    def test_already_enabled_skips_the_ui(self):
        self.listings = [ENABLED]
        self.assertEqual(self.main(), 0)
        self.assertEqual(
            self.report(),
            {
                "hs274_fixed": False,
                "physical_keyboard_validated": False,
                "input_reports_sent": 0,
                "activation_timeout_seconds": 45,
                "activation_timed_out": False,
                "activation_exit": 0,
                "extension_activated_and_enabled": True,
                "extensions_before": ENABLED,
                "activation_forced_cleanup": False,
                "extensions_after": ENABLED,
            },
        )
        self.assertEqual(self.ui, [])
        command, log = self.launched
        self.assertTrue(command[0].endswith("/Contents/MacOS/" + command[0].rsplit("/", 1)[1]))
        self.assertEqual(command[1], "activate")
        self.assertEqual(log, str(self.output / "hs274-provider-activation.log"))
        for command, options in self.listing_calls:
            self.assertEqual(command, ["systemextensionsctl", "list"])
            self.assertEqual(
                options, {"check": True, "capture_output": True, "text": True, "timeout": 15}
            )
        self.assertEqual(self.manager.calls[0], ("wait", 45))

    def test_approval_through_the_ui(self):
        self.listings = [WAITING, WAITING, WAITING, ENABLED]
        self.assertEqual(self.main(), 0)
        report = self.report()
        self.assertTrue(report["activation_owner_alive_before_ui"])
        self.assertEqual(report["approval_ui"], "ui")
        self.assertEqual(report["extensions_after_ui"], ENABLED)
        self.assertEqual(report["extensions_after_account_cleanup"], ENABLED)
        self.assertEqual(self.ui, [(self.output, ("user", "secret"))])
        self.assertEqual(self.sleeps, [0.5])
        polls = [options["timeout"] for _, options in self.listing_calls[2:4]]
        self.assertEqual(polls, [3, 3])
        self.assertEqual(self.listing_calls[-1][1]["timeout"], 15)

    def test_polling_stops_at_the_deadline(self):
        self.listings = [WAITING]
        self.step = 4.5
        self.assertEqual(self.main(), 1)
        polls = [options["timeout"] for _, options in self.listing_calls[2:-1]]
        self.assertEqual(polls, [3, 3, 1.0])
        self.assertFalse(self.report()["extension_activated_and_enabled"])
        self.assertNotIn("observation_error", self.report())

    def test_poll_timeout_never_reaches_zero(self):
        self.listings = [WAITING]
        times = iter([0.0, 9.0, 10.0, 11.0])
        with patch.object(self, "sleep", lambda seconds: None):
            self.clock = 0.0
            with patch.object(provider.time, "monotonic", lambda: next(times)):
                environment = {"GITHUB_ACTIONS": "true", "RUNNER_TEMP": str(self.output)}
                with (
                    patch.dict("os.environ", environment),
                    patch.object(provider.sys, "platform", "darwin"),
                    patch.object(provider.subprocess, "Popen", return_value=self.manager),
                    patch.object(provider.subprocess, "run", self.list_extensions),
                    patch.object(provider, "approval_account", self.account),
                    patch.object(provider, "observe_approval_ui", lambda o, c: "ui"),
                    patch.object(provider.time, "sleep", lambda seconds: None),
                ):
                    self.assertEqual(provider.main(), 1)
        self.assertEqual(self.listing_calls[2][1]["timeout"], 0.01)

    def test_slow_activation_is_reported(self):
        self.manager = Manager("terminate")
        self.listings = [ENABLED]
        self.assertEqual(self.main(), 0)
        report = self.report()
        self.assertTrue(report["activation_timed_out"])
        self.assertTrue(report["activation_forced_cleanup"])

    def test_exited_owner_is_an_error(self):
        self.manager.alive = False
        self.listings = [WAITING]
        self.assertEqual(self.main(), 1)
        report = self.report()
        self.assertEqual(
            report["observation_error"], "RuntimeError: Activation owner exited before approval"
        )
        self.assertFalse(report["activation_owner_alive_before_ui"])
        self.assertEqual(self.ui, [])

    def test_error_after_enabled_still_fails(self):
        self.listings = [ENABLED]
        self.output.joinpath("hs274-provider-activation.log").write_text("x")
        self.assertEqual(self.main(), 1)
        self.assertIn("FileExistsError", self.report()["observation_error"])

    def test_script_entry_point(self):
        with (
            patch.object(sys, "platform", "linux"),
            self.assertRaisesRegex(RuntimeError, "disposable macOS Actions runner"),
        ):
            runpy.run_path(str(SOURCE), run_name="__main__")


if __name__ == "__main__":
    unittest.main()
