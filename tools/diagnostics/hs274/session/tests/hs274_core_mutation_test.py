"""Run the core permission observation against fake native processes."""

import importlib.util
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

SOURCE = Path(__file__).resolve().parents[1] / "hs274-core.py"
sys.path.insert(0, str(SOURCE.parent))
SPEC = importlib.util.spec_from_file_location("hs274_core_under_test", SOURCE)
core = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(core)

GRANTED = {"iohid_listen_event_allowed": True, "accessibility_process_trusted": True}


class CoreMutationTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.output = Path(directory.name)
        self.runtime = {"core_app": Path("/x/Core.app"), "core": Path("/x/core")}
        self.commands = []
        self.options = []
        self.receipts = {"direct": GRANTED, "launch-services": GRANTED}
        self.status = 0

    def native(self, command, **options):
        self.commands.append(command)
        self.options.append(options)
        target = Path(command[-1])
        mode = target.stem.removeprefix("hs274-core-")
        value = self.receipts[mode]
        if isinstance(value, BaseException):
            raise value
        if value is not None:
            target.write_text(value if isinstance(value, str) else json.dumps(value))
        return SimpleNamespace(returncode=self.status, stdout="out", stderr="err")

    def main(self, platform="darwin", actions="true", euid=501):
        environment = {"GITHUB_ACTIONS": actions, "RUNNER_TEMP": str(self.output)}
        with (
            patch.dict("os.environ", environment),
            patch.object(core.sys, "platform", platform),
            patch.object(core.os, "geteuid", return_value=euid),
            patch.object(core, "runtime_paths", return_value=self.runtime),
            patch.object(core.subprocess, "run", self.native),
        ):
            return core.main()

    def report(self):
        data = (self.output / "hs274-core-permissions.json").read_bytes()
        self.assertTrue(data.endswith(b"}\n"))
        self.assertIn(b'\n  "hs274_fixed"', data)
        return json.loads(data)

    def test_grants_are_not_truthy(self):
        self.assertIs(core.permissions_granted(dict(GRANTED)), True)
        for key in GRANTED:
            self.assertIs(core.permissions_granted(dict(GRANTED, **{key: 1})), False)
        self.assertIs(core.permissions_granted(list(GRANTED)), False)

    def test_refuses_unowned_hosts(self):
        for options in ({"platform": "linux"}, {"actions": "false"}, {"euid": 0}):
            with self.subTest(options):
                with self.assertRaisesRegex(
                    RuntimeError,
                    "^Core permission observation requires the disposable Actions console user$",
                ):
                    self.main(**options)
        self.assertEqual(self.commands, [])

    def test_both_launch_modes_are_observed(self):
        self.assertEqual(self.main(), 0)
        direct = str(self.output / "hs274-core-direct.json")
        services = str(self.output / "hs274-core-launch-services.json")
        self.assertEqual(
            self.commands,
            [
                ["/x/core", "permission-check", direct],
                ["open", "-W", "-n", "/x/Core.app", "--args", "permission-check", services],
            ],
        )
        for options in self.options:
            self.assertEqual(
                options, {"capture_output": True, "text": True, "timeout": 20, "check": False}
            )
        observation = {
            "exit": 0,
            "stdout": "out",
            "stderr": "err",
            "native_permissions": GRANTED,
            "permissions_granted": True,
        }
        self.assertEqual(
            self.report(),
            {
                "hs274_fixed": False,
                "physical_keyboard_validated": False,
                "checks": {"direct": observation, "launch-services": observation},
                "runtime": {"core_app": "/x/Core.app", "core": "/x/core"},
            },
        )

    def test_one_refused_mode_fails_the_run(self):
        self.receipts["launch-services"] = None
        self.assertEqual(self.main(), 1)
        checks = self.report()["checks"]
        self.assertTrue(checks["direct"]["permissions_granted"])
        self.assertFalse(checks["launch-services"]["permissions_granted"])
        self.assertNotIn("native_permissions", checks["launch-services"])

    def test_failed_exit_is_not_a_grant(self):
        self.status = 1
        self.assertEqual(self.main(), 1)
        self.assertFalse(self.report()["checks"]["direct"]["permissions_granted"])

    def test_absent_receipt_is_not_read(self):
        self.receipts["direct"] = None
        self.assertEqual(self.main(), 1)
        self.assertEqual(
            self.report()["checks"]["direct"],
            {"exit": 0, "stdout": "out", "stderr": "err", "permissions_granted": False},
        )

    def test_native_errors_are_retained(self):
        self.receipts = {"direct": OSError("gone"), "launch-services": "not json"}
        self.assertEqual(self.main(), 1)
        checks = self.report()["checks"]
        self.assertEqual(checks["direct"], {"error": "OSError: gone", "permissions_granted": False})
        self.assertTrue(checks["launch-services"]["error"].startswith("JSONDecodeError: "))
        self.assertIs(checks["launch-services"]["permissions_granted"], False)

    def test_timeout_is_retained(self):
        self.receipts["direct"] = subprocess.TimeoutExpired("core", 20)
        self.assertEqual(self.main(), 1)
        self.assertTrue(self.report()["checks"]["direct"]["error"].startswith("TimeoutExpired"))

    def test_existing_receipts_are_refused(self):
        for name in ("hs274-core-direct.json", "hs274-core-direct.json.tmp"):
            with self.subTest(name):
                (self.output / name).write_text("{}")
                with self.assertRaisesRegex(
                    RuntimeError, "^Core permission receipt already exists$"
                ):
                    self.main()
                (self.output / name).unlink()

    def test_script_entry_point_runs_the_guard(self):
        completed = subprocess.run(
            [sys.executable, str(SOURCE)],
            capture_output=True,
            text=True,
            env={"GITHUB_ACTIONS": "false", "PYTHONDONTWRITEBYTECODE": "1"},
        )
        self.assertEqual(completed.returncode, 1)
        self.assertIn("RuntimeError: Core permission observation", completed.stderr)

    def test_existing_report_is_not_overwritten(self):
        (self.output / "hs274-core-permissions.json").write_text("keep")
        with self.assertRaises(FileExistsError):
            self.main()


if __name__ == "__main__":
    unittest.main()
