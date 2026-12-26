"""Pin every native command, refusal and receipt of installed-peer isolation."""

import subprocess
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import hs274_services as services

AGENT = "gui/501/org.pqrs.service.agent.Karabiner-Core-Service-rev2"
CONSOLE = "gui/501/org.pqrs.service.agent.Karabiner-Console-User-Server"
DAEMON = "system/org.pqrs.service.daemon.Karabiner-Core-Service"
TARGETS = (AGENT, CONSOLE, DAEMON)
RUNTIME = {"core": "/dev/Karabiner-Core-Service", "console": "/dev/Karabiner-Console-User-Server"}


def result(returncode=0, stdout="", stderr=""):
    return SimpleNamespace(returncode=returncode, stdout=stdout, stderr=stderr)


class Launchd:
    """Answer launchctl like a machine whose disabled overrides are retained."""

    def __init__(self, loaded=(), absent="Could not find service"):
        self.commands, self.loaded, self.absent = [], loaded, absent
        self.disabled = []

    def __call__(self, arguments):
        self.commands.append(arguments)
        verb, target = arguments[3], arguments[4]
        if verb == "disable":
            self.disabled.append(target)
        elif verb == "print":
            return result() if target in self.loaded else result(113, stderr=self.absent)
        elif verb == "print-disabled":
            rows = [item.rsplit("/", 1) for item in self.disabled]
            return result(
                stdout="".join(
                    f'\t"{label}" => disabled\n' for domain, label in rows if domain == target
                )
            )
        return result()


class CommandMutationTests(unittest.TestCase):
    def test_command_keeps_bounded_native_output(self):
        answer = result()
        with patch.object(services.subprocess, "run", return_value=answer) as run:
            self.assertIs(services.command(["x"]), answer)
        self.assertEqual(run.call_args.args, (["x"],))
        self.assertEqual(
            run.call_args.kwargs,
            {"capture_output": True, "text": True, "timeout": 5, "check": False},
        )

    def test_success_returns_stdout_and_failure_names_everything(self):
        with patch.object(services, "command", return_value=result(0, "out")):
            self.assertEqual(services.require_success(["x"]), "out")
        with patch.object(services, "command", return_value=result(3, "out", "err")):
            with self.assertRaisesRegex(RuntimeError, r"^\['x'\]: 3: out err$"):
                services.require_success(["x"])

    def test_targets_are_the_pinned_labels(self):
        with patch.object(services.os, "getuid", return_value=501):
            self.assertEqual(services.service_targets(), TARGETS)


class IsolationMutationTests(unittest.TestCase):
    def setUp(self):
        uid = patch.object(services.os, "getuid", return_value=501)
        uid.start()
        self.addCleanup(uid.stop)

    def disable(self, launchd, report, platform="darwin", **environment):
        values = {"GITHUB_ACTIONS": "true", "HS274_DEVELOPMENT_ROOT": "/dev"}
        values.update(environment)
        with (
            patch.dict("os.environ", values),
            patch.object(services.sys, "platform", platform),
            patch.object(services, "command", launchd),
        ):
            services.disable_installed_peers(report)

    def test_disables_boots_out_and_verifies(self):
        launchd, report = Launchd(loaded=(CONSOLE,)), {}
        self.disable(launchd, report)
        base = ["sudo", "-n", "launchctl"]
        self.assertEqual(
            launchd.commands,
            [
                base + ["disable", AGENT],
                base + ["print", AGENT],
                base + ["disable", CONSOLE],
                base + ["print", CONSOLE],
                base + ["bootout", CONSOLE],
                base + ["disable", DAEMON],
                base + ["print", DAEMON],
                base + ["print-disabled", "gui/501"],
                base + ["print-disabled", "gui/501"],
                base + ["print-disabled", "system"],
            ],
        )
        self.assertIs(report["service_fence_retained_until_runner_disposal"], True)
        self.assertEqual(report["service_fence_checks"], [dict.fromkeys(TARGETS, True)])

    def test_unprovable_absence_stops_isolation(self):
        with self.assertRaisesRegex(
            RuntimeError, f"^Cannot establish service absence: {AGENT}: denied$"
        ):
            self.disable(Launchd(absent="denied"), {})

    def test_host_requirements(self):
        for options, message in (
            ({"platform": "linux"}, "disposable macOS Actions"),
            ({"GITHUB_ACTIONS": "false"}, "disposable macOS Actions"),
            ({"HS274_DEVELOPMENT_ROOT": ""}, "explicit development mode"),
        ):
            launchd = Launchd()
            with self.subTest(options):
                with self.assertRaisesRegex(
                    RuntimeError, "^Service isolation requires " + message + "$"
                ):
                    self.disable(launchd, {}, **options)
                self.assertEqual(launchd.commands, [])

    def test_lost_fence_is_refused_and_receipts_accumulate(self):
        report = {}
        with patch.object(services, "require_success", return_value=""):
            for _ in range(2):
                with self.assertRaisesRegex(
                    RuntimeError, "^Installed remapper service fence was not retained$"
                ):
                    services.verify_disabled(report)
        self.assertEqual(len(report["service_fence_checks"]), 2)
        self.assertEqual(report["service_fence_output"], [dict.fromkeys(TARGETS, "")] * 2)


class InventoryMutationTests(unittest.TestCase):
    def check(self, inventory, active=False, detail=None):
        self.report = {}
        self.queries = []

        def success(arguments):
            self.queries.append(arguments)
            return inventory

        def command(arguments):
            self.queries.append(arguments)
            if isinstance(detail, BaseException):
                raise detail
            return detail or result(0, "o", "e")

        with (
            patch.object(services, "require_success", success),
            patch.object(services, "command", command),
        ):
            services.check_runtime_processes(RUNTIME, self.report, "phase", active)

    def test_query_and_unrelated_rows(self):
        self.check("  1 /sbin/launchd with space\n")
        self.assertEqual(self.queries, [["ps", "-axo", "pid=,comm="]])
        self.assertEqual(self.report, {"runtime_process_inventory": {"phase": []}})

    def test_malformed_row(self):
        with self.assertRaisesRegex(RuntimeError, "^Malformed native process inventory$"):
            self.check("42\n")

    def test_foreign_peer_is_detailed_then_refused(self):
        inventory = "7 /o/Karabiner-Core-Service\n8 /o/Karabiner-Console-User-Server\n"
        message = "^An installed or unexpected remapper peer is running$"
        with self.assertRaisesRegex(RuntimeError, message):
            self.check(inventory)
        self.assertEqual(self.queries[1], ["ps", "-ww", "-p", "7,8", "-o", "pid=,ppid=,args="])
        self.assertEqual(
            self.report["runtime_process_details"]["phase"],
            {"pids": [7, 8], "exit": 0, "stdout": "o", "stderr": "e"},
        )
        for error in (OSError("gone"), subprocess.TimeoutExpired("ps", 5)):
            with self.subTest(error):
                with self.assertRaisesRegex(RuntimeError, message):
                    self.check(inventory, detail=error)
                self.assertEqual(
                    self.report["runtime_process_details"]["phase"]["error"],
                    f"{type(error).__name__}: {error}",
                )

    def test_surviving_peers(self):
        with self.assertRaisesRegex(
            RuntimeError, "^Remapper peers outlived the owned process scope$"
        ):
            self.check("7 /dev/Karabiner-Core-Service\n")

    def test_incomplete_cohort_reports_counts(self):
        with self.assertRaisesRegex(
            RuntimeError, "^Development runtime cohort is incomplete or duplicated: {"
        ):
            self.check("7 /dev/Karabiner-Core-Service\n", active=True)


if __name__ == "__main__":
    unittest.main()
