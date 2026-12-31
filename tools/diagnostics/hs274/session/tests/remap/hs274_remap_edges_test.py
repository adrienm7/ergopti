# tools/diagnostics/hs274/session/tests/remap/hs274_remap_edges_test.py
"""Exact deadlines, default modes and late evidence of the simulated observation."""

import json
from pathlib import Path
import runpy
import sys
import tempfile
import unittest
from unittest.mock import patch

from hs274_remap_main_test import DEVELOPMENT, World, remap
from hs274_remap_refusals_test import wrap
from hs274_remap_units_test import DEVICE
from hs274_remap_waits_test import Clock, process

APP = {"HS274_HAMMERSPOON_APP": "/H.app"}
COMBINATIONS = {
    "HS274_MODIFIER_FIXTURE": "true",
    "HS274_COMBINATION_FIXTURE": "true",
    **APP,
    **DEVELOPMENT,
}


class Defaults(unittest.TestCase):
    def test_the_fixture_is_managed_unless_stated_ignored(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            (profile,) = remap.fixture_profile(DEVICE, root / "ledger")["profiles"]
            self.assertIs(profile["devices"][0]["ignore"], False)
            with patch.object(remap.Path, "home", return_value=root):
                with remap.owned_configuration(DEVICE, root / "ledger", {}):
                    written = json.loads((root / ".config/karabiner/karabiner.json").read_text())
        self.assertIs(written["profiles"][0]["devices"][0]["ignore"], False)


class Deadlines(Clock):
    def test_nothing_is_read_at_the_deadline_itself(self):
        with self.assertRaisesRegex(RuntimeError, "timed out"):
            remap.wait_ready(self.root / "ready", process(), 0)
        with self.assertRaisesRegex(RuntimeError, "timed out"):
            remap.wait_stream(self.root / "absent", process(), lambda value: True, 0)
        self.assertEqual(self.sleeps, [])


class Recognition(unittest.TestCase):
    def test_the_device_list_is_polled_for_twenty_five_seconds(self):
        world = World(self)
        world.devices, world.sleep = [], lambda seconds: None
        waits = []
        ready = remap.wait_ready
        with patch.object(
            remap,
            "wait_ready",
            lambda path, child, seconds: waits.append(seconds) or ready(path, child, seconds),
        ):
            world.run()
        self.assertEqual(waits, [20])
        timeouts = [event[2]["timeout"] for event in world.calls if event[0] == "query"]
        self.assertEqual(timeouts, [3] * 23 + [2, 1])

    def test_only_a_listed_fixture_row_is_recognized(self):
        world = World(self)
        foreign = {"vendor_id": 11, "product_id": 9}
        world.queries = ["5", json.dumps([{"device_identifiers": foreign}])]
        status, report = world.run()
        self.assertNotIn("observation_error", report)
        self.assertEqual((status, world.names().count("query")), (0, 3))


class Scenarios(unittest.TestCase):
    def test_a_managed_stream_probes_no_held_baseline(self):
        world = World(self, **APP, **DEVELOPMENT)
        status, report = world.run()
        self.assertEqual(status, 0)
        for name in ("wait_baseline", "require_stream_held_baseline", "validate_baseline_native"):
            self.assertNotIn(name, world.names())
        self.assertNotIn("baseline_probe", report)

    def test_the_held_baseline_is_judged_while_the_core_still_runs(self):
        world = World(self, HS274_BASELINE_FIXTURE="true", **DEVELOPMENT)
        world.ledger = None
        first = dict(world.native)

        def rewrite(*args):
            (world.output / "hs274-remap-native.json").write_text('{"space_pair_observed": false}')

        world.answer = wrap(world.answer, "validate_baseline_native", rewrite)
        status, report = world.run()
        self.assertNotIn("observation_error", report)
        self.assertEqual((status, report["native"]), (0, first))
        judged = [event[1] for event in world.calls if event[0] == "validate_baseline_native"]
        self.assertEqual(judged[0], (first, {"held": world.held}))
        self.assertEqual(len(judged), 2)
        self.assertLess(
            world.names().index("validate_baseline_native"),
            world.calls.index(("stop", "core-daemon")),
        )

    def test_an_abort_left_by_the_fixture_is_kept(self):
        world = World(self)
        finish = world.finish_input

        def finish_and_abort():
            finish()
            (world.output / "hs274-remap-native.json.abort").write_text("fixture\n")

        world.finish_input = finish_and_abort
        world.run()
        self.assertEqual((world.output / "hs274-remap-native.json.abort").read_text(), "fixture\n")


class Ledger(unittest.TestCase):
    def polls(self, world):
        return world.calls.count(("sleep", 0.1))

    def test_an_incomplete_ledger_is_polled_for_three_seconds(self):
        world = World(self)
        world.ledger = ["escape"]
        world.run()
        self.assertIn(self.polls(world), (30, 31))

    def test_the_ledger_is_judged_at_the_deadline_itself(self):
        world = World(self)
        world.ledger = ["escape"]
        original = world.sleep

        def jump(seconds):
            original(3.0 if seconds == 0.1 else seconds)

        world.sleep = jump
        world.run()
        self.assertEqual(world.calls.count(("sleep", 3.0)), 1)

    def test_a_combination_run_waits_for_all_four_lines(self):
        world = World(self, **COMBINATIONS)
        world.ledger = ["escape", "U:escape"]
        original = world.sleep

        def complete(seconds):
            with (world.output / "hs274-remap-ledger.log").open("a") as ledger:
                ledger.write("escape\nU:escape\n")
            original(seconds)

        world.sleep = complete
        status, report = world.run()
        self.assertNotIn("observation_error", report)
        self.assertEqual((status, len(report["ledger_lines"])), (0, 4))


class Logs(unittest.TestCase):
    def test_system_and_user_logs_are_copied_beside_the_receipt(self):
        world = World(self)
        copies = []
        is_file = Path.is_file

        def present(path):
            return path.name.endswith("_server.log") or "core_service" in path.name or is_file(path)

        with (
            patch.object(remap.Path, "is_file", present),
            patch.object(remap.shutil, "copyfile", lambda *pair: copies.append(pair)),
        ):
            world.run()
        user = world.home / ".local/share/karabiner/log"
        self.assertEqual(
            copies,
            [
                (
                    Path("/var/log/karabiner/core_service.log"),
                    world.output / "hs274-remap-system-core.log",
                ),
                (user / "core_service.log", world.output / "hs274-remap-user-core.log"),
                (
                    user / "console_user_server.log",
                    world.output / "hs274-remap-user-console.log",
                ),
            ],
        )


class Script(unittest.TestCase):
    def test_running_the_file_applies_the_host_guard(self):
        path = str(Path(remap.__file__))
        with (
            patch.object(sys, "platform", "linux"),
            self.assertRaisesRegex(RuntimeError, "disposable Actions console user"),
        ):
            runpy.run_path(path, run_name="__main__")


if __name__ == "__main__":
    unittest.main()
