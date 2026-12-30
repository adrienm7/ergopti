#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_release_launch_published_app_test.py
"""The published application is observed where it really ships, and installed for real.

The engine sits where macos_engine names it, so every launch observation of the
sibling suite runs against the current bundle layout. The script's own entry is
executed with gh, node, ditto, ps, open and screencapture faked at the
subprocess boundary.
"""

import contextlib
import hashlib
import io
import json
import os
import runpy
import shutil
import signal
import subprocess
import unittest
from pathlib import Path
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_engine
import macos_release_launch_mutation_test as launch
from macos_release_launch_mutation_test import APP

SCRIPT = str(launch.DIAGNOSTICS / "macos/launch/macos-release-launch.py")


class Observation(launch.Observation):
    """Every observation of the sibling suite, against the shipped engine path."""

    def test_the_fixture_engine_is_where_macos_engine_names_it(self):
        self.assertEqual(self.engine, macos_engine.engine_executable(self.app))

    def test_the_observation_is_timed_from_its_own_start(self):
        self.now = 100.0
        self.assertEqual(self.main(), 0)
        samples = self.result()["samples"]
        self.assertEqual((len(samples), samples[0]["seconds"], samples[-1]["seconds"]), (45, 0, 44))
        text = (self.output / "result.json").read_text()
        self.assertEqual(text, json.dumps(self.result(), indent=2) + "\n")

    def test_sample_times_are_given_to_the_millisecond(self):
        def slightly_late(seconds):
            self.naps.append(seconds)
            self.now += 1.0004

        self.sleep = slightly_late
        self.assertEqual(self.main(), 0)
        self.assertEqual(self.result()["samples"][1]["seconds"], 1.0)

    def test_every_driver_log_and_failure_line_is_read(self):
        self.driver_log = "nothing yet"
        original = self.run_tool

        def two_logs(command, **options):
            answer = original(command, **options)
            if command[0] == "open":
                (self.logs / f"{APP}_2027.log").write_text(launch.READY + "\n[ERROR] a\nFATAL b\n")
            return answer

        self.run_tool = two_logs
        self.assertEqual(self.main(), 1)
        self.assertIn("Application reported a Lua error", self.result()["error"])
        lines = self.errors.splitlines()
        self.assertEqual(lines[1:], [f"{APP}_2027.log: [ERROR] a", f"{APP}_2027.log: FATAL b"])

    def test_a_marker_split_over_two_driver_logs_is_not_a_startup(self):
        half = len(launch.READY) // 2
        self.driver_log = launch.READY[:half]
        original = self.run_tool

        def second(command, **options):
            answer = original(command, **options)
            if command[0] == "open":
                (self.logs / f"{APP}_2027.log").write_text(launch.READY[half:])
            return answer

        self.run_tool = second
        self.assertEqual(self.main(), 1)
        self.assertIn("never completed onboarding", self.result()["error"])

    def test_an_application_that_wrote_no_log_fails_with_its_report(self):
        def silent(command, **options):
            self.calls.append((command, options))
            if command[0] == "ps":
                return launch.done()
            if command[0] == "open":
                return subprocess.CompletedProcess(command, 1, "", "")
            return launch.done()

        self.run_tool = silent
        self.assertEqual(self.main(), 1)
        self.assertIn("CalledProcessError", self.result()["error"])
        self.assertFalse((self.output / "lua-logs").exists())

    def test_a_launcher_that_wrote_no_log_is_observed_to_the_end(self):
        original = self.run_tool

        def without_launcher_log(command, **options):
            answer = original(command, **options)
            if command[0] == "open":
                (self.logs / "launcher.log").unlink()
            return answer

        self.run_tool = without_launcher_log
        self.assertEqual(self.main(), 0)
        self.assertEqual(len(self.result()["samples"]), 45)

    def test_earlier_evidence_is_never_overwritten(self):
        self.output.mkdir()
        with self.assertRaises(FileExistsError):
            self.main()
        self.assertEqual(self.calls, [])

    def test_a_missing_boot_journal_does_not_stop_the_observation(self):
        original = self.run_tool

        def without_journal(command, **options):
            answer = original(command, **options)
            if command[0] == "open":
                (self.logs / "boot_journal.log").unlink()
            return answer

        self.run_tool = without_journal
        self.assertEqual(self.main(), 0)
        self.assertTrue((self.output / "launcher.log").is_file())
        self.assertFalse((self.output / "boot_journal.log").exists())
        self.assertEqual(self.kills, [(11, signal.SIGTERM), (12, signal.SIGTERM)])

    def test_the_engine_left_in_another_bundle_is_not_an_application(self):
        bundle = macos_engine.engine_bundle(self.app)
        shutil.move(bundle, bundle.with_name("Hammerspoon.app"))
        with self.assertRaisesRegex(
            RuntimeError, "^Downloaded application is missing its executables$"
        ):
            self.main()
        self.assertEqual(self.calls, [])


class Commands(unittest.TestCase):
    def test_an_executable_whose_path_holds_a_space_is_found(self):
        table = launch.done(stdout="  4 /a b/c d\n")
        with mock.patch.object(launch.observer.subprocess, "run", return_value=table):
            self.assertEqual(launch.observer.processes(Path("/a b/c d")), [4])


class Fences(launch.Install):
    """The exact edges of the digest and size an installation accepts."""

    def downloads(self):
        return [call for call in self.calls if call[:3] == ["gh", "release", "download"]]

    def test_every_digit_of_the_digest_is_checked_before_downloading(self):
        for position in (0, 63):
            digits = "a" * position + "g" + "a" * (63 - position)
            self.digest = "sha256:" + digits
            self.refused("Published application digest is absent or mismatched")
        self.assertEqual(self.downloads(), [])

    def test_an_empty_size_is_refused_before_downloading(self):
        self.size = 0
        self.refused("Published application size is absent or mismatched")
        self.assertEqual(self.downloads(), [])

    def test_one_byte_and_the_largest_exact_integer_are_sizes(self):
        self.size = 2**53 - 1
        self.refused("Published application size is absent or mismatched")
        self.assertEqual(len(self.downloads()), 1)
        self.size, self.payload = 1, b"x"
        self.digest = "sha256:" + hashlib.sha256(b"x").hexdigest()
        self.assertEqual(self.install()["asset"]["size"], 1)


class Entry(launch.Install):
    """The script run as the workflow runs it."""

    def script(self, argv, platform="darwin", actions="true", environment=None):
        calls = []

        def run(arguments, **options):
            calls.append((arguments, options))
            return self.execute(arguments, **options)

        variables = {
            "GITHUB_ACTIONS": actions,
            "GITHUB_REPOSITORY": "o/r",
            "RELEASE_TAG": "v1",
            "RUNNER_TEMP": str(self.root),
            **(environment or {}),
        }
        with (
            mock.patch.object(launch.observer.sys, "platform", platform),
            mock.patch.object(launch.observer.sys, "argv", [SCRIPT, *argv]),
            mock.patch.object(launch.observer.subprocess, "run", run),
            mock.patch.dict(os.environ, variables),
            contextlib.redirect_stderr(io.StringIO()),
        ):
            runpy.run_path(SCRIPT, run_name="__main__")
        return calls

    def test_the_published_release_is_installed_into_applications(self):
        calls = self.script(["--install-published"])
        archive = self.root / "release-download/App.tar.xz"
        self.assertEqual(
            [arguments[0] for arguments, _ in calls], ["node", "gh", "gh", "/usr/bin/tar"]
        )
        self.assertEqual(calls[1][0], ["gh", "api", "repos/o/r/releases/tags/v1"])
        self.assertIs(calls[1][1]["capture_output"], True)
        self.assertEqual(
            calls[-1][0], ["/usr/bin/tar", "-xJpf", str(archive), "-C", "/Applications"]
        )
        provenance = json.loads((self.root / "release-provenance.json").read_text())
        self.assertEqual(provenance["tag"], "v1")
        self.assertEqual(provenance["verified_digest"], launch.DIGEST)

    def test_installation_needs_a_disposable_mac(self):
        for platform, actions in (("linux", "true"), ("darwin", "false")):
            with self.assertRaisesRegex(
                RuntimeError,
                "^Published release installation requires a disposable macOS runner$",
            ):
                self.script(["--install-published"], platform, actions)
        self.assertEqual(self.calls, [])

    def test_any_other_command_line_observes_an_application(self):
        output = self.root / "evidence"
        missing = self.root / "absent.app"
        for argv in ([str(missing), str(output)], ["--install-published", str(output / "x")]):
            with self.assertRaisesRegex(
                RuntimeError, "^Release launch observation requires a disposable macOS runner$"
            ):
                self.script(argv, "linux")
        self.assertEqual(self.calls, [])
        self.assertFalse(Path(output).exists())


if __name__ == "__main__":
    unittest.main()
