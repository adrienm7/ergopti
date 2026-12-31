#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_launch_reset_mutation_test.py
"""Edge controls of the launch reset: what it owns, what it refuses, its command.

A fake system answers defaults, launchctl and ps; every folder, the installed
application included, lives in a temporary directory.
"""

import contextlib
import functools
import io
import json
import os
import signal
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
sys.path.insert(0, str(DIAGNOSTICS.parent / "lib" / "_generated"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_launch_reset as reset  # noqa: E402
from repo_paths import PRODUCTS  # noqa: E402  (the generated name projection)

APP = PRODUCTS["app.file_stem"]
DNS = PRODUCTS["reverse_dns"]

# The folders of a home where an install, a launch or a seed leaves entries.
LAUNCH_FOLDERS = (
    ".config",
    "Applications",
    "Documents",
    "Library/Application Support",
    "Library/Caches",
    "Library/HTTPStorages",
    "Library/LaunchAgents",
    "Library/Logs",
    "Library/Preferences",
    "Library/Saved Application State",
    "Library/WebKit",
)


class Machine:
    """Answers the three system commands from mutable state."""

    def __init__(self):
        self.domains = []
        self.rows = []
        self.processes = ""

    def __call__(self, command):
        if command == ["defaults", "domains"]:
            return ", ".join(self.domains) + "\n"
        if command[:2] == ["defaults", "delete"]:
            self.domains.remove(command[2])
            return ""
        if command == ["launchctl", "list"]:
            return "PID\tStatus\tLabel\n" + "".join(row + "\n" for row in self.rows)
        if command[:2] == ["launchctl", "remove"]:
            self.rows = [row for row in self.rows if not row.endswith("\t" + command[2])]
            return ""
        if command == ["ps", "-axo", "pid=,command="]:
            return self.processes
        raise AssertionError(f"Unexpected command {command}")


class Clock:
    def __init__(self):
        self.now = 100.0
        self.sleeps = []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds


class Base(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.home = self.root / "home"
        for folder in LAUNCH_FOLDERS:
            (self.home / folder).mkdir(parents=True)
        self.application = self.root / f"Applications/{APP}.app"
        self.application.parent.mkdir()
        self.machine = Machine()
        self.record = self.root / "fresh.json"

    def snapshot(self):
        return reset.snapshot(self.record, self.home, self.machine, self.application)

    def restore(self):
        return reset.restore(
            self.record,
            self.home,
            self.machine,
            self.application,
            killer=lambda *_: None,
            sleep=lambda _: None,
        )


class Ownership(Base):
    def test_an_owned_entry_is_removed_from_every_launch_folder(self):
        self.snapshot()
        left = [f"{folder}/{APP.lower()}-left" for folder in LAUNCH_FOLDERS]
        left += ["SyncedLogs", "gitcfg", "Documents/GitHub", ".hammerspoon"]
        for relative in left:
            (self.home / relative).mkdir()
        report = self.restore()
        self.assertCountEqual(report["removed"], left)
        self.assertEqual([r for r in left if (self.home / r).exists()], [])

    def test_removals_are_reported_deepest_first(self):
        self.snapshot()
        (self.home / "gitcfg").mkdir()
        (self.home / "Documents/GitHub").mkdir()
        self.assertEqual(self.restore()["removed"], ["Documents/GitHub", "gitcfg"])

    def test_a_launch_job_is_removed_and_reported(self):
        self.snapshot()
        self.machine.rows = [f"-\t0\t{DNS}.guardian"]
        self.assertEqual(self.restore()["removed"], [f"launchd:{DNS}.guardian"])
        self.assertEqual(self.machine.rows, [])

    def test_a_clean_runner_reports_nothing_removed(self):
        self.snapshot()
        self.assertEqual(self.restore(), {"removed": [], "foreign_unowned": []})

    def test_a_foreign_entry_may_vanish_without_refusing(self):
        (self.home / "Library/Logs/someone").mkdir()
        self.snapshot()
        (self.home / "Library/Logs/someone").rmdir()
        self.assertEqual(self.restore()["removed"], [])

    def test_only_owned_domains_and_labels_are_watched(self):
        self.machine.domains = ["com.apple.dock", "org.hammerspoon.Hammerspoon", f"x.{APP}"]
        self.assertEqual(reset.domains(self.machine), ["org.hammerspoon.Hammerspoon", f"x.{APP}"])
        self.machine.rows = [
            f"1\t0\t{DNS}.first",
            "-\t0\tcom.apple.Finder",
            "-\t0",
            "ergopti",
            f"-\t0\t{DNS}.second",
        ]
        self.assertEqual(reset.labels(self.machine), [f"{DNS}.first", f"{DNS}.second"])

    def test_only_processes_of_the_installed_bundle_are_listed(self):
        inside = f"{self.application}/Contents/MacOS/{APP}"
        self.machine.processes = (
            f"  7 {inside} --x\n8 {self.application}.old/run\n9 /usr/bin/true\n10\n\n"
        )
        self.assertEqual(reset.application_processes(self.machine, self.application), [7])

    def test_the_installed_application_is_the_default(self):
        self.machine.processes = (
            f"4 /Applications/{APP}.app/Contents/MacOS/{APP}\n5 /usr/bin/true\n"
        )
        self.assertEqual(reset.application_processes(self.machine), [4])

    def test_removing_what_is_already_gone_is_harmless(self):
        reset.remove(self.home / "absent")
        self.assertFalse((self.home / "absent").exists())


class Records(Base):
    def test_the_record_is_the_returned_state_as_a_stable_document(self):
        self.machine.domains = ["x.ergopti"]
        fresh = self.snapshot()
        text = self.record.read_text(encoding="utf-8")
        self.assertEqual(json.loads(text), fresh)
        self.assertEqual(fresh["domains"], ["x.ergopti"])
        self.assertTrue(text.startswith('{\n  "application": false,\n  "domains": [\n'))
        self.assertTrue(text.endswith("\n}\n"))

    def test_a_runner_already_running_the_application_is_refused(self):
        self.machine.processes = f"7 {self.application}/Contents/MacOS/{APP}\n"
        with self.assertRaisesRegex(RuntimeError, "^The fresh runner already runs"):
            self.snapshot()
        self.assertFalse(self.record.exists())


class Stopping(Base):
    def stop(self, exits_at):
        """Stop a process that leaves the table once the clock reaches exits_at."""
        clock = Clock()
        line = f"7 {self.application}/run\n"
        killed = []

        def runner(_command):
            return line if clock.now - 100 < exits_at else ""

        with mock.patch.object(reset.time, "monotonic", clock.monotonic):
            reset.stop_processes(
                runner, self.application, killer=lambda *a: killed.append(a), sleep=clock.sleep
            )
        self.assertEqual(killed, [(7, signal.SIGKILL)] if exits_at > 0 else [])
        return clock

    def test_a_process_has_ten_seconds_to_exit_and_is_polled_often(self):
        clock = self.stop(9.5)
        self.assertAlmostEqual(sum(clock.sleeps), 9.5, delta=0.11)
        self.assertLessEqual(max(clock.sleeps), 0.1)

    def test_a_process_alive_after_ten_seconds_fails(self):
        with self.assertRaisesRegex(RuntimeError, "survived"):
            self.stop(10.5)

    def test_the_deadline_itself_is_already_too_late(self):
        clock = Clock()
        ticks = iter((100.0, 110.0))
        with (
            mock.patch.object(reset.time, "monotonic", lambda: next(ticks)),
            self.assertRaisesRegex(RuntimeError, "survived"),
        ):
            reset.stop_processes(
                lambda _: f"7 {self.application}/run\n",
                self.application,
                killer=lambda *_: None,
                sleep=clock.sleep,
            )
        self.assertEqual(clock.sleeps, [])

    def test_a_process_already_gone_when_killed_is_accepted(self):
        answers = iter((f"7 {self.application}/run\n", ""))

        def gone(*_):
            raise ProcessLookupError

        reset.stop_processes(lambda _: next(answers), self.application, killer=gone)


class Leftovers(Base):
    def refused(self, **expected):
        with self.assertRaises(RuntimeError) as caught:
            self.restore()
        message = str(caught.exception)
        for key, names in expected.items():
            self.assertIn(f"{key}={json.dumps(names)}", message)

    def test_an_owned_entry_that_stays_is_a_leftover(self):
        self.snapshot()
        (self.home / f"Library/Logs/{APP.lower()}").mkdir()
        with mock.patch.object(reset, "remove", lambda _: None):
            self.refused(leftovers=[f"Library/Logs/{APP.lower()}"], missing=[])

    def test_an_application_that_stays_is_a_leftover(self):
        self.snapshot()
        self.application.mkdir()
        with mock.patch.object(reset, "remove", lambda _: None):
            self.refused(leftovers=[str(self.application)])

    def test_a_process_that_comes_back_is_a_leftover(self):
        self.snapshot()
        line = f"7 {self.application}/run\n"
        answers = iter(("", "", line))
        real = self.machine

        def runner(command):
            return next(answers) if command[0] == "ps" else real(command)

        self.machine = runner
        self.refused(leftovers=["running application process"])

    def test_a_dangling_application_link_is_removed(self):
        self.snapshot()
        self.application.symlink_to(self.root / "nowhere")
        self.assertEqual(self.restore()["removed"], [str(self.application)])
        self.assertFalse(self.application.is_symlink())


class Commands(Base):
    def test_a_system_command_returns_its_text_and_a_failure_raises(self):
        output = reset.run([sys.executable, "-c", "print('é')"])
        self.assertEqual(output, "é\n")
        with self.assertRaises(subprocess.CalledProcessError) as caught:
            reset.run([sys.executable, "-c", "import sys; print('why'); sys.exit(3)"])
        self.assertEqual(caught.exception.stdout, "why\n")

    def main(self, *arguments):
        """Run the command against the temporary home, application and fake system."""
        out, err = io.StringIO(), io.StringIO()
        inject = {
            name: functools.partial(getattr(reset, name), application=self.application)
            for name in ("snapshot", "restore")
        }
        with (
            mock.patch.multiple(reset, run=self.machine, **inject),
            mock.patch.object(reset.Path, "home", return_value=self.home),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            code = reset.main(list(arguments))
        return code, out.getvalue(), err.getvalue()

    def test_snapshot_then_restore_through_the_command(self):
        count = len(reset.entries(self.home))
        code, out, _ = self.main("snapshot", str(self.record))
        self.assertEqual((code, out), (0, f"Fresh runner recorded: {count} watched entries.\n"))
        (self.home / "gitcfg").mkdir()
        code, out, err = self.main("restore", str(self.record))
        self.assertEqual((code, err), (0, ""))
        self.assertEqual(
            out, 'Launch runner reset: {"foreign_unowned": [], "removed": ["gitcfg"]}\n'
        )

    def test_a_refused_restore_fails_the_job_with_an_annotation(self):
        self.record.write_text('{"schema": 2}', encoding="utf-8")
        code, out, err = self.main("restore", str(self.record))
        self.assertEqual((code, out), (1, ""))
        self.assertEqual(
            err,
            "::error::Launch reset refused: The fresh runner record belongs to another home\n",
        )

    def test_the_help_says_what_the_tool_does(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), self.assertRaises(SystemExit):
            reset.main(["--help"])
        self.assertIn("fresh state between two launch-gate", " ".join(out.getvalue().split()))

    def test_an_unknown_command_or_a_missing_record_is_a_usage_error(self):
        for arguments in (["erase", "record"], ["restore"]):
            with self.assertRaises(SystemExit) as caught:
                self.main(*arguments)
            self.assertEqual(caught.exception.code, 2)

    @unittest.skipUnless(os.name == "posix", "the fake system commands are shell scripts")
    def test_the_script_records_a_runner_and_reports_its_exit_status(self):
        tools = self.root / "bin"
        tools.mkdir()
        for name in ("defaults", "launchctl", "ps"):
            script = tools / name
            script.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            script.chmod(script.stat().st_mode | stat.S_IXUSR)
        environment = dict(os.environ, HOME=str(self.home), PATH=str(tools))
        command = [
            sys.executable,
            str(DIAGNOSTICS / "macos/launch/macos_launch_reset.py"),
            "snapshot",
        ]
        done = subprocess.run(
            [*command, str(self.record)],
            env=environment,
            capture_output=True,
            text=True,
            timeout=60,
            check=False,
        )
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(json.loads(self.record.read_text())["home"], str(self.home))


if __name__ == "__main__":
    unittest.main()
