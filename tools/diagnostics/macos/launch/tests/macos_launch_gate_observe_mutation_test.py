#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_launch_gate_observe_mutation_test.py
"""What the launch gate reads from a running application: processes, logs,
quit timing, owned windows and system logs.

ps, osascript and log are fakes and the clock is simulated; files live in a
temporary folder.
"""

import gzip
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_launch_gate as gate  # noqa: E402
from macos_launch_gate_mutation_support import done  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]

PS = ["ps", "-axo", "pid=,command="]


class Base(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.now = 0.0
        self.sleeps = []

    def patch(self, target, name, value):
        patcher = mock.patch.object(target, name, value)
        patcher.start()
        self.addCleanup(patcher.stop)

    def clock(self):
        def sleep(seconds):
            self.sleeps.append(seconds)
            self.now += seconds

        self.patch(gate.time, "monotonic", lambda: self.now)
        self.patch(gate.time, "sleep", sleep)
        return sleep


def strict(command, options, code=0, out="", err=""):
    """Answer like subprocess.run: text only when captured and decoded."""
    if not options.get("capture_output"):
        return done(command, code, None, None)
    if not options.get("text"):
        return done(command, code, out.encode(), err.encode())
    if options.get("check") and code:
        raise subprocess.CalledProcessError(code, command)
    return done(command, code, out, err)


class Processes(Base):
    def table(self, code, out):
        def run(command, **options):
            self.assertEqual(command, PS)
            return strict(command, options, code, out)

        self.patch(gate.subprocess, "run", run)

    def test_only_the_exact_command_counts(self):
        self.table(0, " 4 /a/Bin\n5 /a/Bin --x\n\n6\n")
        self.assertEqual(gate.processes(Path("/a/Bin")), [4])

    def test_a_refused_process_table_is_not_an_empty_one(self):
        self.table(1, "")
        with self.assertRaises(subprocess.CalledProcessError):
            gate.processes(Path("/a/Bin"))
        with self.assertRaises(subprocess.CalledProcessError):
            gate.running_bundle(lambda table: None, timeout=1, sleep=lambda _: None)

    def test_the_running_bundle_is_waited_for(self):
        self.table(0, "4 /a/Bin\n")
        sleep = self.clock()
        answers = iter((None, None, Path("/found")))
        tables = []

        def find(table):
            tables.append(table)
            return next(answers)

        self.assertEqual(gate.running_bundle(find, sleep=sleep), Path("/found"))
        self.assertEqual(tables, ["4 /a/Bin\n"] * 3)
        self.assertEqual(self.sleeps, [0.25, 0.25])

    def test_the_wait_ends_exactly_at_its_timeout(self):
        self.table(0, "")
        sleep = self.clock()
        self.assertIsNone(gate.running_bundle(lambda _: None, timeout=1, sleep=sleep))
        self.assertEqual(self.sleeps, [0.25] * 4)

    def test_a_bundle_is_waited_for_fifteen_seconds_by_default(self):
        self.table(0, "")
        sleep = self.clock()
        self.assertIsNone(gate.running_bundle(lambda _: None, sleep=sleep))
        self.assertEqual(self.now, 15.0)


class Logs(Base):
    def test_an_absent_log_reads_as_empty_and_bad_bytes_are_replaced(self):
        self.assertEqual(gate.read_text(self.root / "absent"), "")
        log = self.root / "log"
        log.write_bytes("é".encode() + b"\xff")
        self.assertEqual(gate.read_text(log), "é\ufffd")

    def test_only_the_dated_unified_driver_logs_are_read_in_order(self):
        for name in (
            f"{APP}_2026-01-02.log",
            f"{APP}_2026-01-01.log",
            f"{APP}_errors_2026-01-01.log",
            f"{APP}_gestures.log",
            f"{APP}_errors_9.log",
            f"{APP}_x1.log",
            "other_1.log",
        ):
            (self.root / name).write_text(name, encoding="utf-8")
        self.assertEqual(
            gate.driver_logs({"logs_dir": self.root}),
            f"{APP}_2026-01-01.log\n{APP}_2026-01-02.log",
        )

    def test_a_single_digit_date_counts(self):
        (self.root / f"{APP}_1.log").write_text("one", encoding="utf-8")
        self.assertEqual(gate.driver_logs({"logs_dir": self.root}), "one")

    def test_an_unreadable_logs_folder_reads_as_empty(self):
        logs = mock.Mock()
        logs.glob.side_effect = OSError("refused")
        self.assertEqual(gate.driver_logs({"logs_dir": logs}), "")


class Quit(Base):
    def setUp(self):
        super().setUp()
        self.clock()
        self.exits = {"a": 1.0, "b": 2.0}
        self.calls = []
        self.osascript = None
        self.patch(gate, "processes", self.alive)
        self.patch(gate.subprocess, "run", self.run_quit)

    def alive(self, executable):
        return [1] if self.now < self.exits[executable.name] else []

    def run_quit(self, command, **options):
        self.calls.append((command, options))
        if self.osascript:
            raise self.osascript
        return done(command, 0, "", "")

    def stop(self, evidence=None):
        return gate.quit_application("the.id", (Path("/x/a"), Path("/x/b")), evidence)

    def test_the_quit_event_is_sent_once_and_both_exits_are_timed(self):
        evidence = {}
        self.assertEqual(self.stop(evidence), 2.0)
        self.assertEqual(evidence, {"exits": {"a": 1.0, "b": 2.0}})
        self.assertEqual(
            self.calls,
            [
                (
                    ["osascript", "-e", 'tell application id "the.id" to quit'],
                    {"capture_output": True, "text": True, "timeout": 10},
                )
            ],
        )
        self.assertEqual(set(self.sleeps), {0.25})

    def test_exit_times_are_counted_from_the_quit_and_rounded(self):
        self.now = 100.0001
        self.exits = {"a": 100.0, "b": 101.0}
        evidence = {}
        self.assertEqual(self.stop(evidence), 1.0)
        self.assertEqual(evidence["exits"], {"a": 0.0, "b": 1.0})

    def test_exit_times_keep_millisecond_precision(self):
        self.exits = {"a": 0.0, "b": 0.0}
        ticks = iter((0.0, 0.0, 0.00044, 0.00044, 0.00044))
        self.patch(gate.time, "monotonic", lambda: next(ticks))
        evidence = {}
        self.assertEqual(self.stop(evidence), 0.0)
        self.assertEqual(evidence["exits"], {"a": 0.0, "b": 0.0})

    def test_a_survivor_at_the_bound_is_named(self):
        self.exits = {"a": 1.0, "b": 10.25}
        evidence = {}
        self.assertIsNone(self.stop(evidence))
        self.assertEqual(evidence["survivors"], ["b"])
        self.assertEqual(self.now, 10.0)

    def test_without_evidence_a_timeout_is_still_a_failure(self):
        self.exits = {"a": 99.0, "b": 99.0}
        self.osascript = subprocess.TimeoutExpired("osascript", 10)
        self.assertIsNone(self.stop())

    def test_an_unanswered_event_is_recorded(self):
        self.osascript = subprocess.TimeoutExpired("osascript", 10)
        evidence = {}
        self.assertEqual(self.stop(evidence), 2.0)
        self.assertTrue(evidence["unanswered"])
        self.now = 0.0
        self.assertEqual(self.stop(), 2.0)


class Windows(Base):
    def setUp(self):
        super().setUp()
        self.clock()
        self.pids = {"a": [7]}
        self.lookups = []
        self.calls = []
        self.answer = (0, "name, title\n", "")
        self.patch(gate, "processes", self.alive)
        self.patch(gate.subprocess, "run", self.query)

    def alive(self, path):
        self.lookups.append(path)
        return self.pids[Path(path).name].copy()

    def query(self, command, **options):
        self.calls.append((command, options))
        if isinstance(self.answer, BaseException):
            raise self.answer
        return strict(command, options, *self.answer)

    def collect(self):
        receipt = gate.collect_owned_windows(self.root, (Path("/x/a"),))
        text = json.dumps(receipt, indent=2) + "\n"
        for name in ("windows.json", "windows.txt"):
            self.assertEqual((self.root / name).read_text(encoding="utf-8"), text)
        return receipt

    def test_an_observed_window_query(self):
        receipt = self.collect()
        row = {"pid": 7, "executable": str(Path("/x/a")), "status": "observed"}
        row.update(exit_status=0, stdout="name, title\n", stderr="")
        self.assertEqual(
            receipt,
            {
                "status": "observed",
                "ui_qualified": True,
                "owners": [{"executable": str(Path("/x/a")), "pids": [7]}],
                "observations": [row],
                "timeout_seconds": 30,
            },
        )
        command, options = self.calls[0]
        self.assertEqual(command[:2], ["osascript", "-e"])
        self.assertIn("unix id is 7\n", command[2])
        self.assertEqual(options, {"capture_output": True, "text": True, "timeout": 30})

    def test_nothing_owned_is_refused_and_nothing_running_is_stated(self):
        with self.assertRaisesRegex(ValueError, "requires exact executable identities"):
            gate.collect_owned_windows(self.root, ())
        self.pids = {"a": []}
        receipt = self.collect()
        self.assertEqual((receipt["status"], receipt["ui_qualified"]), ("not_running", False))

    def cause(self):
        receipt = self.collect()
        self.assertEqual((receipt["status"], receipt["ui_qualified"]), ("unavailable", False))
        return receipt["observations"][0]

    def test_a_refused_query_is_not_an_observation(self):
        self.answer = (1, "", "no access")
        row = self.cause()
        self.assertEqual(row["status"], "unavailable")
        self.assertEqual(row["cause"], "Owned window query refused (exit 1)")
        self.assertEqual(row["stderr"], "no access")

    def test_a_process_that_left_before_or_during_the_query_is_named(self):
        answers = iter(([7], []))
        self.patch(gate, "processes", lambda _: next(answers))
        self.assertEqual(self.cause()["cause"], "Owned process exited before its window query")
        self.assertEqual(self.calls, [])
        answers = iter(([7], [7], []))
        self.assertEqual(
            self.cause()["cause"], "Owned process changed before window evidence admission"
        )

    def test_the_budget_is_thirty_seconds_over_all_queries(self):
        answers = iter(([7], [7]))

        def late(_path):
            found = next(answers)
            self.now = 30.0
            return found

        self.patch(gate, "processes", late)
        self.now = 0.0
        ticks = iter((0.0, 30.0))
        self.patch(gate.time, "monotonic", lambda: next(ticks))
        self.assertEqual(
            self.cause()["cause"], "TimeoutError: Owned window collection exhausted its 30 s budget"
        )
        self.assertEqual(self.calls, [])

    def test_a_last_second_query_still_runs(self):
        ticks = iter((0.0, 29.5))
        self.patch(gate.time, "monotonic", lambda: next(ticks))
        self.assertEqual(self.collect()["status"], "observed")
        self.assertEqual(self.calls[0][1]["timeout"], 0.5)

    def test_a_timed_out_query_keeps_what_it_printed(self):
        for output, errors, kept in (
            (b"o\xff", b"e\xff", ("o\ufffd", "e\ufffd")),
            ("out", "err", ("out", "err")),
            (None, None, ("", "")),
            (b"", b"", ("", "")),
            ("", "", ("", "")),
        ):
            with self.subTest(output=output):
                self.answer = subprocess.TimeoutExpired("osascript", 30, output, errors)
                row = self.cause()
                self.assertEqual((row["stdout"], row["stderr"]), kept)
                self.assertIn("TimeoutExpired", row["cause"])

    def test_an_unavailable_tool_is_recorded_without_output(self):
        self.answer = OSError("no osascript")
        row = self.cause()
        self.assertEqual(row["cause"], "OSError: no osascript")
        self.assertNotIn("stdout", row)


class SystemLogs(Base):
    def setUp(self):
        super().setUp()
        self.calls = []
        self.reply = (0, "text", "")
        self.patch(gate.subprocess, "run", self.log)

    def log(self, command, **options):
        self.calls.append((command, options))
        if isinstance(self.reply, BaseException):
            raise self.reply
        return strict(command, options, *self.reply)

    def collect(self):
        receipts = gate.collect_unified_logs(self.root, (("a.log", "P"),))
        index = (self.root / "unified-log-collection.json").read_text(encoding="utf-8")
        self.assertEqual(index, json.dumps(receipts, indent=2) + "\n")
        return receipts[0]

    def test_the_last_four_minutes_are_archived_whole(self):
        receipt = self.collect()
        self.assertEqual(
            self.calls,
            [
                (
                    ["log", "show", "--style", "syslog", "--info", "--debug"]
                    + ["--last", "4m", "--predicate", "P"],
                    {"capture_output": True, "text": True, "timeout": 120},
                )
            ],
        )
        self.assertEqual(
            receipt,
            {
                "file": "a.log",
                "status": "captured",
                "exit_status": 0,
                "stderr": "",
                "characters": 4,
                "preview_truncated": False,
                "archive_file": "a.log.gz",
            },
        )
        self.assertEqual((self.root / "a.log").read_text(encoding="utf-8"), "text")

    def test_the_preview_and_the_errors_are_bounded_tails(self):
        for size, truncated in ((400000, False), (400001, True)):
            with self.subTest(size=size):
                self.reply = (1, "a" + "b" * (size - 1), "x" + "e" * 4000)
                receipt = self.collect()
                self.assertEqual(receipt["status"], "unavailable")
                self.assertEqual(receipt["stderr"], "e" * 4000)
                self.assertEqual(receipt["preview_truncated"], truncated)
                preview = (self.root / "a.log").read_text(encoding="utf-8")
                self.assertEqual(len(preview), 400000)
                with gzip.open(self.root / "a.log.gz", "rt", encoding="utf-8") as handle:
                    self.assertEqual(len(handle.read()), size)

    def test_a_failed_collection_records_its_cause(self):
        self.reply = OSError("no log")
        receipt = self.collect()
        self.assertEqual(receipt["cause"], "OSError: no log")
        self.assertEqual((self.root / "a.log").read_text(encoding="utf-8"), "OSError: no log\n")

    def test_security_logs_need_a_disposable_mac_and_a_new_folder(self):
        refusal = "^Security log observation requires a disposable macOS CI runner$"
        for platform, actions in (("linux", "true"), ("darwin", "false")):
            with (
                mock.patch.object(gate.sys, "platform", platform),
                mock.patch.dict(os.environ, {"GITHUB_ACTIONS": actions}),
                self.assertRaisesRegex(RuntimeError, refusal),
            ):
                gate.collect_security_logs(self.root / "new")
        self.patch(gate.sys, "platform", "darwin")
        with mock.patch.dict(os.environ, {"GITHUB_ACTIONS": "true"}):
            previous = os.getcwd()
            self.addCleanup(os.chdir, previous)
            os.chdir(self.root)
            receipts = gate.collect_security_logs("deep/new")
            with self.assertRaises(FileExistsError):
                gate.collect_security_logs("deep/new")
        self.assertEqual([r["file"] for r in receipts], ["security-system.log"])
        self.assertIn('process == "trustd"', self.calls[0][0][-1])


if __name__ == "__main__":
    unittest.main()
