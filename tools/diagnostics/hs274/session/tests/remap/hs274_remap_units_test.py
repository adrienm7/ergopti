# tools/diagnostics/hs274/session/tests/remap/hs274_remap_units_test.py
"""Owned processes, the fixture profile and the fixture configuration of the remap harness."""

import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
SPEC = importlib.util.spec_from_file_location(
    "hs274_remap_units_under_test", Path(__file__).parents[2] / "hs274-remap.py"
)
remap = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(remap)


class Temporary(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()


class Child:
    """A process that ends when signaled, unless told to ignore TERM."""

    pid = 4321

    def __init__(self, stubborn=False, exited=None):
        self.returncode, self.stubborn = exited, stubborn
        self.waits = []
        self.stdin = SimpleNamespace(closed=False)
        self.stdin.close = lambda: setattr(self.stdin, "closed", True)
        self.killed = False

    def poll(self):
        return self.returncode

    def wait(self, timeout):
        self.waits.append(timeout)
        if self.stubborn and not self.killed:
            raise subprocess.TimeoutExpired("child", timeout)
        self.returncode = -9 if self.killed else -15
        return self.returncode


class OwnedProcess(Temporary):
    def own(self, child, command=("tool",), body=None, **options):
        self.report, self.spawned, self.signals = {}, [], []

        def popen(args, **kwargs):
            self.spawned.append((args, kwargs))
            return child

        def run(args, **kwargs):
            self.signals.append((args, kwargs))
            child.killed = child.killed or "-KILL" in args

        with (
            patch.object(remap.subprocess, "Popen", popen),
            patch.object(remap.subprocess, "run", run),
        ):
            with remap.owned_process(
                list(command), "name", self.root, self.report, **options
            ) as process:
                if body:
                    body(process)
        return self.report["processes"]["name"]

    def test_child_gets_its_own_session_and_a_private_log(self):
        child = Child(exited=0)
        state = self.own(child, body=lambda process: self.assertIsNone(process.capture_ack))
        args, kwargs = self.spawned[0]
        self.assertEqual(args, ["tool"])
        self.assertEqual(Path(kwargs["stdout"].name), self.root / "hs274-remap-name.log")
        self.assertIs(kwargs["stderr"], subprocess.STDOUT)
        self.assertIs(kwargs["start_new_session"], True)
        self.assertIsNone(kwargs["stdin"])
        self.assertTrue(kwargs["stdout"].closed)
        self.assertEqual(state, {"pid": 4321, "reaped": True, "exit": 0})
        self.assertEqual(self.signals, [])
        self.assertFalse(child.stdin.closed)

    def test_separate_stderr_and_input_pipe(self):
        child = Child(exited=1)
        self.own(child, separate_stderr=True, stream_input=True)
        kwargs = self.spawned[0][1]
        self.assertEqual(Path(kwargs["stderr"].name), self.root / "hs274-remap-name-stderr.log")
        self.assertTrue(kwargs["stderr"].closed)
        self.assertIs(kwargs["stdin"], subprocess.PIPE)
        self.assertTrue(child.stdin.closed)

    def test_an_existing_log_is_never_overwritten(self):
        for name in ("hs274-remap-name.log", "hs274-remap-name-stderr.log"):
            (self.root / name).write_text("old")
            with self.assertRaises(FileExistsError):
                self.own(Child(exited=0), separate_stderr=True)
            self.assertEqual((self.root / name).read_text(), "old")
            self.assertEqual(self.spawned, [])
            (self.root / name).unlink()
            (self.root / "hs274-remap-name.log").unlink(missing_ok=True)

    def test_live_group_is_terminated_through_sudo(self):
        state = self.own(Child())
        self.assertEqual(
            self.signals,
            [
                (
                    ["sudo", "-n", "/bin/kill", "-TERM", "--", "-4321"],
                    {"check": True, "timeout": 3},
                )
            ],
        )
        self.assertEqual(state, {"pid": 4321, "reaped": True, "exit": -15})

    def test_a_sudo_child_is_signalled_itself_and_group_killed_when_stuck(self):
        child = Child(stubborn=True)
        state = self.own(child, command=("sudo", "-n", "tool"))
        self.assertEqual(
            self.signals,
            [
                (
                    ["sudo", "-n", "/bin/kill", "-TERM", "--", "4321"],
                    {"check": True, "timeout": 3},
                ),
                (
                    ["sudo", "-n", "/bin/kill", "-KILL", "--", "-4321"],
                    {"check": True, "timeout": 3},
                ),
            ],
        )
        self.assertEqual(child.waits, [5, 3])
        self.assertEqual(state["exit"], -9)

    def test_the_child_is_stopped_when_the_body_fails(self):
        def fail(process):
            raise ValueError("body")

        with self.assertRaises(ValueError):
            self.own(Child(), body=fail)
        self.assertEqual(len(self.signals), 1)
        self.assertIs(self.report["processes"]["name"]["reaped"], True)


DEVICE = {"vendor_id": 11, "product_id": 22}


class Profile(unittest.TestCase):
    def profile(self, ignored=False):
        value = remap.fixture_profile(DEVICE, Path("/tmp/a ledger"), ignored)
        self.assertEqual(value["global"], {"check_for_updates_on_startup": False})
        (profile,) = value["profiles"]
        self.assertEqual((profile["name"], profile["selected"]), ("HS274 Native Fixture", True))
        return profile

    def test_only_the_fixture_keyboard_is_selected(self):
        identifiers = {"vendor_id": 11, "product_id": 22, "is_keyboard": True}
        for ignored in (False, True):
            profile = self.profile(ignored)
            self.assertEqual(profile["devices"], [{"identifiers": identifiers, "ignore": ignored}])
        (rule,) = profile["complex_modifications"]["rules"]
        self.assertEqual(rule["description"], "HS274 Native Fixture")
        for manipulator in rule["manipulators"]:
            self.assertEqual(
                manipulator["conditions"],
                [{"type": "device_if", "identifiers": [identifiers]}],
            )
            self.assertEqual(manipulator["type"], "basic")

    def test_escape_tap_hold_records_its_ledger_and_space_is_tracked(self):
        def line(value):
            return {"shell_command": f"printf '%s\\n' {value} >> '/tmp/a ledger'"}

        def held(value):
            return {"set_variable": {"name": "hs274_space_held", "value": value}}

        escape, space = self.profile()["complex_modifications"]["rules"][0]["manipulators"]
        modifiers = {"optional": ["any"]}
        self.assertEqual(escape["from"], {"key_code": "escape", "modifiers": modifiers})
        self.assertEqual(escape["to"], [line("escape")])
        self.assertEqual(escape["to_if_alone"], [{"key_code": "spacebar"}])
        self.assertEqual(escape["to_if_held_down"], [{"key_code": "escape"}])
        self.assertEqual(escape["to_after_key_up"], [line("U:escape")])
        self.assertEqual(
            escape["parameters"],
            {
                "basic.to_if_alone_timeout_milliseconds": 1000,
                "basic.to_if_held_down_threshold_milliseconds": 250,
            },
        )
        self.assertEqual(space["from"], {"key_code": "spacebar", "modifiers": modifiers})
        self.assertEqual(space["to"], [held(1), {"key_code": "spacebar"}])
        self.assertEqual(space["to_after_key_up"], [held(0)])


class Configuration(Temporary):
    def setUp(self):
        super().setUp()
        home = patch.object(remap.Path, "home", return_value=self.root)
        home.start()
        self.addCleanup(home.stop)
        self.path = self.root / ".config/karabiner/karabiner.json"

    def test_profile_exists_only_while_owned(self):
        report = {}
        with remap.owned_configuration(DEVICE, self.root / "ledger", report, True):
            data = self.path.read_bytes()
            self.assertTrue(data.endswith(b"}\n"))
            self.assertIn(b'\n  "global"', data)
            self.assertEqual(
                json.loads(data), remap.fixture_profile(DEVICE, self.root / "ledger", True)
            )
            self.assertEqual(report, {})
        self.assertFalse(self.path.exists())
        self.assertEqual(report, {"configuration_removed": True})

    def refused(self, message, body=lambda: None):
        report = {}
        with self.assertRaises(RuntimeError) as caught:
            with remap.owned_configuration(DEVICE, self.root / "ledger", report):
                body()
        self.assertEqual(str(caught.exception), message)
        self.assertEqual(report, {})

    def test_an_existing_user_configuration_is_left_alone(self):
        self.path.parent.mkdir(parents=True)
        self.path.write_text("user")
        message = "Refusing to replace an existing Karabiner configuration"
        self.refused(message)
        self.assertEqual(self.path.read_text(), "user")
        self.path.unlink()
        self.path.symlink_to(self.root / "nowhere")
        self.refused(message)

    def test_a_redirected_directory_is_refused(self):
        (self.root / "elsewhere").mkdir()
        (self.root / ".config").symlink_to(self.root / "elsewhere")
        self.refused("Refusing a redirected Karabiner configuration directory")
        self.assertEqual(list((self.root / "elsewhere").iterdir()), [])

    def test_a_configuration_replaced_by_a_link_is_not_removed(self):
        def swap():
            self.path.unlink()
            self.path.symlink_to(self.root / "nowhere")

        self.refused("Fixture configuration was replaced with a symlink", swap)
        self.assertTrue(self.path.is_symlink())

    def test_a_configuration_no_longer_ours_is_kept(self):
        message = "Cannot prove ownership of the fixture configuration during cleanup"
        named = {"name": "HS274 Native Fixture"}
        for value in ({}, {"profiles": [{"name": "Mine"}]}, {"profiles": [named, named]}):
            self.path.unlink(missing_ok=True)
            self.refused(message, lambda value=value: self.path.write_text(json.dumps(value)))
            self.assertEqual(json.loads(self.path.read_text()), value)


if __name__ == "__main__":
    unittest.main()
