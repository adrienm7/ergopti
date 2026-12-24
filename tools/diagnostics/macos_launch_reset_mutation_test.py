#!/usr/bin/env python3
# tools/diagnostics/macos_launch_reset_mutation_test.py
"""Pin the closed list of owned state, each parser and each refusal of the reset.

The watched folders, patterns and messages are spelled literally here; the
system commands and the clock are fakes and every path is temporary.
"""

import contextlib
import importlib.util
import io
import json
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib" / "_generated"))
from repo_paths import PRODUCTS

APP = PRODUCTS["app.file_stem"]
DNS = PRODUCTS["reverse_dns"]

DIAGNOSTICS = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location(
    "macos_launch_reset", DIAGNOSTICS / "macos_launch_reset.py"
)
reset = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(reset)

WATCHED = (
    ".config",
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


class System:
    """Scripted answers of defaults, launchctl and ps."""

    def __init__(self):
        self.domains = "com.apple.finder\n"
        self.labels = []
        self.processes = ""
        self.commands = []
        self.ignored = set()

    def __call__(self, command):
        self.commands.append(command)
        if command == ["defaults", "domains"]:
            return self.domains
        if command == ["launchctl", "list"]:
            return "PID\tStatus\tLabel\n" + "".join(f"-\t0\t{name}\n" for name in self.labels)
        if command == ["ps", "-axo", "pid=,command="]:
            return self.processes
        if command[:2] == ["launchctl", "remove"]:
            if command[2] not in self.ignored:
                self.labels.remove(command[2])
            return ""
        if command[:2] == ["defaults", "delete"]:
            if command[2] not in self.ignored:
                self.domains = self.domains.replace(", " + command[2], "")
            return ""
        raise AssertionError(command)


class Temporary(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.home = self.root / "home"
        self.home.mkdir()
        self.application = self.root / f"{APP}.app"
        self.record = self.root / "fresh.json"
        self.system = System()

    def snapshot(self):
        return reset.snapshot(self.record, self.home, self.system, self.application)

    def restore(self, **options):
        return reset.restore(self.record, self.home, self.system, self.application, **options)


class Observations(Temporary):
    def test_the_installed_application_path_and_deadline(self):
        self.assertEqual(reset.APPLICATION, Path(f"/Applications/{APP}.app"))
        self.assertEqual(reset.QUIT_TIMEOUT_SECONDS, 10)

    def test_run_requires_success_and_returns_text(self):
        with mock.patch.object(reset.subprocess, "run") as run:
            run.return_value = SimpleNamespace(stdout="out")
            self.assertEqual(reset.run(["x"]), "out")
        run.assert_called_once_with(["x"], capture_output=True, text=True, check=True)

    def test_every_watched_folder_is_listed(self):
        for folder in WATCHED:
            (self.home / folder).mkdir(parents=True, exist_ok=True)
            (self.home / folder / "entry").write_text("x")
        self.assertEqual(
            reset.entries(self.home),
            sorted([".config", "Documents", "Library"] + [name + "/entry" for name in WATCHED]),
        )

    def test_a_linked_watched_folder_is_not_entered(self):
        target = self.root / "elsewhere"
        target.mkdir()
        (target / "file").write_text("x")
        (self.home / "Documents").symlink_to(target)
        self.assertEqual(reset.entries(self.home), ["Documents"])

    def test_owned_entries(self):
        for name in (
            "gitcfg",
            "SyncedLogs",
            "Documents/GitHub",
            ".config/Ergopti",
            "Library/Logs/Hammerspoon",
            "Library/Caches/org.pqrs.Karabiner",
        ):
            self.assertIs(reset.owned(name), True, name)
        for name in ("Library/Logs/other", "Documents/gitcfg", "ergopti/notes"):
            self.assertIs(reset.owned(name), False, name)

    def test_owned_domains_only(self):
        self.system.domains = f"com.apple.finder, org.Hammerspoon.x,  {DNS}.a\n"
        self.assertEqual(reset.domains(self.system), [f"{DNS}.a", "org.Hammerspoon.x"])

    def test_owned_labels_from_complete_rows(self):
        rows = f"header\tergopti\tergopti.header\n-\t0\t{DNS}.first\nergopti.short\n1\t0\tcom.apple.x\n-\t0\tfr.Ergopti.b\n"
        self.assertEqual(reset.labels(lambda _: rows), ["fr.Ergopti.b", f"{DNS}.first"])

    def test_processes_of_the_application_only(self):
        application = Path(f"/A/{APP}.app")
        table = f"  3 /A/{APP}.app/Contents/MacOS/{APP} --x\n  4 /A/{APP}.appendix/run\n  5 /usr/bin/grep /A/{APP}.app/\n6\n  7 /A/{APP}.app/x\n"
        self.assertEqual(reset.application_processes(lambda _: table, application), [3, 7])

    def test_state_reports_a_dangling_application_link(self):
        self.application.symlink_to(self.root / "gone")
        self.assertEqual(
            reset.state(self.home, self.system, self.application),
            {
                "schema": 1,
                "home": str(self.home),
                "entries": [],
                "domains": [],
                "labels": [],
                "application": True,
            },
        )


class Snapshot(Temporary):
    def test_record_is_sorted_indented_and_returned(self):
        fresh = self.snapshot()
        self.assertEqual(fresh["home"], str(self.home))
        self.assertEqual(
            self.record.read_bytes(),
            (json.dumps(fresh, indent=2, sort_keys=True) + "\n").encode(),
        )

    def test_refusals_leave_no_record(self):
        self.application.mkdir()
        with self.assertRaisesRegex(
            RuntimeError, "^The fresh runner already holds the installed application$"
        ):
            self.snapshot()
        self.application.rmdir()
        self.system.processes = f"9 {self.application}/x\n"
        with self.assertRaisesRegex(
            RuntimeError, "^The fresh runner already runs the application$"
        ):
            self.snapshot()
        self.assertFalse(self.record.exists())


class Stopping(Temporary):
    def stop(self, tables, clock):
        killed, naps = [], []
        remaining = list(tables)

        def runner(_):
            return remaining.pop(0) if len(remaining) > 1 else remaining[0]

        def sleep(seconds):
            naps.append(seconds)
            clock[0] += seconds

        def killer(pid, sent):
            killed.append((pid, sent))
            raise ProcessLookupError

        with mock.patch.object(reset.time, "monotonic", lambda: clock[0]):
            reset.stop_processes(runner, self.application, killer, sleep)
        return killed, naps

    def test_kills_then_waits_for_the_exit(self):
        row = f"8 {self.application}/x\n"
        killed, naps = self.stop([row, row, ""], [50.0])
        self.assertEqual(killed, [(8, signal.SIGKILL)])
        self.assertEqual(naps, [0.1])

    def test_gives_up_exactly_at_the_deadline(self):
        clock = [0.0]
        naps = []

        def sleep(seconds):
            naps.append(seconds)
            clock[0] += 2.5

        with (
            mock.patch.object(reset.time, "monotonic", lambda: clock[0]),
            self.assertRaisesRegex(RuntimeError, "^An application process survived the reset$"),
        ):
            reset.stop_processes(
                lambda _: f"8 {self.application}/x\n", self.application, lambda *_: None, sleep
            )
        self.assertEqual(len(naps), 4)


class Restore(Temporary):
    def test_reports_everything_it_removed(self):
        for folder in ("Library/Logs",):
            (self.home / folder).mkdir(parents=True)
        self.snapshot()
        (self.home / "Library/Logs/ergopti").mkdir()
        (self.home / "Library/Logs/Other").mkdir()
        (self.home / "gitcfg").mkdir()
        self.application.symlink_to(self.root / "gone")
        self.system.labels.append(f"{DNS}.job")
        self.system.domains = f"com.apple.finder, {DNS}.d\n"
        report = self.restore()
        self.assertEqual(
            report,
            {
                "removed": [
                    f"launchd:{DNS}.job",
                    str(self.application),
                    f"defaults:{DNS}.d",
                    # Longest path first, whatever folder it is in.
                    "Library/Logs/ergopti",
                    "gitcfg",
                ],
                "foreign_unowned": ["Library/Logs/Other"],
            },
        )
        self.assertFalse(self.application.is_symlink())

    def refused(self, leftovers, missing):
        with self.assertRaises(RuntimeError) as caught:
            self.restore(killer=lambda *_: None)
        self.assertEqual(
            str(caught.exception),
            "The runner differs from its fresh record: leftovers="
            + json.dumps(leftovers)
            + " missing="
            + json.dumps(missing),
        )

    def test_surviving_labels_and_domains_are_leftovers(self):
        self.snapshot()
        self.system.labels.append(f"{DNS}.job")
        self.system.domains = f"com.apple.finder, {DNS}.d\n"
        self.system.ignored = {f"{DNS}.job", f"{DNS}.d"}
        self.refused([f"{DNS}.d", f"{DNS}.job"], [])

    def test_an_owned_entry_that_stays_is_a_leftover(self):
        self.snapshot()
        (self.home / "gitcfg").mkdir()
        with mock.patch.object(reset, "remove", lambda path: None):
            self.refused(["gitcfg"], [])

    def test_vanished_owned_state_is_missing_but_foreign_entries_are_not(self):
        (self.home / "ergopti").mkdir()
        (self.home / "other").mkdir()
        self.system.labels = [f"{DNS}.job"]
        self.system.domains = f"{DNS}.d\n"
        self.snapshot()
        (self.home / "ergopti").rmdir()
        (self.home / "other").rmdir()
        self.system.labels = []
        self.system.domains = "\n"
        self.refused([], ["ergopti", f"{DNS}.d", f"{DNS}.job"])

    def test_an_application_that_returns_is_a_leftover(self):
        self.snapshot()
        self.application.mkdir()
        real = reset.remove
        with mock.patch.object(reset, "remove", lambda path: None):
            self.refused([str(self.application)], [])
        real(self.application)

    def test_a_process_that_returns_is_a_leftover(self):
        self.snapshot()
        row = f"8 {self.application}/x\n"
        tables = ["", ""]
        real = self.system.__call__

        def runner(command):
            if command[0] == "ps":
                return tables.pop(0) if tables else row
            return real(command)

        with self.assertRaises(RuntimeError) as caught:
            reset.restore(self.record, self.home, runner, self.application)
        self.assertIn('leftovers=["running application process"]', str(caught.exception))

    def test_record_schema_and_home_are_both_required(self):
        self.snapshot()
        good = json.loads(self.record.read_text())
        for change in ({"schema": 2}, {"home": "/elsewhere"}):
            self.record.write_text(json.dumps({**good, **change}))
            with self.assertRaisesRegex(
                RuntimeError, "^The fresh runner record belongs to another home$"
            ):
                self.restore()
        self.assertEqual(self.system.commands.count(["launchctl", "list"]), 1)


class CommandLine(Temporary):
    def run_main(self, *arguments):
        output, errors = io.StringIO(), io.StringIO()
        with (
            mock.patch.object(reset.Path, "home", return_value=self.home),
            mock.patch.object(reset, "run", self.system),
            mock.patch.object(reset, "snapshot", self.fake_snapshot),
            mock.patch.object(reset, "restore", self.fake_restore),
            contextlib.redirect_stdout(output),
            contextlib.redirect_stderr(errors),
        ):
            code = reset.main(list(arguments))
        return code, output.getvalue(), errors.getvalue()

    def fake_snapshot(self, *arguments):
        self.seen = ("snapshot", arguments)
        return {"entries": ["a", "b"]}

    def fake_restore(self, *arguments):
        self.seen = ("restore", arguments)
        if self.failure:
            raise RuntimeError("why")
        return {"removed": [], "foreign_unowned": ["x"]}

    failure = False

    def test_snapshot(self):
        self.assertEqual(
            self.run_main("snapshot", "r"), (0, "Fresh runner recorded: 2 watched entries.\n", "")
        )
        self.assertEqual(self.seen, ("snapshot", ("r", self.home, self.system)))

    def test_restore_success_and_refusal(self):
        self.assertEqual(
            self.run_main("restore", "r"),
            (0, 'Launch runner reset: {"foreign_unowned": ["x"], "removed": []}\n', ""),
        )
        self.assertEqual(self.seen, ("restore", ("r", self.home, self.system)))
        self.failure = True
        self.assertEqual(
            self.run_main("restore", "r"), (1, "", "::error::Launch reset refused: why\n")
        )

    def test_script_describes_itself(self):
        result = subprocess.run(
            [sys.executable, str(DIAGNOSTICS / "macos_launch_reset.py"), "--help"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0)
        self.assertIn(
            "Return a launch runner to its fresh state between two launch-gate scenarios.",
            " ".join(result.stdout.split()),
        )


if __name__ == "__main__":
    unittest.main()
