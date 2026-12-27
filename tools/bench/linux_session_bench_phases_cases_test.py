#!/usr/bin/env python3
# tools/bench/linux_session_bench_phases_cases_test.py
"""What each timed phase of linux-session-bench.py types and measures.

The daemon, its virtual keyboard and the clock are faked: each key written
schedules the rows the daemon would answer, so every latency is exact.
"""

from __future__ import annotations

import signal
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import linux_session_bench_cases_test as base  # noqa: E402

bench = base.bench
KEYBOARD = "Ergopti Bench Keyboard"


class Daemon:
    """A session that answers each written key with scripted rows."""

    def __init__(self, clock, answer=None):
        self.clock, self.trace = clock, clock.trace
        self.answer = answer or (lambda code, value: [(0.002, "K %d %d" % (code, value))])
        self.rows = []

    def write(self, code, value):
        for delay, row in self.answer(code, value):
            self.rows.append((self.clock.now + delay, row))

    def press_at(self, code, value):
        self.trace.append(("press", code, value))
        written = self.clock.now
        self.write(code, value)
        return written

    def tap(self, name, code, hold, gap):
        self.trace.append(("tap", name, code, hold, gap))
        self.write(code, 1)
        self.write(code, 0)

    def cursor(self):
        return len(self.rows)

    def rows_after(self, index):
        return self.rows[index:]


class PhaseCase(unittest.TestCase):
    def timed(self, phase, answer, *args):
        clock = base.Clock()
        session = Daemon(clock, answer)
        with mock.patch.object(bench, "time", clock):
            result = phase(session, *args)
        return result, clock.trace

    def assertFigures(self, values, expected):
        self.assertEqual([round(v, 3) for v in values], expected)


class KeyTests(PhaseCase):
    def test_the_first_key_after_a_boot_is_timed_press_to_output(self):
        value, trace = self.timed(bench.first_key, None)
        self.assertAlmostEqual(value, 2.0)
        self.assertEqual(
            trace,
            [("press", 35, 1), ("sleep", 0.015), ("press", 35, 0), ("sleep", 0.05)],
        )

    def test_a_first_key_that_never_leaves_is_none(self):
        value, _ = self.timed(bench.first_key, lambda code, value: [])
        self.assertIsNone(value)

    def test_plain_letters_rotate_and_a_space_breaks_every_twelve(self):
        latencies, trace = self.timed(bench.bench_keys, None, 25)
        self.assertFigures(latencies, [2.0] * 25)
        pressed = [row[1] for row in trace if row[0] == "press" and row[2] == 1]
        self.assertEqual(pressed, ([35, 36, 37, 38, 23, 24, 25] * 4)[:25])
        self.assertEqual(
            trace[:4], [("press", 35, 1), ("sleep", 0.015), ("press", 35, 0), ("sleep", 0.03)]
        )
        taps = [i for i, row in enumerate(trace) if row[0] == "tap"]
        self.assertEqual(taps, [12 * 4, 24 * 4 + 1])
        self.assertEqual(trace[12 * 4], ("tap", KEYBOARD, 57, 0.01, 0.03))

    def test_a_lost_key_is_not_counted(self):
        latencies, _ = self.timed(bench.bench_keys, lambda code, value: [], 2)
        self.assertEqual(latencies, [])


class TapHoldTests(PhaseCase):
    def test_the_release_is_timed_to_the_first_row_of_the_tap(self):
        def answer(code, value):
            return [] if value else [(0.004, "K 1 1"), (0.006, "K 1 0")]

        (latencies, rows), trace = self.timed(bench.bench_tap_hold, answer, 2)
        self.assertFigures(latencies, [4.0, 4.0])
        self.assertEqual(rows, ["K 1 1", "K 1 0"])
        kept = [row for row in trace if row != ("sleep", 0.005)]
        one = [("press", 58, 1), ("sleep", 0.04), ("press", 58, 0), ("sleep", 0.1)]
        self.assertEqual(kept, one * 2)
        quiet = sum(row[1] for row in trace[3 : trace.index(("sleep", 0.1))])
        self.assertAlmostEqual(quiet, 0.16, delta=0.006)

    def test_the_first_sample_rows_are_kept(self):
        taps = iter(["first", "second"])

        def answer(code, value):
            return [] if value else [(0.001, next(taps))]

        (_, rows), _ = self.timed(bench.bench_tap_hold, answer, 2)
        self.assertEqual(rows, ["first"])

    def test_a_silent_tap_is_not_counted(self):
        (latencies, rows), _ = self.timed(bench.bench_tap_hold, lambda c, v: [], 1)
        self.assertEqual((latencies, rows), ([], None))


def expansion(rows):
    """Answers the press of z with the scripted (delay, row) list."""

    def answer(code, value):
        return rows if (code, value) == (44, 1) else []

    return answer


GOOD = [(0.001, "K 14 1"), (0.002, "K 14 0"), (0.010, "K 50 1"), (0.012, "K 50 0"), (0.035, "a")]


class HotstringTests(PhaseCase):
    def test_an_expansion_is_timed_to_its_first_and_last_row(self):
        (first, last, per_char, sample), trace = self.timed(
            bench.bench_hotstrings, expansion(GOOD), 2
        )
        self.assertFigures(first, [1.0, 1.0])
        self.assertFigures(last, [35.0, 35.0])
        self.assertFigures(per_char, [5.0, 5.0])
        self.assertEqual(
            sample,
            ["+1.00 K 14 1", "+2.00 K 14 0", "+10.00 K 50 1", "+12.00 K 50 0", "+35.00 a"],
        )
        kept = [row for row in trace if row != ("sleep", 0.005)]
        one = [
            ("tap", KEYBOARD, 57, 0.01, 0.05),
            ("tap", KEYBOARD, 45, 0.01, 0.05),
            ("press", 44, 1),
            ("sleep", 0.01),
            ("press", 44, 0),
            ("sleep", 0.1),
        ]
        self.assertEqual(kept, one * 2)
        quiet = sum(row[1] for row in trace[5 : trace.index(("sleep", 0.1))])
        self.assertAlmostEqual(quiet, 0.225, delta=0.006)

    def test_output_without_an_erase_is_no_expansion(self):
        rows = [(0.001, "K 44 1"), (0.002, "x K 14 ")]
        (first, last, per_char, sample), _ = self.timed(bench.bench_hotstrings, expansion(rows), 1)
        self.assertEqual((first, last, per_char, sample), ([], [], [], None))

    def test_no_output_at_all_is_no_expansion(self):
        result, _ = self.timed(bench.bench_hotstrings, expansion([]), 1)
        self.assertEqual(result, ([], [], [], None))

    def test_an_erase_with_nothing_after_has_no_typing_cost(self):
        rows = [(0.001, "K 14 1"), (0.002, "K 14 0")]
        (first, last, per_char, _), _ = self.timed(bench.bench_hotstrings, expansion(rows), 1)
        self.assertFigures(first, [1.0])
        self.assertFigures(last, [2.0])
        self.assertEqual(per_char, [])

    def test_one_character_after_the_erase_costs_no_typing_time(self):
        rows = [(0.001, "K 14 0"), (0.004, "a")]
        (_, _, per_char, _), _ = self.timed(bench.bench_hotstrings, expansion(rows), 1)
        self.assertEqual(per_char, [0.0])

    def test_the_typing_cost_counts_from_the_last_erase(self):
        rows = [(0.001, "K 14 0"), (0.003, "K 14 0"), (0.011, "a"), (0.016, "b")]
        (_, _, per_char, _), _ = self.timed(bench.bench_hotstrings, expansion(rows), 1)
        self.assertFigures(per_char, [1.0])


class Process:
    def __init__(self, polls=None, pid=4242):
        self.pid, self.polls, self.waited = pid, polls, []

    def poll(self):
        return self.polls

    def wait(self, timeout):
        self.waited.append(timeout)


class Booting:
    """A session whose daemon writes "ready" after some time."""

    def __init__(self, clock, ready_after):
        self.clock, self.ready_at = clock, clock.now + ready_after
        self.folder = tempfile.TemporaryDirectory()
        self.log = Path(self.folder.name, "daemon.log")
        self.log.write_text("old Daemon ready")
        self.daemon_flags, self.daemon = ["--flag"], None
        self.env, self.daemon_env = {"A": "1", "B": "2"}, {"B": "3"}
        self.dumped = 0

    def log_text(self):
        text = self.log.read_text()
        return text + ("Daemon ready" if self.clock.now >= self.ready_at else "")

    def dump_log(self):
        self.dumped += 1


class DaemonTests(unittest.TestCase):
    def start(self, ready_after, polls=None, **options):
        clock, spawned = base.Clock(), []
        session = Booting(clock, ready_after)
        self.addCleanup(session.folder.cleanup)

        def popen(argv, **kwargs):
            kwargs["stdout"].close()
            spawned.append((argv, kwargs))
            return Process(polls)

        driver = options.pop("installed", None)
        with (
            mock.patch.object(bench, "time", clock),
            mock.patch.object(bench.subprocess, "Popen", popen),
            mock.patch.object(bench, "DAEMON_DRIVER", driver),
        ):
            try:
                value, failure = bench.start_daemon(session, **options), None
            except bench.cs.ProofFailure as error:
                value, failure = None, str(error)
        return session, clock, spawned, value, failure

    def test_the_daemon_is_spawned_on_the_pinned_triggers_and_timed(self):
        session, clock, spawned, value, _ = self.start(0.009)
        self.assertAlmostEqual(value, 10.0)
        self.assertEqual(set(clock.trace), {("sleep", 0.002)})
        argv, kwargs = spawned[0]
        triggers = str(bench.cs.DRIVER / "tests/e2e/fixtures/daemon_keys.toml")
        self.assertEqual(
            argv,
            ["luajit", "ergopti_hotstrings.lua", "--verbose", "--flag", "--config", triggers],
        )
        self.assertEqual(kwargs["cwd"], bench.cs.DRIVER)
        self.assertEqual(kwargs["env"], {"A": "1", "B": "3"})
        self.assertEqual(kwargs["stderr"], bench.subprocess.STDOUT)
        self.assertIs(kwargs["start_new_session"], True)
        self.assertEqual(Path(kwargs["stdout"].name), session.log)
        self.assertEqual(session.log.read_text(), "")
        self.assertEqual(session.daemon.pid, 4242)

    def test_every_trigger_keeps_the_users_own_choices(self):
        _, _, spawned, _, _ = self.start(0.0, every_trigger=True)
        self.assertEqual(spawned[0][0], ["luajit", "ergopti_hotstrings.lua", "--verbose", "--flag"])

    def test_an_installed_tree_is_booted_through_its_own_path(self):
        _, _, spawned, _, _ = self.start(0.0, installed=Path("/opt/tree/linux"))
        self.assertEqual(spawned[0][0][1], str(Path("/opt/tree/linux/ergopti_hotstrings.lua")))
        self.assertEqual(spawned[0][1]["cwd"], Path("/opt/tree/linux"))

    def test_a_daemon_that_exits_before_ready_fails_with_its_log(self):
        session, _, _, _, failure = self.start(5.0, polls=1)
        self.assertEqual(failure, "the daemon did not report itself ready")
        self.assertEqual(session.dumped, 1)

    def test_a_daemon_that_exits_with_status_zero_fails_too(self):
        _, clock, _, _, failure = self.start(5.0, polls=0)
        self.assertEqual((failure, clock.trace), ("the daemon did not report itself ready", []))

    def test_a_daemon_silent_for_a_minute_is_given_up(self):
        _, clock, _, _, failure = self.start(1000.0)
        self.assertEqual(failure, "the daemon did not report itself ready")
        self.assertAlmostEqual(clock.now, 160.0, delta=0.0041)

    def test_a_daemon_at_exactly_one_minute_is_still_waited_for(self):
        clock = base.Clock()
        clock.sleep = lambda seconds: (
            clock.trace.append(seconds),
            setattr(clock, "now", clock.now + 30),
        )
        session = Booting(clock, 1000.0)
        self.addCleanup(session.folder.cleanup)

        def popen(argv, **kwargs):
            kwargs["stdout"].close()
            return Process()

        with (
            mock.patch.object(bench, "time", clock),
            mock.patch.object(bench.subprocess, "Popen", popen),
            self.assertRaises(bench.cs.ProofFailure),
        ):
            bench.start_daemon(session)
        self.assertEqual(clock.trace, [0.002] * 3)

    def test_stopping_signals_the_group_and_times_the_exit(self):
        clock, session, sent = base.Clock(), types.SimpleNamespace(daemon=Process()), []

        def killpg(pid, kind):
            sent.append((pid, kind))
            clock.now += 0.25

        with mock.patch.object(bench, "time", clock), mock.patch.object(bench.os, "killpg", killpg):
            self.assertAlmostEqual(bench.stop_daemon(session), 250.0)
        self.assertEqual(sent, [(4242, signal.SIGTERM)])
        self.assertEqual(session.daemon.waited, [30])


if __name__ == "__main__":
    unittest.main()
