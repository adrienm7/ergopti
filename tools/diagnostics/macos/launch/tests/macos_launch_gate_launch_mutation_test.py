#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_launch_gate_launch_mutation_test.py
"""One launch scenario over a simulated clock and process table.

open, sample, kill, the relocation and every native owner are fakes; the
verdict is replaced so each test reads the observation run() hands to it.
"""

import datetime
import signal
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_app_relocation as relocation  # noqa: E402
import macos_launch_gate as gate  # noqa: E402
from macos_launch_gate_launch_support import World, bundle_executables  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]


class Plain(World):
    def test_a_healthy_launch_is_observed_then_quit_and_reported(self):
        self.ready_at = 3.0
        report = self.launch()
        self.assertEqual(self.now, 18.0)
        self.assertEqual(len(report.pop("samples")), 19)
        self.assertEqual(
            report,
            {
                "scenario": "plain_open",
                "machine": "arm64",
                "open": {"code": 3, "stderr": "open says"},
                "owned_windows": "w",
                "quit_seconds": 0.5,
                "alive_after_window": True,
                "failures": ["verdict"],
            },
        )
        self.assertEqual(
            self.commands,
            [
                (["uname", "-m"], {"capture_output": True, "text": True}),
                (
                    ["open", str(self.app)],
                    {"capture_output": True, "text": True, "timeout": 15},
                ),
            ],
        )
        today = datetime.date.today().isoformat()
        self.seeded.assert_called_once_with("plain_open", self.home, "tag", today)
        evidence = self.observation.pop("quit_evidence")
        self.assertEqual(self.quits, [("the.id", (self.launcher, self.child), evidence)])
        self.assertIs(self.quits[0][2], evidence)
        self.assertEqual(
            self.observation,
            {
                "launcher_helpers": gate.helper_spellings(
                    [self.app / f"Contents/MacOS/{APP}"], self.home
                ),
                "alive_after_window": True,
                "quit_seconds": 0.5,
                "launcher_log": "configured\n",
                "boot_log": "boot",
                "driver_log": gate.ready_marker("plain_open"),
                "state_problems": ["damage"],
            },
        )
        state = self.seeded.return_value
        self.checked.assert_called_once_with("plain_open", state, self.home)
        self.collect.assert_called_once_with(
            self.output, state, self.home, (self.launcher, self.child)
        )
        self.assertEqual(self.killed, [])

    def test_samples_are_timed_from_the_opening_to_a_tenth(self):
        self.open_takes = 0.26
        report = self.launch()
        self.assertEqual(report["samples"][0], {"seconds": 0.3, "alive": True})

    def test_the_waits_are_measured_from_the_launch_on_any_clock(self):
        self.now = 1000.0
        self.ready_at = float("inf")
        report = self.launch()
        self.assertEqual(self.now, 1090.0)
        self.assertEqual(report["samples"][1]["seconds"], 1.0)
        self.now, self.table, self.dies_at = 1000.0, {}, {self.launcher: 1002.0}
        self.launch()
        self.assertEqual(self.now, 1006.0)

    def test_startup_without_a_marker_is_given_ninety_seconds(self):
        self.ready_at = float("inf")
        self.launch()
        self.assertEqual(self.now, 90.0)

    def test_the_wait_ends_on_the_launcher_verdict(self):
        self.ready_at = float("inf")
        self.launcher_log = f"{gate.LAUNCHER_FATAL} stop\n"
        self.launch()
        self.assertEqual(self.now, 0.0)

    def test_a_vanished_launcher_is_given_five_seconds_and_not_quit(self):
        self.ready_at = float("inf")
        self.dies_at = {self.launcher: 2.0}
        report = self.launch()
        self.assertEqual(self.now, 6.0)
        self.assertEqual(self.quits, [])
        self.assertIsNone(report["quit_seconds"])
        self.assertFalse(report["alive_after_window"])
        self.assertFalse(report["samples"][-1]["alive"])

    def test_a_missing_engine_alone_is_not_alive(self):
        self.dies_at = {self.child: 0.0}
        report = self.launch()
        self.assertFalse(report["alive_after_window"])
        self.assertFalse(report["samples"][0]["alive"])

    def test_survivors_are_sampled_killed_and_reported(self):
        self.quit_stops = False
        self.sample_error = OSError("no sample")
        self.collected = {"errors": ["collected"], "windows": "w"}
        report = self.launch()
        options = {"capture_output": True, "timeout": 60, "check": True}
        self.assertEqual(
            [call for call in self.commands if call[0][0] == "sample"],
            [
                (["sample", "41", "2", "-file", str(self.output / "sample-launcher.txt")], options),
                (
                    ["sample", "42", "2", "-file", str(self.output / "sample-hammerspoon.txt")],
                    options,
                ),
            ],
        )
        self.assertEqual(self.killed, [(41, signal.SIGKILL), (42, signal.SIGKILL)])
        expected = [
            "collected",
            "launcher sample failed: OSError: no sample",
            "hammerspoon sample failed: OSError: no sample",
        ]
        self.assertEqual(report["diagnostic_errors"], expected)
        self.assertEqual(report["failures"], ["verdict"] + expected)

    def test_a_process_that_left_before_its_kill_is_accepted(self):
        self.quit_stops = False

        def gone(pid):
            self.remove(pid)
            raise ProcessLookupError

        self.kill_effect = gone
        self.assertNotIn("diagnostic_errors", self.launch())

    def test_an_opening_or_collection_that_fails_is_a_failure(self):
        self.open_error = OSError("no open")
        self.collect = mock.Mock(side_effect=OSError("no disk"))
        report = self.launch()
        self.assertEqual(
            report["failures"],
            ["verdict", "OSError: no open", "Evidence collection failed: OSError: no disk"],
        )
        self.assertEqual((report["quit_seconds"], report["alive_after_window"]), (None, False))


class Admission(World):
    def refused(self, message):
        with self.assertRaisesRegex(RuntimeError, f"^{message}$"):
            self.launch()
        self.assertEqual(self.commands, [])

    def test_both_executables_are_required(self):
        for executable in (self.launcher, self.child):
            with self.subTest(executable=executable.name):
                executable.unlink()
                self.refused("Installed application is missing its executables")
                executable.write_text("inert")

    def test_a_runner_with_a_log_or_a_running_process_is_refused(self):
        for table in ({self.launcher: [1]}, {self.child: [2]}):
            self.table = table
            self.refused("The launch gate requires a fresh runner")
        self.table = {}
        log = gate.logs_folder(self.home) / gate.LAUNCHER_LOG_NAME
        log.parent.mkdir(parents=True)
        log.write_text("old")
        self.refused("The launch gate requires a fresh runner")


class Native(World):
    PRODUCT = {"product": 1}
    SUMMARY = {"measurement": {"m": 1}, "process_retired": True, "preference_restored": True}

    def setUp(self):
        super().setUp()
        self.preference = mock.Mock()
        self.product = mock.Mock(return_value=self.PRODUCT)
        self.build = mock.Mock(return_value="sender")
        self.boundary = mock.Mock(return_value={"answer": 1})
        self.qualified = mock.Mock(return_value={"native_startup_bootstrap": self.SUMMARY})

    def native(self):
        made = mock.Mock(return_value=self.preference)
        report = self.launch(
            "clean",
            AppleScriptPreference=made,
            installed_product=self.product,
            build_consent_sender=self.build,
            observe_consent_boundary=self.boundary,
            qualify_native_features=self.qualified,
        )
        made.assert_called_once_with(gate.HS_DOMAIN)
        return report

    def settled(self):
        return self.qualified.call_args.args[4]

    def test_the_native_owners_run_and_their_proofs_are_reported(self):
        report = self.native()
        self.product.assert_called_once_with(self.app, gate.HS_DOMAIN)
        self.build.assert_called_once_with(self.output)
        self.preference.enable.assert_called_once_with()
        self.preference.restore.assert_called_once_with()
        self.boundary.assert_called_once_with("sender", 42, self.child)
        self.qualified.assert_called_once_with(
            self.app, self.output, "clean", (self.launcher, self.child), True
        )
        proof = {"m": 1, "preference_restored": True}
        expected = {
            "installed_product": self.PRODUCT,
            "native_child_pid": 42,
            "appleevent_consent_boundary": {"answer": 1},
            "native_startup_bootstrap": self.SUMMARY,
            gate.FEATURE_PROOF_KEYS["clean"]: proof,
        }
        for key, value in expected.items():
            self.assertEqual(report[key], value, key)
        self.assertNotIn("native_scripting_preference_error", report)

    def test_each_refusing_owner_is_recorded_without_stopping_the_launch(self):
        self.product.side_effect = OSError("product")
        self.build.side_effect = OSError("build")
        self.preference.enable.side_effect = OSError("enable")
        report = self.native()
        self.assertEqual(report["installed_product_error"], "R:product")
        self.assertEqual(report["appleevent_consent_boundary_error"], "R:build")
        self.assertEqual(report["native_scripting_preference_error"], "R:enable")
        self.assertEqual(report["open"]["code"], 3)
        self.boundary.assert_not_called()

    def test_a_refusing_boundary_is_recorded(self):
        self.boundary.side_effect = OSError("send")
        self.assertEqual(self.native()["appleevent_consent_boundary_error"], "R:send")

    def test_the_boundary_needs_exactly_one_engine_process(self):
        self.child_pids = [42, 43]
        report = self.native()
        self.boundary.assert_not_called()
        self.assertNotIn("native_child_pid", report)
        self.assertEqual(
            report["appleevent_consent_boundary_error"],
            "R:The consent boundary requires the launcher's single exact child",
        )

    def test_a_dead_application_receives_no_event(self):
        self.dies_at = {self.launcher: 0.0}
        report = self.native()
        self.boundary.assert_not_called()
        self.assertNotIn("native_child_pid", report)
        self.preference.restore.assert_called_once_with()

    def test_the_engine_is_reaped_again_when_evidence_collection_fails(self):
        self.quit_stops = False
        attempts = []

        def stubborn_once(pid):
            attempts.append(pid)
            if attempts.count(pid) > 1:
                self.remove(pid)
                raise ProcessLookupError

        self.kill_effect = stubborn_once
        report = self.native()
        self.assertEqual(attempts.count(42), 2)
        self.preference.restore.assert_called_once_with()
        self.assertTrue(self.settled())
        self.assertNotIn("native_scripting_preference_error", report)

    def test_a_writer_that_will_not_stop_keeps_the_preference(self):
        self.quit_stops = False
        self.kill_effect = lambda pid: None
        report = self.native()
        self.preference.restore.assert_not_called()
        self.assertFalse(self.settled())
        self.assertEqual(
            report["native_scripting_preference_error"],
            "preference restoration failed: "
            "The native preference writer did not stop before restoration",
        )
        waits = [s for s in self.sleeps if s != 1]
        self.assertEqual(set(waits), {0.05})
        self.assertAlmostEqual(sum(waits), 10, delta=0.1)
        self.assertIn((42, signal.SIGKILL), self.killed[2:])

    def test_a_writer_alive_at_the_tenth_second_is_already_too_late(self):
        self.quit_stops = False
        self.kill_effect = lambda pid: None
        waits = []

        def five_seconds(requested):
            if requested < 1:
                waits.append(requested)
                self.now += 5.0
            else:
                self.now += requested

        self.sleep = five_seconds
        self.native()
        self.assertEqual(len(waits), 2)

    def test_a_restoration_failure_follows_the_earlier_refusal(self):
        self.preference.enable.side_effect = OSError("enable")
        self.preference.restore.side_effect = OSError("disk")
        report = self.native()
        self.assertEqual(
            report["native_scripting_preference_error"],
            "R:enable; preference restoration failed: disk",
        )
        self.assertFalse(self.settled())


class Relocated(World):
    def setUp(self):
        super().setUp()
        self.opened = self.root / f"moved/{APP}.app"
        self.running = self.root / f"running/{APP}.app"
        self.own = self.root / f"own/{APP}.app"
        self.moved = mock.Mock()
        self.moved.enter.return_value = self.opened
        self.moved.candidates.return_value = [self.opened]
        self.moved.own_copy = None
        self.found = [self.running]
        self.waits = []

    def running_bundle(self, find, *timeout):
        self.waits.append(timeout)
        find("table")
        return self.found.pop(0)

    def relocated(self, scenario="translocated"):
        with mock.patch.object(relocation, "Relocation", return_value=self.moved) as made:
            report = self.launch(scenario, running_bundle=self.running_bundle)
        made.assert_called_once_with(scenario, self.app, self.home)
        return report

    def helpers(self, *bundles):
        return gate.helper_spellings([bundle_executables(b)[0] for b in bundles], self.home)

    def test_the_bundle_that_runs_is_followed_and_the_location_left(self):
        self.runs = [self.running]
        report = self.relocated()
        self.moved.candidates.assert_called_once_with(self.opened)
        self.moved.find_running.assert_called_once_with(self.opened, "table")
        self.assertEqual(report["opened_bundle"], str(self.opened))
        self.assertEqual(report["running_bundle"], str(self.running))
        self.assertEqual(self.commands[1][0], ["open", "-n", str(self.opened)])
        self.assertEqual(self.quits[0][1], bundle_executables(self.running))
        self.assertEqual(
            self.observation["launcher_helpers"], self.helpers(self.running, self.opened)
        )
        self.assertNotIn("own_copy", report)
        self.assertNotIn("launch_gate_error", self.observation)
        self.moved.leave.assert_called_once_with()

    def test_the_hand_over_to_the_own_copy_is_followed(self):
        self.moved.own_copy = self.own
        self.found = [self.running, self.own]
        self.runs = [self.running, self.own]
        report = self.relocated()
        self.assertEqual(self.waits, [(), (45,)])
        self.moved.find_own_copy.assert_called_once_with("table")
        self.assertEqual(report["own_copy"], str(self.own))
        self.assertEqual(self.quits[0][1], bundle_executables(self.own))
        self.assertEqual(self.observation["launcher_helpers"], self.helpers(self.own))

    def test_a_copy_that_never_takes_over_fails(self):
        self.moved.own_copy = self.own
        self.found = [self.running, None]
        report = self.relocated()
        self.assertIsNone(report["own_copy"])
        self.assertIn(
            "RuntimeError: the application did not hand over to its own copy in ~/Applications",
            report["failures"],
        )

    def test_only_a_translocation_requires_a_mount(self):
        message = "macOS did not run the approved download from an App Translocation mount"
        self.moved.own_copy = self.own
        for scenario, expected in (("translocated", True), ("spaced_accented_path", False)):
            with self.subTest(scenario=scenario):
                self.found = [None]
                self.now, self.table, self.runs = 0.0, {}, []
                report = self.relocated(scenario)
                self.assertIsNone(report["running_bundle"])
                self.assertEqual(message in report["failures"], expected)
                self.assertNotIn("own_copy", report)

    def test_a_half_entered_location_is_left_and_the_error_raised(self):
        self.moved.enter.side_effect = RuntimeError("half")
        with self.assertRaisesRegex(RuntimeError, "half"):
            self.relocated()
        self.moved.leave.assert_called_once_with()

    def test_an_application_that_will_not_stop_keeps_its_location(self):
        self.found = [None]
        self.runs = [self.opened]
        self.quit_stops = False
        for executable in bundle_executables(self.opened):
            with self.subTest(executable=executable.name):
                self.now, self.table, self.sleeps, self.found = 0.0, {}, [], [None]
                survivor = 41 if executable == bundle_executables(self.opened)[0] else 42
                self.kill_effect = lambda pid, kept=survivor: pid == kept or self.remove(pid)
                report = self.relocated("spaced_accented_path")
                self.moved.leave.assert_not_called()
                self.assertIn(
                    "Relocation could not be undone: RuntimeError: "
                    "the relocated application did not stop",
                    report["failures"],
                )
                waits = [s for s in self.sleeps if s != 1]
                self.assertEqual(set(waits), {0.05})
                self.assertAlmostEqual(sum(waits), 10, delta=0.1)

    def test_the_tenth_second_is_already_too_late_to_stop(self):
        self.found = [None]
        self.runs = [self.opened]
        self.quit_stops = False
        self.kill_effect = lambda pid: None
        waits = []

        def five_seconds(requested):
            if requested < 1:
                waits.append(requested)
                self.now += 5.0
            else:
                self.now += requested

        self.sleep = five_seconds
        self.relocated("spaced_accented_path")
        self.assertEqual(len(waits), 2)

    def test_a_location_that_cannot_be_undone_is_reported(self):
        self.found = [None]
        self.runs = []
        self.moved.leave.side_effect = OSError("busy")
        report = self.relocated("spaced_accented_path")
        self.assertIn("Relocation could not be undone: OSError: busy", report["failures"])


if __name__ == "__main__":
    unittest.main()
