# tools/diagnostics/hs274/session/tests/remap/hs274_remap_refusals_test.py
"""Every refusal of the simulated observation is reported and undoes what it started."""

from contextlib import contextmanager
import json
import subprocess
import unittest

from hs274_remap_main_test import DEVELOPMENT, World

APP = {"HS274_HAMMERSPOON_APP": "/H.app"}
FAILED = 1


class Host(unittest.TestCase):
    def refused(self, message, world=None, **environment):
        world = world or World(self, **environment)
        with self.assertRaises(RuntimeError) as caught:
            world.run()
        self.assertEqual(str(caught.exception), message)
        self.assertEqual(world.calls, [])
        self.assertFalse((world.output / "hs274-remap.json").exists())

    def test_only_the_disposable_actions_console_user_may_observe(self):
        message = "Remapping observation requires the disposable Actions console user"
        for change in ({"platform": "linux"}, {"euid": 0}):
            world = World(self)
            vars(world).update(change)
            self.refused(message, world)
        self.refused(message, GITHUB_ACTIONS="false")

    def test_modes_are_explicit_and_exclusive(self):
        modifier = {"HS274_MODIFIER_FIXTURE": "true", **APP}
        cases = [
            ("Invalid ignored fixture mode", {"HS274_IGNORED_FIXTURE": "yes"}),
            ("Invalid baseline fixture mode", {"HS274_BASELINE_FIXTURE": "1"}),
            ("Invalid modifier fixture mode", {"HS274_MODIFIER_FIXTURE": "1"}),
            ("Overlapping Shift requires the modifier fixture", {"HS274_OVERLAP_FIXTURE": "1"}),
            ("Overlapping Shift requires the modifier fixture", {"HS274_OVERLAP_FIXTURE": "true"}),
            (
                "Key combinations require a distinct modifier fixture",
                {"HS274_COMBINATION_FIXTURE": "x", **modifier},
            ),
            (
                "Key combinations require a distinct modifier fixture",
                {"HS274_COMBINATION_FIXTURE": "true"},
            ),
            (
                "Key combinations require a distinct modifier fixture",
                {"HS274_COMBINATION_FIXTURE": "true", "HS274_OVERLAP_FIXTURE": "true", **modifier},
            ),
            (
                "Native Hammerspoon capture requires the development stream fixture",
                APP,
            ),
            (
                "Invalid explicit baseline acquisition source",
                {"HS274_BASELINE_FIXTURE": "true", "HS274_BASELINE_SOURCE": "cache"},
            ),
            (
                "Invalid explicit baseline acquisition source",
                {"HS274_BASELINE_SOURCE": "kernel"},
            ),
            (
                "Held baseline acquisition requires the managed fixture",
                {"HS274_BASELINE_FIXTURE": "true", "HS274_IGNORED_FIXTURE": "true"},
            ),
        ]
        for name, value in (
            ("HS274_BASELINE_FIXTURE", "true"),
            ("HS274_IGNORED_FIXTURE", "true"),
            ("HS274_HAMMERSPOON_APP", ""),
        ):
            cases.append(
                (
                    "Modifier fixture requires its own managed native consumer scenario",
                    {**modifier, name: value},
                )
            )
        repeat = {"HS274_REPEAT_FIXTURE": "true", **APP}
        for change in (
            {"HS274_REPEAT_FIXTURE": "x"},
            {**modifier, **repeat},
            {**repeat, "HS274_BASELINE_FIXTURE": "true"},
            {**repeat, "HS274_IGNORED_FIXTURE": "true"},
            {**repeat, "HS274_HAMMERSPOON_APP": ""},
        ):
            cases.append(
                ("OS autorepeat requires its own managed native consumer scenario", change)
            )
        for message, environment in cases:
            with self.subTest(message=message, environment=environment):
                self.refused(message, **environment)


class Observation(unittest.TestCase):
    def failed(self, world, error):
        status, report = world.run()
        self.assertEqual(status, FAILED)
        self.assertEqual(report["observation_error"], error)
        return report

    def undone(self, world, report):
        """Whatever started is stopped, in reverse order, and the profile removed."""
        started = [event[1] for event in world.calls if event[0] == "start"]
        stopped = [event[1] for event in world.calls if event[0] == "stop"]
        self.assertEqual(sorted(started), sorted(stopped))
        self.assertFalse((world.home / ".config/karabiner/karabiner.json").exists())
        if "enter" in world.names():
            self.assertIn(("leave", "registration"), world.calls)

    def test_development_requirements_are_reported_before_any_process(self):
        for message, environment in (
            (
                "Ignored fixture capture requires the development stream",
                {"HS274_IGNORED_FIXTURE": "true"},
            ),
            (
                "Held baseline acquisition requires the development core",
                {"HS274_BASELINE_FIXTURE": "true"},
            ),
        ):
            world = World(self, **environment)
            self.failed(world, "RuntimeError: " + message)
            self.assertNotIn("start", world.names())

    def test_missing_permission_or_leftover_artifact_stops_at_once(self):
        world = World(self)
        world.permissions = {"checks": {"direct": {"permissions_granted": 1}}}
        self.failed(world, "RuntimeError: Direct core permissions were not granted")
        self.assertNotIn("start", world.names())
        for name in (
            "hs274-remap-native.json",
            "hs274-remap-native.json.ready.json",
            "hs274-remap-native.json.start",
            "hs274-remap-native.json.abort",
            "hs274-remap-native.json.drained",
            "hs274-remap-ledger.log",
        ):
            world = World(self)
            (world.output / name).write_text("{}")
            self.failed(world, "RuntimeError: A remapping fixture artifact already exists")
            self.assertNotIn("start", world.names())

    def test_refused_service_release_still_restores_registration(self):
        world = World(self, **DEVELOPMENT)
        world.failures["disable_installed_peers"] = RuntimeError("refused")
        self.failed(world, "RuntimeError: refused")
        self.assertIn(("leave", "registration"), world.calls)
        self.assertNotIn("start", world.names())

    def test_fixture_readiness_contract(self):
        for key, environment, message in (
            ("renamed", {}, "Input fixture metadata was not renamed"),
            (
                "hold_for_drain",
                DEVELOPMENT,
                "Input fixture did not retain its lifetime for stream drain",
            ),
            (
                "baseline_held",
                {"HS274_BASELINE_FIXTURE": "true", **DEVELOPMENT},
                "Input fixture did not hold Space before core startup",
            ),
        ):
            world = World(self, **environment)
            world.device[key] = 1
            report = self.failed(world, "RuntimeError: " + message)
            self.undone(world, report)
            self.assertNotIn("core-daemon", world.processes)

    def test_device_list_is_retried_until_the_fixture_is_physical(self):
        world = World(self)
        physical = world.devices[0]["device_identifiers"]
        world.queries = [
            subprocess.TimeoutExpired("cli", 3),
            "not json",
            json.dumps({"a": 1}),
            json.dumps(["x", {"device_identifiers": {**physical, "product_id": 9}}]),
            json.dumps([{"device_identifiers": {**physical, "is_virtual_device": True}}]),
            json.dumps([{"device_identifiers": physical}] * 2),
        ]
        status, report = world.run()
        self.assertEqual(status, 0)
        self.assertEqual(world.names().count("query"), 7)
        self.assertEqual(world.calls.count(("sleep", 0.2)), 5)

    def test_an_unrecognized_fixture_is_reported_after_the_deadline(self):
        world = World(self)
        world.devices = []
        report = self.failed(
            world, "RuntimeError: Karabiner did not recognize the renamed input fixture"
        )
        self.assertIs(report["fixture_recognized_as_input"], False)
        self.undone(world, report)
        self.assertIn(("wait", "input", 10), world.calls)
        self.assertEqual((world.output / "hs274-remap-native.json.abort").read_text(), "abort\n")
        self.assertNotIn("native", report)
        queries = [event[2]["timeout"] for event in world.calls if event[0] == "query"]
        self.assertTrue(all(0.01 <= value <= 3 for value in queries))
        self.assertLess(queries[-1], 3)

    def test_a_device_query_that_always_times_out_is_retained(self):
        world = World(self)
        world.queries = [subprocess.TimeoutExpired("cli", 3)] * 100
        report = self.failed(
            world, "RuntimeError: Karabiner did not recognize the renamed input fixture"
        )
        self.assertEqual(report["device_query"], {"timed_out": True})

    def test_a_held_space_the_core_cannot_acquire_is_refused(self):
        world = World(self, HS274_BASELINE_FIXTURE="true", **DEVELOPMENT)
        world.held = {41: 0, 44: 0}
        report = self.failed(
            world, "RuntimeError: Core could not acquire the deliberately held Space"
        )
        self.undone(world, report)
        self.assertEqual(report["native"], world.native)

    def test_a_successor_without_the_next_lease_is_refused(self):
        world = World(self, **DEVELOPMENT)
        world.lease = "1"
        report = self.failed(
            world,
            "RuntimeError: Successor capture did not acquire the next lease in the isolated daemon",
        )
        self.undone(world, report)
        self.assertFalse((world.output / "hs274-remap-native.json.start").exists())

    def test_failed_native_fixture_or_missing_drain_release(self):
        world = World(self)
        world.fixture_exit = 2
        report = self.failed(world, "RuntimeError: Native Escape/Space fixture did not pass")
        self.undone(world, report)
        world = World(self, **DEVELOPMENT)
        world.native = {"space_pair_observed": True, "drain_released": 1}
        self.failed(world, "RuntimeError: Native fixture did not confirm stream drain release")

    def test_interrupted_observer_must_report_its_loss(self):
        world = World(self, **DEVELOPMENT)
        world.interrupted_exit = 0
        self.failed(world, "RuntimeError: Interrupted capture did not exit with a reported failure")
        world = World(self, **DEVELOPMENT)
        world.diagnostic = "Physical capture failed: other"
        report = self.failed(world, "RuntimeError: Interrupted capture diagnostic is missing")
        self.undone(world, report)

    def test_the_owned_ledger_must_hold_exactly_the_escape_pair(self):
        message = "RuntimeError: The owned physical ledger did not contain the expected Escape pair"
        for ledger, environment in (
            (["escape"], {}),
            (None, {}),
            (["escape", "escape"], {}),
            (["escape", "U:escape"], {"HS274_IGNORED_FIXTURE": "true", **DEVELOPMENT}),
        ):
            world = World(self, **environment)
            world.ledger = ledger
            report = self.failed(world, message)
            self.assertEqual(report["ledger_lines"], ledger or [])
            self.undone(world, report)

    def test_a_late_ledger_is_awaited_for_three_seconds(self):
        world = World(self)
        world.ledger = ["escape"]
        self.failed(
            world,
            "RuntimeError: The owned physical ledger did not contain the expected Escape pair",
        )
        self.assertGreaterEqual(world.calls.count(("sleep", 0.1)), 29)
        for combinations, lines in ((False, 2), (True, 4)):
            environment = {}
            if combinations:
                environment = {
                    "HS274_MODIFIER_FIXTURE": "true",
                    "HS274_COMBINATION_FIXTURE": "true",
                    **APP,
                    **DEVELOPMENT,
                }
            world = World(self, **environment)
            world.ledger = ["escape", "U:escape"] * (lines // 2)
            self.assertEqual(world.run()[0], 0)
            self.assertNotIn(("sleep", 0.1), world.calls)

    def test_stream_client_must_stop_on_terminate(self):
        world = World(self, **APP, **DEVELOPMENT)
        world.stream_exit = 1
        self.failed(
            world,
            "RuntimeError: Physical stream client did not stop before fixture release",
        )

    def test_the_final_stream_exit_is_checked_too(self):
        world = World(self, **DEVELOPMENT)

        def exit_changes(*args, **kwargs):
            report = world.report
            report["processes"]["physical-stream"]["exit"] = 1

        original = world.owned_process

        @contextmanager
        def keep(command, name, output, report, **options):
            world.report = report
            with original(command, name, output, report, **options) as process:
                yield process

        world.owned_process = keep
        world.answer = wrap(world.answer, "validate_stream", exit_changes)
        self.failed(world, "RuntimeError: Physical stream client did not stop gracefully")

    def test_held_release_before_the_stream_boundary_is_refused(self):
        world = World(self, HS274_BASELINE_FIXTURE="true", **APP, **DEVELOPMENT)
        world.ledger, world.boundary = None, 10
        self.failed(world, "ValueError: Held fixture released Space before stream acquisition")
        self.assertNotIn("validate_stream", world.names())

    def test_status_requires_the_observed_space_pair(self):
        world = World(self)
        world.native = {"space_pair_observed": 1}
        status, report = world.run()
        self.assertNotIn("observation_error", report)
        self.assertEqual(status, FAILED)

    def test_native_logs_are_retained_and_copy_failures_reported(self):
        world = World(self)
        logs = world.home / ".local/share/karabiner/log"
        logs.mkdir(parents=True)
        (logs / "core_service.log").write_text("user core")
        (logs / "console_user_server.log").write_text("console")
        (world.output / "hs274-remap-user-console.log").mkdir()
        status, report = world.run()
        self.assertEqual(status, 0)
        self.assertEqual((world.output / "hs274-remap-user-core.log").read_text(), "user core")
        self.assertEqual(list(report["log_copy_errors"]), ["user-console"])
        self.assertIn("directory", report["log_copy_errors"]["user-console"])
        self.assertFalse((world.output / "hs274-remap-system-core.log").exists())

    def test_the_receipt_is_never_overwritten(self):
        world = World(self)
        (world.output / "hs274-remap.json").write_text("old")
        with self.assertRaises(FileExistsError):
            world.run()
        self.assertEqual((world.output / "hs274-remap.json").read_text(), "old")

    def test_the_receipt_is_indented_json_with_a_final_newline(self):
        world = World(self)
        world.run()
        data = (world.output / "hs274-remap.json").read_bytes()
        self.assertTrue(data.startswith(b'{\n  "hs274_fixed": false,'))
        self.assertTrue(data.endswith(b"}\n"))


def wrap(answer, wanted, effect):
    """Run an extra effect inside one recorded collaborator call."""

    def build(name, result=None):
        call = answer(name, result)
        if name != wanted:
            return call

        def extended(*args, **kwargs):
            effect(*args, **kwargs)
            return call(*args, **kwargs)

        return extended

    return build


if __name__ == "__main__":
    unittest.main()
