# tools/diagnostics/hs274/session/tests/remap/hs274_remap_main_test.py
"""Whole native observation against a simulated Mac: modes, order, evidence and verdict."""

from contextlib import contextmanager, redirect_stdout
import importlib.util
import io
import json
from pathlib import Path
import signal
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
SPEC = importlib.util.spec_from_file_location(
    "hs274_remap_main_under_test", Path(__file__).parents[2] / "hs274-remap.py"
)
remap = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(remap)

DEVICE = {
    "vendor_id": 11,
    "product_id": 22,
    "registry_entry_id": 41,
    "renamed": True,
    "hold_for_drain": True,
    "baseline_held": True,
}
INTERRUPTION = "Physical capture failed: Physical capture coverage lost\n"


class Process:
    """A simulated child: the input fixture writes its native result when waited."""

    def __init__(self, world, name, command):
        self.world, self.name, self.command = world, name, command
        self.returncode = None

    def poll(self):
        return None

    def wait(self, timeout):
        self.world.log("wait", self.name, timeout)
        if self.name == "input":
            if self.returncode is None:
                self.world.finish_input()
            self.returncode = self.world.fixture_exit
        elif self.name == "interrupted-stream":
            self.returncode = self.world.interrupted_exit
        return self.returncode


class World:
    """A disposable macOS runner whose every native collaborator is recorded."""

    def __init__(self, test, **environment):
        directory = tempfile.TemporaryDirectory()
        test.addCleanup(directory.cleanup)
        root = Path(directory.name).resolve()
        self.home, self.output = root / "home", root / "out"
        self.home.mkdir()
        self.output.mkdir()
        self.environment = {
            "GITHUB_ACTIONS": "true",
            "RUNNER_TEMP": str(self.output),
            **environment,
        }
        self.platform, self.euid = "darwin", 501
        self.calls, self.processes, self.now = [], {}, 1000.0
        self.device = dict(DEVICE)
        self.permissions = {"checks": {"direct": {"permissions_granted": True}}}
        self.devices = [{"device_identifiers": {"vendor_id": 11, "product_id": 22}}]
        self.queries = []
        self.fixture_exit, self.interrupted_exit, self.stream_exit = 0, 1, 128 + signal.SIGTERM
        self.native = {"space_pair_observed": True, "drain_released": True}
        self.ledger = ["escape", "U:escape"]
        self.diagnostic = INTERRUPTION
        self.held = {41: 0, 44: 1}
        self.boundary, self.released, self.lease = 5, 10, "2"
        self.failures = {}

    def log(self, *event):
        self.calls.append(event)

    def names(self):
        return [event[0] for event in self.calls]

    def event(self, name):
        return next(event for event in self.calls if event[0] == name)

    def answer(self, name, result=None):
        """Record a collaborator call, then raise its planned failure or answer."""

        def call(*args, **kwargs):
            self.log(name, args, kwargs)
            if name in self.failures:
                raise self.failures[name]
            return result() if callable(result) else result

        return call

    def finish_input(self):
        (self.output / "hs274-remap-native.json").write_text(json.dumps(self.native))
        if self.ledger is not None:
            text = "".join(line + "\n" for line in self.ledger)
            (self.output / "hs274-remap-ledger.log").write_text(text)

    @contextmanager
    def owned_process(
        self, command, name, output, report, separate_stderr=False, stream_input=False
    ):
        process = self.processes[name] = Process(self, name, command)
        self.log("start", name, command, separate_stderr, stream_input)
        state = report.setdefault("processes", {}).setdefault(name, {})
        if name == "input":
            (self.output / "hs274-remap-native.json.ready.json").write_text(json.dumps(self.device))
        if name == "core-daemon":
            (output / "hs274-remap-core-daemon.log").write_text("core output")
        if name in ("physical-stream", "interrupted-stream"):
            (output / f"hs274-remap-{name}.log").write_text(name)
        if name == "interrupted-stream":
            (output / "hs274-remap-interrupted-stream-stderr.log").write_text(self.diagnostic)
        try:
            yield process
        finally:
            process.returncode = state["exit"] = self.stream_exit
            self.log("stop", name)

    @contextmanager
    def scope(self, name):
        self.log("enter", name)
        try:
            yield
        finally:
            self.log("leave", name)

    @contextmanager
    def owned_capture(self, application, cli, output, report):
        self.log("hammerspoon", application, cli, output)
        (output / "hs274-remap-physical-stream.log").write_text("native")
        report.setdefault("processes", {}).setdefault("physical-stream", {})
        report["hammerspoon"] = {"consumer": True}
        client = Process(self, "hammerspoon", [])
        try:
            yield client
        finally:
            client.returncode = self.stream_exit
            report["processes"]["physical-stream"]["exit"] = self.stream_exit
            self.log("hammerspoon-stop")

    def query(self, command, **options):
        self.log("query", command, options)
        self.now += 1
        answer = self.queries.pop(0) if self.queries else json.dumps(self.devices)
        if isinstance(answer, BaseException):
            raise answer
        return SimpleNamespace(returncode=0, stdout=answer, stderr="warn")

    def wait_stream(self, path, client, predicate, seconds, acknowledge=True):
        self.log("observe", path.name, client.name, seconds, acknowledge)
        lease = self.lease if client.name != "interrupted-stream" else "3"
        value = {"opened": {"lease": lease, "stream": client.name}, "records": []}
        if not predicate(value):
            raise AssertionError("the observation predicate refused the first frame")
        return value

    def sleep(self, seconds):
        self.log("sleep", seconds)
        self.now += seconds

    def patches(self):
        paths = {name: Path("/runtime") / name for name in ("core_app", "core", "console", "cli")}
        yield patch.object(remap.sys, "platform", self.platform)
        yield patch.object(remap.os, "geteuid", lambda: self.euid, create=True)
        yield patch.dict(remap.os.environ, self.environment, clear=True)
        yield patch.object(remap.Path, "home", lambda: self.home)
        yield patch.object(remap.time, "monotonic", lambda: self.now)
        yield patch.object(remap.time, "sleep", self.sleep)
        yield patch.object(remap.subprocess, "run", self.query)
        yield patch.object(remap, "owned_process", self.owned_process)
        yield patch.object(remap, "owned_capture", self.owned_capture)
        yield patch.object(remap, "wait_stream", self.wait_stream)
        yield patch.object(
            remap, "suspended_registration", lambda report: self.scope("registration")
        )
        for name, result in (
            ("runtime_paths", paths),
            ("disable_installed_peers", None),
            ("check_runtime_processes", None),
            ("verify_registration_block", None),
            ("verify_disabled", None),
            ("disconnected_capture", None),
            ("wait_baseline", lambda: {"held": self.held}),
            ("read_baseline", {"final": "baseline"}),
            ("validate_baseline_native", lambda: self.released),
            ("validate_baseline_capture", {"capture": "held"}),
            ("require_stream_held_baseline", lambda: self.boundary),
            ("read_inventories", ["inventory"]),
            ("read_observation_baselines", ["observation"]),
            ("validate_capture", {"capture": "plain"}),
            ("validate_modifier_capture", {"capture": "modifiers"}),
            ("validate_stream", {"stream": "ok"}),
            ("validate_interruption", {"interrupted": "ok"}),
            ("validate_successor", None),
            ("validate_consumer", None),
            ("validate_native_output", None),
            ("fixture_drain", lambda: lambda value: True),
            ("modifier_drain", lambda: lambda value: True),
        ):
            yield patch.object(remap, name, self.answer(name, result))

    def run(self):
        """Run main under the simulated host and return (status, receipt)."""
        permissions = self.output / "hs274-core-permissions.json"
        permissions.write_text(json.dumps(self.permissions))
        active = []
        try:
            for item in self.patches():
                item.start()
                active.append(item)
            with redirect_stdout(io.StringIO()):
                status = remap.main()
        finally:
            for item in reversed(active):
                item.stop()
        receipt = self.output / "hs274-remap.json"
        return status, json.loads(receipt.read_text()) if receipt.exists() else None


DEVELOPMENT = {"HS274_DEVELOPMENT_ROOT": "/development"}
CLI = "/runtime/cli"
CAPTURE = [CLI, "--hs274-capture", "25"]


class Official(unittest.TestCase):
    def test_official_runtime_observes_without_touching_services(self):
        world = World(self)
        status, report = world.run()
        self.assertNotIn("observation_error", report)
        self.assertEqual(status, 0)
        self.assertEqual(
            report,
            {
                "hs274_fixed": False,
                "physical_keyboard_validated": False,
                "combination_fixture": False,
                "overlap_fixture": False,
                "repeat_fixture": False,
                "modifier_fixture": False,
                "ignored_fixture": False,
                "baseline_fixture": False,
                "baseline_source": "forced",
                "runtime": {
                    name: "/runtime/" + name for name in ("core_app", "core", "console", "cli")
                },
                "input_fixture": DEVICE,
                "processes": {
                    name: {"exit": 128 + signal.SIGTERM}
                    for name in (
                        "provider",
                        "input",
                        "core-daemon",
                        "console-user-server",
                        "core-agent",
                    )
                },
                "configuration_removed": True,
                "device_query": {
                    "exit": 0,
                    "stdout": json.dumps(world.devices),
                    "stderr": "warn",
                },
                "fixture_recognized_as_input": True,
                "native": world.native,
                "ledger_lines": ["escape", "U:escape"],
            },
        )
        for name in (
            "disable_installed_peers",
            "check_runtime_processes",
            "verify_disabled",
            "enter",
            "validate_capture",
            "observe",
        ):
            self.assertNotIn(name, world.names())
        self.assertEqual((world.output / "hs274-remap-native.json.start").read_text(), "run\n")
        self.assertEqual((world.output / "hs274-remap-native.json.abort").read_text(), "abort\n")

    def test_processes_start_in_dependency_order(self):
        world = World(self)
        world.run()
        daemon = (
            "/Library/Application Support/org.pqrs/Karabiner-DriverKit-VirtualHIDDevice/"
            "Applications/Karabiner-VirtualHIDDevice-Daemon.app/Contents/MacOS/"
            "Karabiner-VirtualHIDDevice-Daemon"
        )
        starts = [event[1:3] for event in world.calls if event[0] == "start"]
        native = str(world.output / "hs274-remap-native.json")
        self.assertEqual(
            starts,
            [
                ("provider", ["sudo", "-n", daemon]),
                (
                    "input",
                    [
                        "sudo",
                        "-n",
                        "env",
                        "GITHUB_ACTIONS=true",
                        str(world.output / "hs274-hid-stream"),
                        native,
                        "--remap",
                    ],
                ),
                ("core-daemon", ["sudo", "-n", "/runtime/core"]),
                ("console-user-server", ["/runtime/console"]),
                ("core-agent", ["/runtime/core"]),
            ],
        )
        query = world.event("query")
        self.assertEqual(query[1], [CLI, "--list-connected-devices"])
        self.assertEqual(
            query[2], {"capture_output": True, "text": True, "timeout": 3, "check": False}
        )
        self.assertIn(("wait", "input", 12), world.calls)
        self.assertIn(("wait", "input", 10), world.calls)


if __name__ == "__main__":
    unittest.main()
