# tools/diagnostics/hs274/session/tests/remap/hs274_remap_scenarios_test.py
"""Development runtime scenarios of the simulated observation: stream, consumer, baseline."""

from pathlib import Path
import unittest

from hs274_remap_main_test import CAPTURE, CLI, DEVELOPMENT, World


class Development(unittest.TestCase):
    def run_world(self, world):
        status, report = world.run()
        self.assertNotIn("observation_error", report)
        self.assertEqual(status, 0)
        return report

    def test_registration_and_services_bracket_the_whole_observation(self):
        world = World(self, **DEVELOPMENT)
        report = self.run_world(world)
        names = world.names()
        self.assertEqual(names[:2], ["runtime_paths", "enter"])
        self.assertEqual(names[2:4], ["disable_installed_peers", "check_runtime_processes"])
        self.assertEqual(names[4], "start")
        stages = [event[1][2:] for event in world.calls if event[0] == "check_runtime_processes"]
        self.assertEqual(
            stages,
            [("before", False), ("ready", True), ("after-input", True), ("after-cleanup", False)],
        )
        self.assertEqual(names.count("verify_registration_block"), 2)
        self.assertEqual(names.count("verify_disabled"), 2)
        self.assertLess(world.calls.index(("leave", "registration")), len(names) - 1)
        self.assertEqual(
            world.calls.index(("stop", "provider")) + 1,
            world.calls.index(("leave", "registration")),
        )
        self.assertEqual(report["key_inventories"], ["inventory"])
        self.assertEqual(report["physical_capture"], {"capture": "plain"})
        self.assertEqual(report["baseline_probes"], ["observation"])
        self.assertEqual(report["physical_stream"], {"stream": "ok"})
        self.assertEqual(report["physical_interruption"], {"interrupted": "ok"})
        for name in ("read_inventories", "validate_capture", "read_observation_baselines"):
            self.assertEqual(world.event(name)[1], ("core output", 41))
        self.assertEqual(
            world.event("validate_stream")[1], ("physical-stream", {"capture": "plain"})
        )

    def test_stream_is_drained_then_an_observer_is_interrupted(self):
        world = World(self, **DEVELOPMENT)
        report = self.run_world(world)
        self.assertEqual(world.event("disconnected_capture")[1][0], CAPTURE)
        streams = [
            event[1:] for event in world.calls if event[0] == "start" and "stream" in event[1]
        ]
        self.assertEqual(
            streams,
            [
                ("physical-stream", CAPTURE, True, True),
                ("interrupted-stream", CAPTURE, True, True),
            ],
        )
        self.assertEqual(
            [event[1:] for event in world.calls if event[0] == "observe"],
            [
                ("hs274-remap-physical-stream.log", "physical-stream", 10, True),
                ("hs274-remap-physical-stream.log", "physical-stream", 10, True),
                ("hs274-remap-interrupted-stream.log", "interrupted-stream", 10, True),
            ][: len([n for n in world.names() if n == "observe"])],
        )
        names = world.names()
        start = world.calls.index(("stop", "physical-stream"))
        self.assertLess(start, names.index("validate_successor"))
        self.assertEqual(report["stream_opened"], {"lease": "2", "stream": "physical-stream"})
        self.assertEqual(
            report["interruption_opened"], {"lease": "3", "stream": "interrupted-stream"}
        )
        self.assertEqual(
            world.event("validate_successor")[1],
            (report["stream_opened"], report["interruption_opened"]),
        )
        self.assertEqual(
            world.event("validate_interruption")[1],
            ("interrupted-stream", report["interruption_opened"]),
        )
        self.assertIn(("wait", "interrupted-stream", 10), world.calls)
        self.assertIn("--remap-hold", world.processes["input"].command)

    def test_hammerspoon_consumer_owns_the_stream(self):
        world = World(self, HS274_HAMMERSPOON_APP="/Apps/H.app", **DEVELOPMENT)
        report = self.run_world(world)
        self.assertEqual(world.event("hammerspoon")[1:3], (Path("/Apps/H.app"), Path(CLI)))
        self.assertEqual(world.event("observe")[4], False)
        self.assertEqual(
            world.event("validate_consumer")[1:],
            (
                (report["hammerspoon"], {"capture": "plain"}),
                {"held": False, "modifiers": False, "overlap": False, "combinations": False},
            ),
        )

    def test_ignored_fixture_leaves_the_ledger_empty(self):
        world = World(self, HS274_IGNORED_FIXTURE="true", **DEVELOPMENT)
        world.ledger = None
        report = self.run_world(world)
        self.assertEqual(report["ignored_fixture"], True)
        self.assertEqual(report["ledger_lines"], [])
        self.assertIn("--ignored-hold", world.processes["input"].command)
        profile = world.event("validate_native_output")
        self.assertEqual(profile[1], (world.native, True))

    def test_modifier_scenarios(self):
        for flag, extra in (
            ("--modifiers-hold", {}),
            ("--overlap-hold", {"HS274_OVERLAP_FIXTURE": "true"}),
            ("--combinations-hold", {"HS274_COMBINATION_FIXTURE": "true"}),
        ):
            with self.subTest(flag=flag):
                overlap, combinations = flag == "--overlap-hold", flag == "--combinations-hold"
                world = World(
                    self,
                    HS274_MODIFIER_FIXTURE="true",
                    HS274_HAMMERSPOON_APP="/Apps/H.app",
                    **DEVELOPMENT,
                    **extra,
                )
                if combinations:
                    world.ledger = ["escape", "U:escape"] * 2
                report = self.run_world(world)
                self.assertEqual(
                    (report["overlap_fixture"], report["combination_fixture"]),
                    (overlap, combinations),
                )
                self.assertIs(report["modifier_fixture"], True)
                self.assertIn(flag, world.processes["input"].command)
                options = {"overlap": overlap, "combinations": combinations}
                self.assertEqual(world.event("modifier_drain")[1:], ((41,), options))
                self.assertEqual(
                    world.event("validate_modifier_capture")[1:],
                    (("core output", 41), options),
                )
                self.assertEqual(report["physical_capture"], {"capture": "modifiers"})
                self.assertEqual(
                    world.event("validate_native_output")[2],
                    {"modifiers": True, "repeat": False, **options},
                )
                self.assertEqual(
                    world.event("validate_consumer")[2],
                    {"held": False, "modifiers": True, **options},
                )

    def test_repeat_scenario_holds_the_key(self):
        world = World(
            self, HS274_REPEAT_FIXTURE="true", HS274_HAMMERSPOON_APP="/H.app", **DEVELOPMENT
        )
        report = self.run_world(world)
        self.assertIs(report["repeat_fixture"], True)
        self.assertIn("--repeat-hold", world.processes["input"].command)
        self.assertIs(world.event("validate_native_output")[2]["repeat"], True)


class Baseline(unittest.TestCase):
    def test_held_baseline_without_a_consumer_captures_no_stream(self):
        world = World(self, HS274_BASELINE_FIXTURE="true", **DEVELOPMENT)
        world.ledger = None
        status, report = world.run()
        self.assertNotIn("observation_error", report)
        self.assertEqual(status, 0)
        self.assertIn("--baseline-held", world.processes["input"].command)
        self.assertNotIn("observe", world.names())
        self.assertNotIn("disconnected_capture", world.names())
        wait = world.event("wait_baseline")
        self.assertEqual(wait[1][0], world.output / "hs274-remap-core-daemon.log")
        self.assertEqual((wait[1][2:], wait[2]), ((41, 20), {"source": "forced"}))
        self.assertEqual(report["baseline_probe"], {"final": "baseline"})
        self.assertEqual(report["physical_capture"], {"capture": "held"})
        self.assertNotIn("validate_native_output", world.names())
        self.assertEqual(
            world.event("validate_baseline_capture")[1], ("core output", 41, world.released)
        )
        self.assertEqual(
            world.event("read_baseline")[1:], (("core output", 41), {"source": "forced"})
        )

    def test_held_baseline_through_the_stream(self):
        world = World(
            self,
            HS274_BASELINE_FIXTURE="true",
            HS274_BASELINE_SOURCE="kernel",
            HS274_HAMMERSPOON_APP="/H.app",
            **DEVELOPMENT,
        )
        world.ledger = None
        status, report = world.run()
        self.assertNotIn("observation_error", report)
        self.assertEqual(status, 0)
        self.assertEqual(report["baseline_source"], "kernel")
        self.assertEqual(report["held_stream_boundary"], 5)
        self.assertIn("--baseline-held-drain", world.processes["input"].command)
        self.assertEqual(world.event("require_stream_held_baseline")[1][1], 41)
        self.assertEqual(world.event("fixture_drain")[2], {"held": True})
        self.assertEqual(world.event("wait_baseline")[2], {"source": "kernel"})
        self.assertEqual(world.event("validate_consumer")[2]["held"], True)


if __name__ == "__main__":
    unittest.main()
