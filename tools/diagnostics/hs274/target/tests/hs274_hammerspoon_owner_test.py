# tools/diagnostics/hs274/target/tests/hs274_hammerspoon_owner_test.py
"""Own one isolated Hammerspoon from launch to cleanup, with every native step simulated."""

from contextlib import contextmanager
import json
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs274_hammerspoon as consumer

HERE = Path(consumer.__file__).resolve().parent
CLOCK = {"version": 1, "domain": "mach_absolute_time", "numer": 125, "denom": 3}
RECEIPT = {"error_count": 0, "errors": [], "settled": True, "exit": 143}


class World:
    """The application, its processes and the clock of one capture."""

    def __init__(self, test):
        directory = tempfile.TemporaryDirectory()
        test.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.output = self.root / "output"
        self.output.mkdir()
        self.report, self.calls, self.launches = {}, [], []
        self.live, self.cleanups, self.approvals = [], [], []
        self.now, self.scratch = 100.0, None
        self.permission = False
        self.stream_after = 1
        self.answer = True
        self.launch_exit = None
        self.failures = {}

    def matching(self, executable):
        self.executable = executable
        if self.answer and self.scratch and (self.scratch / "stop").exists() and self.live:
            (self.output / "hs274-remap-hammerspoon.json").write_text(json.dumps(RECEIPT))
        return list(self.live)

    def cleanup(self, native, executable, launcher):
        self.cleanups.append((executable, launcher))
        if "cleanup" in self.failures:
            raise self.failures["cleanup"]
        self.live.clear()

    def run(self, command, **options):
        self.calls.append((command, options))
        if command[-1] == "--hs274-clock":
            return SimpleNamespace(stdout=json.dumps(CLOCK))
        return SimpleNamespace(stdout="")

    def launch(self, command, **options):
        self.launches.append((command, options))
        self.scratch = Path(command[4]).parent
        if not self.permission or len(self.launches) > 1:
            self.live[:] = [40 + len(self.launches)]
            if len(self.launches) >= self.stream_after:
                (self.output / "hs274-remap-physical-stream.log").write_text("")
        else:
            self.live[:] = [40 + len(self.launches)]
            (self.scratch / "permission-request.json").write_text("{}")
        return SimpleNamespace(poll=lambda: self.launch_exit)

    def register(self, report, app):
        self.calls.append(("register", app))

    def sleep(self, seconds):
        self.now += seconds

    def approve(self, report, app):
        self.approvals.append(app)
        if "approve" in self.failures:
            self.failures["approve"]()

    @contextmanager
    def capture(self):
        lifecycle = SimpleNamespace(NativeProcesses=lambda: self, cleanup=self.cleanup)
        with (
            patch.object(consumer, "native_lifecycle", return_value=lifecycle),
            patch.object(consumer.subprocess, "run", self.run),
            patch.object(consumer.subprocess, "Popen", self.launch),
            patch.object(consumer.time, "monotonic", lambda: self.now),
            patch.object(consumer.time, "sleep", self.sleep),
            patch.object(consumer.Path, "home", return_value=self.root),
            patch.object(
                consumer.hs274_hammerspoon_registration, "register_application", self.register
            ),
            patch.object(consumer, "approve_accessibility", self.approve),
            patch.object(
                consumer.hs274_accessibility_diagnostics, "retain_failure"
            ) as self.diagnostic,
        ):
            with consumer.capture_consumer(
                Path("/Apps/Hammerspoon.app"),
                Path("/bin/cli"),
                self.output,
                self.report,
                {"target_pid": 9},
            ) as client:
                yield client


class Launch(unittest.TestCase):
    def test_one_private_copy_is_configured_and_launched(self):
        world = World(self)
        with world.capture() as client:
            scratch = world.scratch
            app = scratch / "Hammerspoon.app"
            self.assertIs(client.observed, True)
            configuration = json.loads((scratch / "capture-config.json").read_text())
            for source, name in (
                ("hs274-hammerspoon.lua", "init.lua"),
                ("hs274-context.lua", "hs274-context.lua"),
                ("hs274-context-probe.lua", "hs274-context-probe.lua"),
                ("hs274-target.lua", "hs274-target.lua"),
            ):
                self.assertEqual((scratch / name).read_bytes(), (HERE / source).read_bytes())
        self.assertEqual(scratch.parent, world.root / "Applications")
        self.assertTrue(scratch.name.startswith("hs274-hammerspoon-"))
        self.assertEqual(
            world.calls,
            [
                (
                    ["/bin/cli", "--hs274-clock"],
                    {"check": True, "capture_output": True, "text": True, "timeout": 5},
                ),
                (
                    ["/usr/bin/ditto", "/Apps/Hammerspoon.app", str(app)],
                    {"check": True, "timeout": 60},
                ),
                ("register", app),
            ],
        )
        ((command, options),) = world.launches
        self.assertEqual(
            command,
            [
                "/usr/bin/open",
                "-n",
                "-g",
                "-W",
                str(app),
                "--args",
                "-MJConfigFile",
                str(scratch / "init.lua"),
            ],
        )
        self.assertEqual(
            Path(options["stdout"].name), world.output / "hs274-remap-hammerspoon-launch.log"
        )
        self.assertIs(options["stderr"], subprocess.STDOUT)
        self.assertEqual(world.executable, app / "Contents/MacOS/Hammerspoon")
        keys = {"41": 53, "44": 49, "224": 59, "225": 56, "226": 58, "227": 55}
        keys.update({"228": 62, "229": 60, "230": 61, "231": 54})
        output = world.output
        self.assertEqual(
            configuration,
            {
                "repo": str(HERE.parents[3]),
                "cli": "/bin/cli",
                "result": str(output / "hs274-remap-hammerspoon.json"),
                "stream": str(output / "hs274-remap-physical-stream.log"),
                "diagnostics": str(output / "hs274-remap-physical-stream-stderr.log"),
                "stop": str(scratch / "stop"),
                "permission_request": str(scratch / "permission-request.json"),
                "permission_ready": str(scratch / "permission-ready"),
                "batch_limit": 64,
                "context_limit": 64,
                "frame_limit": 65536,
                "clock": CLOCK,
                "keycodes": keys,
                "target_pid": 9,
            },
        )

    def test_settlement_and_cleanup_are_recorded(self):
        world = World(self)
        with world.capture():
            self.assertFalse((world.scratch / "stop").exists())
        self.assertEqual((world.scratch / "stop").read_text(), "stop\n")
        self.assertEqual(world.report["hammerspoon"], RECEIPT)
        self.assertEqual(
            world.report["processes"],
            {
                "physical-stream": {
                    "runtime": "native Hammerspoon",
                    "exit": 143,
                    "reaped": True,
                    "application_cleanup": "confirmed",
                }
            },
        )
        self.assertEqual(len(world.cleanups), 1)

    def test_an_application_that_never_reaches_its_stream_is_refused(self):
        for exited in (None, 1):
            world = World(self)
            world.stream_after, world.launch_exit, world.answer = 9, exited, False
            with self.assertRaisesRegex(RuntimeError, "^Native Hammerspoon did not launch$"):
                with world.capture():
                    self.fail("admitted")
            self.assertEqual(len(world.cleanups), 1)
            waited = world.now - 100.0
            # The failed launch still gives its consumer ten seconds to settle.
            expected = 25 if exited is None else 10
            self.assertTrue(expected <= waited < expected + 0.5, waited)

    def test_an_early_receipt_reports_the_consumer_failure(self):
        world = World(self)
        world.stream_after = 9
        (world.output / "hs274-remap-hammerspoon.json").write_text(
            json.dumps(dict(RECEIPT, error_count=1))
        )
        with self.assertRaisesRegex(RuntimeError, "^Native Hammerspoon consumer failed"):
            with world.capture():
                self.fail("admitted")
        self.assertEqual(world.now, 100.0)


class Permission(unittest.TestCase):
    def permission(self):
        world = World(self)
        world.permission = True
        return world

    def refused(self, world, message):
        with self.assertRaises(RuntimeError) as caught:
            with world.capture():
                self.fail("admitted")
        self.assertEqual(str(caught.exception), message)
        self.assertFalse((world.scratch / "permission-ready").exists())

    def test_one_approval_restarts_the_application_once(self):
        world = self.permission()

        def slow_approval():
            world.now += 14

        world.failures["approve"] = slow_approval
        world.stream_after = 9

        def launched_late(seconds):
            world.now += seconds
            if world.now > 126 and len(world.launches) == 2:
                (world.output / "hs274-remap-physical-stream.log").write_text("")

        world.sleep = launched_late
        with world.capture():
            self.assertEqual((world.scratch / "permission-ready").read_text(), "approved\n")
        self.assertEqual(world.approvals, [world.scratch / "Hammerspoon.app"])
        self.assertEqual(len(world.launches), 2)
        self.assertEqual(
            world.report["hammerspoon_permission_restart"],
            {"previous_pid": 41, "settled": True},
        )

    def test_the_restarted_application_gets_a_fresh_deadline_only(self):
        world = self.permission()
        world.stream_after = 9
        self.assertFalse((world.output / "hs274-remap-physical-stream.log").exists())
        with self.assertRaisesRegex(RuntimeError, "did not launch"):
            with world.capture():
                self.fail("admitted")
        self.assertTrue(15 <= world.now - 100.0 < 15.5, world.now)
        self.assertEqual(len(world.approvals), 1)

    def test_two_owners_are_never_approved(self):
        world = self.permission()
        original = world.launch

        def twice(command, **options):
            launcher = original(command, **options)
            world.live.append(99)
            return launcher

        world.launch = twice
        self.refused(world, "Accessibility request has no unique owned Hammerspoon process")
        self.assertEqual(world.approvals, [])

    def test_the_owner_must_still_be_waiting_after_approval(self):
        message = "Permission restart has no unique waiting Hammerspoon owner"
        world = self.permission()
        world.failures["approve"] = lambda: world.live.append(99)
        self.refused(world, message)
        world = self.permission()
        world.failures["approve"] = lambda: (
            world.output / "hs274-remap-hammerspoon.json"
        ).write_text(json.dumps(RECEIPT))
        self.refused(world, message)
        self.assertNotIn("hammerspoon_permission_restart", world.report)

    def test_a_previous_owner_that_survives_cleanup_blocks_the_restart(self):
        world = self.permission()
        original = world.cleanup

        def keep(native, executable, launcher):
            original(native, executable, launcher)
            world.live[:] = [41]

        world.cleanup = keep
        self.refused(world, "Previous Hammerspoon permission owner is still running")
        self.assertEqual(
            world.report["hammerspoon_permission_restart"], {"previous_pid": 41, "settled": False}
        )
        self.assertEqual(len(world.launches), 1)


class Failures(unittest.TestCase):
    def test_a_body_failure_is_diagnosed_once(self):
        world = World(self)
        with self.assertRaises(ValueError):
            with world.capture():
                raise ValueError("body")
        world.diagnostic.assert_called_once_with(
            world.report, world.scratch / "Hammerspoon.app", [41]
        )
        self.assertNotIn("hammerspoon_diagnostic_error", world.report)
        world = World(self)
        world.report["hammerspoon_admission_diagnostics"] = {}
        with self.assertRaises(ValueError):
            with world.capture():
                raise ValueError("body")
        world.diagnostic.assert_not_called()

    def test_an_unsettled_consumer_is_the_error_and_cleanup_still_runs(self):
        world = World(self)
        world.answer = False
        with self.assertRaisesRegex(RuntimeError, "did not settle before its deadline"):
            with world.capture():
                pass
        self.assertTrue(10 <= world.now - 100.0 < 10.5)
        self.assertEqual(len(world.cleanups), 1)
        self.assertEqual(
            world.report["hammerspoon_settlement_error"],
            "RuntimeError: Native Hammerspoon capture did not settle before its deadline",
        )
        self.assertNotIn("hammerspoon", world.report)

    def test_a_failed_application_cleanup_is_reported(self):
        world = World(self)
        world.failures["cleanup"] = OSError("kept")
        with self.assertRaisesRegex(OSError, "kept"):
            with world.capture():
                pass
        self.assertEqual(world.report["hammerspoon_application_cleanup_error"], "OSError: kept")
        self.assertNotIn("application_cleanup", world.report["processes"]["physical-stream"])

    def test_the_settlement_error_wins_over_the_cleanup_error(self):
        world = World(self)
        world.answer = False
        world.failures["cleanup"] = OSError("kept")
        with self.assertRaisesRegex(RuntimeError, "did not settle"):
            with world.capture():
                pass
        self.assertEqual(world.report["hammerspoon_application_cleanup_error"], "OSError: kept")

    def test_the_primary_failure_wins_over_cleanup_errors(self):
        world = World(self)
        world.failures["cleanup"] = OSError("kept")
        with self.assertRaisesRegex(ValueError, "body"):
            with world.capture():
                raise ValueError("body")


if __name__ == "__main__":
    unittest.main()
