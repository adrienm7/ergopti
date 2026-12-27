#!/usr/bin/env python3
# tools/bench/linux_full_catalogue_cases_test.py
"""What the full catalogue phase types, and the figures it reports.

The daemon, the clock and /proc are faked: each key written schedules the rows
the daemon would answer, so every latency and order is exact.
"""

from __future__ import annotations

import io
import os
import random
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import linux_session_bench_cases_test as base  # noqa: E402

phase = base.bench.linux_full_catalogue
bench = base.bench

# Linux evdev codes of the keys of a US keyboard.
EVDEV = dict(zip("qwertyuiop", range(16, 26)))
EVDEV.update(zip("asdfghjkl", range(30, 39)))
EVDEV.update(zip("zxcvbnm", range(44, 51)))
EVDEV[" "] = 57


class Session:
    def __init__(self, clock, answer=None):
        self.clock, self.trace = clock, clock.trace
        self.answer = answer or (lambda code, value: [(0.003, "K %d %d" % (code, value))])
        self.rows, self.text = [], ""

    def press_at(self, code, value):
        self.trace.append(("press", code, value))
        written = self.clock.now
        for delay, row in self.answer(code, value):
            self.rows.append((self.clock.now + delay, row))
        return written

    def tap(self, name, code, hold, gap):
        self.trace.append(("tap", name, code, hold, gap))

    def cursor(self):
        return len(self.rows)

    def rows_after(self, index):
        return self.rows[index:]

    def editor_state(self):
        return (self.text, 0)


class Phase(unittest.TestCase):
    def run_phase(self, body, answer, *args, text=""):
        clock = base.Clock()
        session = Session(clock, answer)
        session.text = text
        fake = types.SimpleNamespace(
            KEYBOARD="board",
            summarize=bench.summarize,
            wait_row=bench.wait_row,
            wait_quiet=lambda s, cursor, quiet: clock.trace.append(("quiet", quiet)),
        )
        with mock.patch.object(phase, "time", clock), mock.patch.object(bench, "time", clock):
            result = body(session, fake, *args)
        return result, [row for row in clock.trace if row != ("sleep", 0.0005)]

    def assertFigures(self, values, expected):
        self.assertEqual([round(v, 3) for v in values], expected)


class SetupTests(unittest.TestCase):
    def test_every_letter_has_its_keyboard_code(self):
        self.assertEqual(phase.CODES, EVDEV)

    def test_every_category_is_enabled_the_way_the_menu_does(self):
        asked = []
        session = types.SimpleNamespace(env={"HOME": "/h"})
        with mock.patch.object(phase.subprocess, "run", lambda *a, **k: asked.append((a, k))):
            phase.enable_every_category(session)
        (command,), options = asked[0]
        self.assertEqual(command[:2], ["luajit", "-e"])
        self.assertEqual(options, {"cwd": phase.cs.DRIVER, "env": session.env, "check": True})

    def lua(self, changed):
        stubs = {
            "core/lifecycle/engine/compat/utf8.lua": "return {install=function() print('utf8') end}",
            "hotstrings/engine/engine.lua": "return {new=function() return 'engine' end}",
            "hotstrings/engine/catalogue/config.lua": "return {"
            "init=function(e, n) print('init', e, n) end,"
            "load_all=function(a, b) print('load', a, b) end,"
            "enable_all=function() print('enable') return %s end}" % changed,
        }
        with tempfile.TemporaryDirectory() as folder:
            for name, source in stubs.items():
                path = Path(folder, name)
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(source)
            return subprocess.run(
                ["luajit", "-e", phase.ENABLE_ALL],
                cwd=folder,
                env=dict(os.environ, LUA_PATH=folder + "/?.lua;;"),
                capture_output=True,
                text=True,
            )

    def test_the_catalogue_is_loaded_then_enabled(self):
        done = self.lua("3")
        self.assertEqual((done.returncode, done.stderr), (0, ""))
        self.assertEqual(done.stdout, "utf8\ninit\tengine\tnil\nload\tnil\ttrue\nenable\n")

    def test_a_choice_that_changed_nothing_fails(self):
        for answer in ("0", "nil, 'no file'"):
            self.assertNotEqual(self.lua(answer).returncode, 0, answer)


class TypingTests(Phase):
    def test_prose_is_typed_at_a_seeded_human_pace(self):
        (presses, releases), trace = self.run_phase(phase._type, None, 48)
        self.assertFigures(presses, [3.0] * 48)
        self.assertFigures(releases, [3.0] * 48)
        text = "this quick brown fox jumps over that lazy dog "
        keys = [EVDEV[text[i % len(text)]] for i in range(48)]
        self.assertEqual(
            [row[1:] for row in trace if row[0] == "press"],
            [(code, value) for code in keys for value in (1, 0)],
        )
        pace = random.Random(7)
        waits = [row[1] for row in trace if row[0] == "sleep"]
        self.assertEqual(waits, [pace.uniform(0.03, 0.12) / 2 for _ in range(96)])

    def test_a_lost_key_has_no_latency(self):
        (presses, releases), _ = self.run_phase(phase._type, lambda c, v: [], 1)
        self.assertEqual((presses, releases), ([], []))


class RolloverTests(Phase):
    def test_the_second_key_is_timed_while_the_first_is_held(self):
        latencies, trace = self.run_phase(phase._roll, None, 2)
        self.assertFigures(latencies, [3.0, 3.0])
        first = [
            ("press", EVDEV["t"], 1),
            ("sleep", 0.003),
            ("press", EVDEV["h"], 1),
        ]
        tail = [
            ("sleep", 0.03),
            ("press", EVDEV["t"], 0),
            ("press", EVDEV["h"], 0),
            ("sleep", 0.06),
        ]
        self.assertEqual(trace[:3], first)
        self.assertEqual(trace[3:7], tail)
        self.assertEqual(
            [row[1] for row in trace[7:] if row[0] == "press" and row[2] == 1],
            [EVDEV["i"], EVDEV["s"]],
        )

    def test_a_doubled_letter_cannot_roll_over_itself(self):
        with mock.patch.object(phase, "TEXT", "aabc"):
            latencies, trace = self.run_phase(phase._roll, None, 2)
        self.assertEqual(len(latencies), 1)
        self.assertEqual(trace[0], ("press", EVDEV["b"], 1))

    def test_a_lost_second_key_has_no_latency(self):
        latencies, _ = self.run_phase(phase._roll, lambda c, v: [], 1)
        self.assertEqual(latencies, [])


class ExpandTests(Phase):
    def test_the_last_trigger_key_is_timed_to_the_first_and_last_character(self):
        rows = [(0.001, "K 14 0"), (0.002, "K 14 0"), (0.008, "K 20 1"), (0.02, "K 20 0")]
        answer = lambda code, value: rows if (code, value) == (EVDEV["r"], 1) else []  # noqa: E731
        with mock.patch.object(phase, "TRIGGER", "tlr"):
            (first, last), trace = self.run_phase(phase._expand, answer, 1)
        self.assertFigures(first, [8.0])
        self.assertFigures(last, [20.0])
        self.assertEqual(
            trace,
            [
                ("tap", "board", 57, 0.02, 0.12),
                ("tap", "board", EVDEV["t"], 0.02, 0.1),
                ("tap", "board", EVDEV["l"], 0.02, 0.1),
                ("press", EVDEV["r"], 1),
                ("sleep", 0.02),
                ("press", EVDEV["r"], 0),
                ("quiet", 0.2),
            ],
        )

    def test_one_character_after_one_erase_is_enough(self):
        rows = [(0.001, "K 14 0"), (0.004, "K 20 1")]
        answer = lambda code, value: rows if (code, value) == (EVDEV["r"], 1) else []  # noqa: E731
        with mock.patch.object(phase, "TRIGGER", "r"):
            (first, last), _ = self.run_phase(phase._expand, answer, 1)
        self.assertFigures(first, [4.0])
        self.assertFigures(last, [4.0])

    def test_the_shipped_trigger_ends_on_l_d_r(self):
        _, trace = self.run_phase(phase._expand, lambda c, v: [], 2)
        taps = [row[2] for row in trace if row[0] == "tap"]
        self.assertEqual(taps, [57, EVDEV["t"], EVDEV["l"], EVDEV["d"]] * 2)

    def test_nothing_erased_or_nothing_typed_is_no_expansion(self):
        for rows in ([], [(0.001, "K 20 1")], [(0.001, "K 20 1"), (0.002, "K 14 0")]):
            answer = lambda code, value: rows if (code, value) == (EVDEV["r"], 1) else []  # noqa: E731
            result, _ = self.run_phase(phase._expand, answer, 1)
            self.assertEqual(result, ([], []), rows)


def pasting(rows, next_rows):
    def answer(code, value):
        if value != 1:
            return []
        if code == 57:
            return rows
        return next_rows if code == EVDEV["k"] else []

    return answer


class PasteTests(Phase):
    def test_the_pasted_word_and_the_next_key_are_timed(self):
        # The later repeat of a row must not move its first arrival.
        rows = [(0.040, "K %d 1" % EVDEV["v"]), (0.200, "K %d 1" % EVDEV["v"])]
        report, trace = self.run_phase(
            phase._paste, pasting(rows, [(0.050, "K %d 1" % EVDEV["k"])]), 1, text="thé k e k"
        )
        self.assertEqual(report["word_end_to_paste_ms"], bench.summarize([40.0]))
        self.assertEqual(report["next_key_held_ms"], bench.summarize([50.0]))
        self.assertEqual((report["words_in_order"], report["words_typed"]), (1, 1))
        self.assertEqual(
            trace,
            [
                ("tap", "board", 57, 0.02, 0.12),
                ("tap", "board", EVDEV["t"], 0.02, 0.1),
                ("tap", "board", EVDEV["h"], 0.02, 0.1),
                ("tap", "board", EVDEV["e"], 0.02, 0.1),
                ("press", 57, 1),
                ("sleep", 0.003),
                ("press", EVDEV["k"], 1),
                ("sleep", 0.02),
                ("press", 57, 0),
                ("press", EVDEV["k"], 0),
                ("quiet", 0.3),
            ],
        )

    def test_a_paste_or_a_key_that_never_came_is_not_counted(self):
        v, k = [(0.01, "K %d 1" % EVDEV["v"])], [(0.01, "K %d 1" % EVDEV["k"])]
        for rows, after in ((v, []), ([], k)):
            report, _ = self.run_phase(phase._paste, pasting(rows, after), 2, text=None)
            self.assertEqual(report["word_end_to_paste_ms"], {"n": 0})
            self.assertEqual(report["next_key_held_ms"], {"n": 0})
            self.assertEqual((report["words_in_order"], report["words_typed"]), (0, 2))


def proc(stat, status):
    def fake(path):
        return io.StringIO({"/proc/9/stat": stat, "/proc/9/status": status}[path])

    return fake


class IdleTests(unittest.TestCase):
    STAT = "9 (lua jit) x) S " + " ".join(str(n) for n in range(100, 130))
    STATUS = "Name:\tx\nnonvoluntary_ctxt_switches:\t9\nvoluntary_ctxt_switches:\t42\n"

    def test_cpu_time_and_wake_ups_are_read_from_proc(self):
        with (
            mock.patch("builtins.open", proc(self.STAT, self.STATUS)),
            mock.patch.object(phase.os, "sysconf", {"SC_CLK_TCK": 100}.get),
        ):
            self.assertEqual(phase._usage(9), ((110 + 111) / 100, 42))

    def test_the_quiet_daemon_costs_the_difference_over_the_window(self):
        clock, readings = base.Clock(), iter([(1.0, 100), (1.3334, 140)])
        session = types.SimpleNamespace(daemon=types.SimpleNamespace(pid=9))
        with (
            mock.patch.object(phase, "time", clock),
            mock.patch.object(phase, "_usage", lambda pid: next(readings)),
        ):
            result = phase._idle(session, 3)
        self.assertEqual(result, {"wakes_per_s": 13.3, "cpu_percent": 11.11})
        self.assertEqual(clock.trace, [("sleep", 7), ("sleep", 3)])

    def test_a_boot_waits_for_the_first_focus_answer(self):
        clock = base.Clock()
        session = types.SimpleNamespace(tap=lambda *a: clock.trace.append(("tap", *a)))
        fake = types.SimpleNamespace(
            KEYBOARD="board",
            start_daemon=lambda s, every_trigger: (
                clock.trace.append(("start", every_trigger)) or 5.0
            ),
        )
        with mock.patch.object(phase, "time", clock):
            self.assertEqual(phase._boot(session, fake), 5.0)
        self.assertEqual(
            clock.trace, [("start", True), ("sleep", 1.0), ("tap", "board", 57), ("sleep", 1.0)]
        )


class RunTests(unittest.TestCase):
    def run_all(self, keys, spans):
        calls = []

        def record(name, answer):
            return lambda *args: calls.append((name, *args[2:])) or answer

        session = types.SimpleNamespace(log_text=lambda: "the log", daemon_flags=["--tray"])
        fake = types.SimpleNamespace(
            summarize=bench.summarize,
            stop_daemon=lambda s: calls.append(("stop",)),
            daemon_spans=lambda log: calls.append(("spans", log)) or spans,
        )
        with mock.patch.multiple(
            phase,
            enable_every_category=lambda s: calls.append(("enable",)),
            _boot=record("boot", 12.345),
            _type=record("type", ([1.0], [2.0])),
            _expand=record("expand", ([3.0], [4.0])),
            _roll=record("roll", [5.0]),
            _idle=lambda s, seconds: calls.append(("idle", seconds)) or {"wakes_per_s": 1},
            _paste=record("paste", {"words_typed": 1}),
        ):
            report = phase.run(session, fake, keys)
        return session, calls, report

    def test_the_phase_reports_each_figure(self):
        session, calls, report = self.run_all(205, {"hotstring.expand": {"n": 23}})
        self.assertEqual(session.daemon_flags, [])
        self.assertEqual(
            calls,
            [
                ("enable",),
                ("boot",),
                ("type", 205),
                ("expand", 20),
                ("roll", 102),
                ("idle", 8),
                ("stop",),
                ("spans", "the log"),
                ("boot",),
                ("paste", 20),
                ("stop",),
            ],
        )
        self.assertEqual(
            report,
            {
                "spawn_to_ready_ms": 12.3,
                "press_to_output_ms": bench.summarize([1.0]),
                "release_to_output_ms": bench.summarize([2.0]),
                "rollover_to_output_ms": bench.summarize([5.0]),
                "trigger_to_first_character_ms": bench.summarize([3.0]),
                "trigger_to_last_character_ms": bench.summarize([4.0]),
                "idle": {"wakes_per_s": 1},
                "daemon_spans": {"hotstring.expand": {"n": 23}},
                "prose_expansions": 3,
                "pasted_expansion": {"words_typed": 1},
            },
        )

    def test_a_short_run_still_expands_ten_triggers(self):
        _, calls, report = self.run_all(40, {})
        self.assertIn(("expand", 10), calls)
        self.assertEqual(report["prose_expansions"], -10)


if __name__ == "__main__":
    unittest.main()
