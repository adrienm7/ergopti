#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_update_proof_permission_test.py
"""The whole macOS update, its Accessibility verdict included, on a fake machine.

security, codesign, ditto, defaults, ps and the launcher are fakes;
/Applications and HOME are temporary folders and time is scripted.
"""

import contextlib
import io
import json
import runpy
import threading
import unittest
from pathlib import Path
from typing import ClassVar
from unittest import mock

import macos_update_proof_flow_mutation_test as flow
from macos_update_proof_flow_mutation_test import ASKS, EARLIER, STARTED
from macos_update_proof_mutation_test import APP, Temporary, proof

GRANTED = f"2024-01-01 10:00:05:000 {proof.PERMISSION_GRANTED}"


class Update(flow.Update):
    """The sibling suite's update, over every answer of the new engine's log."""

    def test_the_published_application_is_launched_against_the_local_feed(self):
        report = self.run_update()
        self.assertTrue(self.work.name.startswith("ergopti-update-proof-run-"))
        self.assertEqual(self.served, self.work / "feed")
        self.assertEqual(
            (self.work / "feed/appcast.xml").read_text(), 'url="http://127.0.0.1:81/App.zip"'
        )
        arguments, options = self.launch
        self.assertEqual(arguments, [str(self.applications / "Old.app/Contents/MacOS/Old")])
        environment = options["env"]
        self.assertEqual(environment["DYLD_INSERT_LIBRARIES"], str(self.work / "b.dylib"))
        self.assertEqual(environment["ERGOPTI_UPDATE_PROOF_DIRECTORY"], str(self.output))
        self.assertEqual(environment["ERGOPTI_UPDATE_PROOF_COMMAND"], "ergo://updater/check")
        copied = (self.output / f"{APP}-launcher.log").read_text()
        self.assertIn("to the Trash", copied)
        self.assertEqual(
            (self.output / "report.json").read_text(), json.dumps(report, indent="\t") + "\n"
        )

    def test_without_a_button_log_nothing_was_pressed(self):
        original = self.launcher

        def silent(log, previous):
            popen = original(log, previous)

            def launch(arguments, **options):
                process = popen(arguments, **options)
                (self.output / "buttons.log").unlink()
                return process

            return launch

        self.launcher = silent
        report = self.run_update()
        self.assertEqual(report["facts"]["pressed"], [])
        self.assertEqual(report["failures"], ["the published launcher asked 0 times"])

    def test_a_granted_permission_is_kept(self):
        self.driver_log = GRANTED
        report = self.run_update()
        self.assertEqual((report["facts"]["permission"], report["failures"]), ("granted", []))

    def test_a_new_application_that_neither_has_nor_asks_the_permission_fails(self):
        self.driver_log = "2024-01-01 10:00:05:000 Boot done."
        report = self.run_update()
        self.assertEqual(report["facts"]["permission"], "silent")
        self.assertEqual(
            report["failures"],
            ["the new application neither has the Accessibility permission nor asks"],
        )
        self.assertEqual(self.waits[2], (False, 60))


class Installation(flow.Installation):
    """The sibling suite's installation checks."""

    def test_the_bundle_is_copied_with_ditto(self):
        _, calls, _ = self.install()
        self.assertEqual([call[0] for call in calls], ["ditto", "ditto"])


class CommandLine(flow.CommandLine):
    """The sibling suite's command line checks."""


class Reasons(unittest.TestCase):
    """Each loss a user would suffer is named in the CI log."""

    GOOD: ClassVar = {
        "pressed": ["a"],
        "installed_build": "9",
        "expected_build": "9",
        "applications": [proof.CURRENT_BUNDLE],
        "signature": "intact",
        "certificate": "A",
        "expected_certificate": "A",
        "launcher_runs": True,
        "engine_runs": True,
        "preference": "p",
        "expected_preference": "p",
        "permission": "granted",
        "previous_retired": True,
    }

    def test_each_reason_has_its_own_words(self):
        self.assertEqual(proof.judge(self.GOOD), [])
        for name, value, line in (
            ("pressed", [], "the published launcher asked 0 times"),
            ("installed_build", "8", "the installed build is 8, not 9"),
            ("applications", [], "these copies remain in /Applications: []"),
            ("signature", "broken", "the installed signature is not intact: broken"),
            ("certificate", "B", "the installed application is signed by another certificate"),
            ("launcher_runs", False, "the new launcher does not run"),
            ("engine_runs", False, "the new engine does not run"),
            ("preference", "", "a preference of the former application was lost"),
            (
                "permission",
                "silent",
                "the new application neither has the Accessibility permission nor asks",
            ),
            (
                "previous_retired",
                False,
                "the older copy left beside the application did not go to the Trash",
            ),
        ):
            with self.subTest(name):
                self.assertEqual(proof.judge({**self.GOOD, name: value}), [line])

    def test_the_lines_written_as_the_engine_starts_are_its_own(self):
        log = "2024-01-01 09:59:59 a\n2024-01-01 10:00:00 b\n2024-01-01 10:00:01 c"
        self.assertEqual(
            proof.lines_since(log, "2024-01-01 10:00:00"),
            "2024-01-01 10:00:00 b\n2024-01-01 10:00:01 c",
        )


class DriverLog(Temporary):
    """Only what the running new engine wrote counts."""

    def read(self, processes):
        folder = self.root / f"Library/Logs/{APP}"
        folder.mkdir(parents=True, exist_ok=True)
        (folder / f"{APP}_2024.log").write_bytes(f"{EARLIER}\n{ASKS}\xff".encode("latin-1"))
        (folder / f"{APP}_2025.log").write_text("2024-01-01 12:00:00 later\n")
        (folder / f"{APP}_boot.log").write_text("2024-01-01 11:00:00 not a driver log\n")
        with (
            mock.patch.object(proof, "running", return_value=processes),
            mock.patch.object(proof, "command", return_value=STARTED + "\n"),
            mock.patch.dict(proof.os.environ, {"HOME": str(self.root)}),
        ):
            return proof.new_driver_log(Path("/engine"))

    def test_without_a_running_engine_nothing_is_its_own(self):
        self.assertEqual(self.read([]), "")

    def test_lines_older_than_the_engine_and_other_logs_are_left_out(self):
        self.assertEqual(self.read([7, 8]), ASKS + "\ufffd\n2024-01-01 12:00:00 later")


class Script(unittest.TestCase):
    def test_the_local_feed_server_never_keeps_the_proof_alive(self):
        before = set(threading.enumerate())
        server, _ = proof.serve(Path(__file__).parent)
        started = [thread for thread in threading.enumerate() if thread not in before]
        try:
            self.assertEqual(server.server_address[0], "127.0.0.1")
            self.assertEqual([thread.daemon for thread in started], [True])
        finally:
            server.shutdown()
            server.server_close()

    def test_the_script_runs_its_command_line(self):
        output = io.StringIO()
        script = str(Path(proof.__file__))
        with (
            mock.patch("sys.argv", [script, "--help"]),
            contextlib.redirect_stdout(output),
            self.assertRaises(SystemExit) as ended,
        ):
            runpy.run_path(script, run_name="__main__")
        self.assertEqual(ended.exception.code, 0)
        self.assertIn("releases", output.getvalue())


if __name__ == "__main__":
    unittest.main()
