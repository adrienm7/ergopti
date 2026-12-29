#!/usr/bin/env python3
# tools/bench/linux_session_bench_cases_test.py
"""Figures, rows and budget verdicts of linux-session-bench.py.

No desktop, daemon or root is needed: the container session is faked and the
clock only moves when the code sleeps. The other session bench tests import the
loader and the fakes from here.
"""

from __future__ import annotations

import contextlib
import importlib.util
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

BENCH_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(BENCH_DIR))
sys.path.insert(0, str(BENCH_DIR.parent / "lib" / "_generated"))

from repo_paths import rel  # noqa: E402  (the generated projection)


def load():
    spec = importlib.util.spec_from_file_location(
        "session_bench", BENCH_DIR / "linux-session-bench.py"
    )
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


bench = load()


class Clock:
    """Time that moves only when the code under test sleeps."""

    def __init__(self, trace=None, start=100.0):
        self.now = start
        self.trace = [] if trace is None else trace
        self.reads = 0

    def monotonic(self):
        self.reads += 1
        if self.reads > 200000:
            raise AssertionError("the code waits for ever")
        return self.now

    def sleep(self, seconds):
        self.trace.append(("sleep", seconds))
        self.now += seconds


class Rows:
    """A session whose output rows are scripted by the test."""

    def __init__(self, rows=()):
        self.rows = list(rows)
        self.asked = []

    def rows_after(self, index):
        self.asked.append(index)
        return self.rows[index:]


def event(kind, code, value):
    return bench.cs.EVENT.pack(1, 2, kind, code, value)


class SummaryTests(unittest.TestCase):
    def test_nothing_measured_counts_zero(self):
        self.assertEqual(bench.summarize([]), {"n": 0})

    def test_median_p95_and_max_are_rounded_to_hundredths(self):
        values = [float(v) + 0.001234 for v in range(20, 0, -1)]
        self.assertEqual(
            bench.summarize(values), {"n": 20, "median": 10.5, "p95": 19.0, "max": 20.0}
        )
        self.assertEqual(
            bench.summarize([1.2346]), {"n": 1, "median": 1.23, "p95": 1.23, "max": 1.23}
        )
        self.assertEqual(
            bench.summarize([1.126, 2.128]), {"n": 2, "median": 1.63, "p95": 2.13, "max": 2.13}
        )

    def test_p95_takes_the_nearest_rank(self):
        self.assertEqual(bench.summarize(list(range(1, 101)))["p95"], 95)
        self.assertEqual(bench.summarize(list(range(1, 11)))["p95"], 10)
        self.assertEqual(bench.summarize(list(range(1, 32)))["p95"], 29)


class BenchSessionTests(unittest.TestCase):
    def session(self, writer=None):
        with mock.patch.object(bench.cs.Session, "__init__", return_value=None) as init:
            session = bench.BenchSession("x11", ["device"], layout="fr")
        init.assert_called_once_with("x11", ["device"], layout="fr")
        session.desktop_writer = writer
        session.uinput_reader = 41
        session.sent = []
        session.to_desktop = session.sent.append
        return session

    def read(self, session, chunks):
        clock, asked = Clock(), []
        feed = iter([*chunks, b""])

        def fake_read(handle, size):
            asked.append((handle, size))
            clock.now += 1
            return next(feed)

        with (
            mock.patch.object(bench.os, "read", fake_read),
            mock.patch.object(bench, "time", clock),
        ):
            session.read_uinput()
        return asked

    def test_a_new_session_has_no_row_and_no_flag(self):
        session = self.session()
        self.assertEqual((session.stamped, session.daemon_flags, session.cursor()), ([], [], 0))

    def test_rows_are_stamped_when_their_frame_ends(self):
        session = self.session()
        cs = bench.cs
        frames = event(cs.EV_KEY, 30, 1) + event(cs.EV_KEY, 31, 1) + event(cs.EV_SYN, 0, 0)
        asked = self.read(
            session, [frames[:5], frames[5:], event(cs.EV_KEY, 30, 0), event(cs.EV_SYN, 0, 0)]
        )
        self.assertEqual(asked, [(41, 4096)] * 5)
        self.assertEqual(session.stamped, [(102.0, "K 30 1"), (102.0, "K 31 1"), (104.0, "K 30 0")])
        self.assertEqual(session.cursor(), 3)
        self.assertEqual(session.rows_after(1), [(102.0, "K 31 1"), (104.0, "K 30 0")])
        self.assertIsNot(session.rows_after(0), session.stamped)
        self.assertEqual(session.sent, [])

    def test_the_desktop_receives_the_rows_once_it_listens(self):
        session = self.session(writer=object())
        cs = bench.cs
        self.read(session, [event(cs.EV_KEY, 30, 1) + event(cs.EV_SYN, 0, 0)])
        self.assertEqual(session.sent, ["K 30 1"])

    def test_only_a_report_sync_ends_a_frame(self):
        session = self.session()
        cs = bench.cs
        other = event(cs.EV_SYN, 3, 0) + event(cs.EV_REL, 0, 5)
        self.read(session, [event(cs.EV_KEY, 30, 1) + other])
        self.assertEqual(session.stamped, [])

    def test_only_keys_become_rows(self):
        session = self.session()
        cs = bench.cs
        frame = event(cs.EV_REL, 0, 5) + event(cs.EV_SYN, 3, 0) + event(cs.EV_KEY, 30, 1)
        self.read(session, [frame + event(cs.EV_SYN, 0, 0)])
        self.assertEqual([row for _, row in session.stamped], ["K 30 1"])

    def test_a_frame_is_not_repeated_by_the_next_one(self):
        session = self.session()
        cs = bench.cs
        sync = event(cs.EV_SYN, 0, 0)
        self.read(session, [event(cs.EV_KEY, 30, 1) + sync + sync])
        self.assertEqual([row for _, row in session.stamped], ["K 30 1"])

    def test_a_key_is_written_to_the_bench_keyboard_and_timed_before(self):
        session = self.session()
        clock, written = Clock(), []
        session.key = lambda *args: (written.append(args), clock.sleep(5))
        with mock.patch.object(bench, "time", clock):
            self.assertEqual(session.press_at(30, 1), 100.0)
        self.assertEqual(written, [("Ergopti Bench Keyboard", 30, 1)])


class WaitTests(unittest.TestCase):
    def test_the_first_matching_row_after_the_cursor_answers(self):
        session = Rows([(1.0, "K 1 1"), (2.0, "K 2 1"), (3.0, "K 2 1")])
        with mock.patch.object(bench, "time", Clock()):
            self.assertEqual(bench.wait_row(session, 1, "K 2 1"), 2.0)
        self.assertEqual(session.asked, [1])

    def test_a_row_that_never_comes_is_given_up_after_two_seconds(self):
        clock = Clock()
        with mock.patch.object(bench, "time", clock):
            self.assertIsNone(bench.wait_row(Rows([(1.0, "K 1 1")]), 0, "K 2 1"))
        self.assertEqual(set(clock.trace), {("sleep", 0.0005)})
        self.assertAlmostEqual(clock.now, 102.0, delta=0.00051)

    def test_the_wait_can_be_shortened_and_stops_at_its_deadline(self):
        clock = Clock(start=0.0)
        with mock.patch.object(bench, "time", clock):
            self.assertIsNone(bench.wait_row(Rows(), 0, "K 2 1", timeout=0.0005))
        self.assertEqual(clock.trace, [("sleep", 0.0005)])
        clock = Clock()
        with mock.patch.object(bench, "time", clock):
            self.assertIsNone(bench.wait_row(Rows(), 0, "K 2 1", timeout=0))
        self.assertEqual(clock.trace, [])

    def test_output_that_went_quiet_returns_the_last_row(self):
        session = Rows([(0.0, "old"), (99.0, "a"), (99.75, "b")])
        clock = Clock()
        with mock.patch.object(bench, "time", clock):
            self.assertEqual(bench.wait_quiet(session, 1), (99.75, ["a", "b"]))
        self.assertEqual(clock.trace, [])

    def test_output_is_waited_for_until_quiet_long_enough(self):
        clock = Clock()
        with mock.patch.object(bench, "time", clock):
            self.assertEqual(bench.wait_quiet(Rows([(100.0, "a")]), 0, quiet=0.018), (100.0, ["a"]))
        self.assertEqual(clock.trace, [("sleep", 0.005)] * 4)

    def test_the_default_quiet_is_a_quarter_second(self):
        clock = Clock()
        with mock.patch.object(bench, "time", clock):
            bench.wait_quiet(Rows([(100.0, "a")]), 0)
        self.assertAlmostEqual(clock.now, 100.25, delta=0.0051)

    def test_noisy_output_is_given_up_after_three_seconds(self):
        clock = Clock()
        with mock.patch.object(bench, "time", clock):
            answer = bench.wait_quiet(Rows([(100.0, "a"), (150.0, "b"), (200.0, "c")]), 0)
        self.assertEqual(answer, (200.0, ["a", "b", "c"]))
        self.assertAlmostEqual(clock.now, 103.0, delta=0.0051)

    def test_no_row_at_all_answers_nothing(self):
        clock = Clock(start=0.0)
        with mock.patch.object(bench, "time", clock):
            self.assertEqual(bench.wait_quiet(Rows(), 0, timeout=0.005), (None, []))
        self.assertEqual(clock.trace, [("sleep", 0.005)])
        clock = Clock()
        with mock.patch.object(bench, "time", clock):
            self.assertEqual(bench.wait_quiet(Rows(), 0, timeout=0), (None, []))
        self.assertEqual(clock.trace, [])


BOOT = (
    "12:00 Boot summary: total=420ms (cpu 300ms) heap=5120KB load=35ms stages: "
    "hotstrings=120ms(cpu 100ms) menu rows_x-y/z=40ms(cpu 30ms)."
)


class LogTests(unittest.TestCase):
    def test_the_boot_summary_is_read_with_every_stage(self):
        self.assertEqual(
            bench.boot_summary("noise\n" + BOOT + "\n"),
            {
                "total": 420,
                "cpu": 300,
                "heap_kb": 5120,
                "stages": {
                    "hotstrings": 120,
                    "menu rows_x-y/z": 40,
                    "load (before boot timing)": 35,
                },
            },
        )

    def test_an_unknown_load_time_adds_no_stage(self):
        line = BOOT.replace("load=35ms", "load=unknown")
        self.assertEqual(
            bench.boot_summary(line)["stages"], {"hotstrings": 120, "menu rows_x-y/z": 40}
        )

    def test_a_log_without_a_summary_has_none(self):
        self.assertIsNone(bench.boot_summary("Daemon ready\n"))
        self.assertIsNone(bench.boot_summary(BOOT + " trailing"))

    def test_spans_add_up_over_interval_lines(self):
        log = "\n".join(
            [
                "[PerfCounters] Interval input.char=2/3.0/2.5ms tray.fill=1/4.0/4.0ms",
                "[Other] input.char=100/100.0/100.0ms",
                "[PerfCounters] Interval input.char=1/0.5/1.0ms idle.tick=0/0.0/0.0ms",
            ]
        )
        self.assertEqual(
            bench.daemon_spans(log),
            {
                "input.char": {"n": 3, "mean_ms": 1.167, "max_ms": 2.5},
                "tray.fill": {"n": 1, "mean_ms": 4.0, "max_ms": 4.0},
                "idle.tick": {"n": 0, "mean_ms": 0, "max_ms": 0.0},
            },
        )
        self.assertEqual(bench.daemon_spans("quiet"), {})

    def test_the_largest_peak_is_kept_whatever_the_order(self):
        log = "[PerfCounters] Interval a.b=1/1.0/1.0ms\n[PerfCounters] Interval a.b=1/9.0/9.0ms"
        self.assertEqual(bench.daemon_spans(log)["a.b"], {"n": 2, "mean_ms": 5.0, "max_ms": 9.0})

    def test_layout_resolves_count_only_before_ready(self):
        line = "Resolving the active keyboard layout\n"
        log = line + line + "Daemon ready\n" + line + "Daemon ready\n" + line
        self.assertEqual(bench.layout_resolves_before_ready(log), 2)


class RegistryTests(unittest.TestCase):
    def test_a_value_comes_from_the_shared_timing_registry(self):
        with tempfile.TemporaryDirectory() as folder:
            data = Path(folder, rel("ergoptia.shared", "core", "timing", "data"))
            data.mkdir(parents=True)
            (data / "constants.toml").write_text("[logger]\nhotpath_slow_ms = 77\n")
            with mock.patch.object(bench, "ROOT", Path(folder)):
                self.assertEqual(bench.registry_ms("logger", "hotpath_slow_ms"), 77)

    def test_the_checkout_holds_the_budgets(self):
        self.assertGreater(bench.registry_ms("budgets", "boot_total_ms"), 0)

    def test_the_median_of_a_missing_or_scalar_entry_is_none(self):
        self.assertEqual(bench.median_of({"a": {"median": 3}}, "a"), 3)
        self.assertIsNone(bench.median_of({"a": 3}, "a"))
        self.assertIsNone(bench.median_of({}, "a"))


def healthy_report():
    median = lambda value: {"median": value}  # noqa: E731
    return {
        "hotstring_editor_intact": True,
        "hotstring_editor_tail": " MATCH",
        "daemon_spans": {"input.latency": {}},
        "daemon_spans_tray": {"tray.fill": {}, "tray.build": {"n": 2}},
        "startup_spawn_to_ready_ms": median(11),
        "layout_resolves_per_boot": 1,
        "key_press_to_output_ms": median(12),
        "tap_hold_release_to_tap_ms": median(13),
        "hotstring_typing_per_char_ms": median(1.5),
        "tray_submenus": {
            "a": {"reopen": median(2)},
            "b": {"reopen": median(10)},
            "c": {"reopen": median(4)},
            "d": {"reopen": {"n": 0}},
        },
        "tray_root_reopen_ms": median(12),
        "full_catalogue": {
            "daemon_spans": {"input.char": {"mean_ms": 1.5}},
            "prose_expansions": 0,
            "trigger_to_first_character_ms": median(15),
            "pasted_expansion": {
                "next_key_held_ms": median(120),
                "words_typed": 10,
                "words_in_order": 10,
            },
            "idle": {"wakes_per_s": 60},
        },
    }


def registry(section, key):
    return {("logger", "hotpath_slow_ms"): 16, ("budgets", "boot_total_ms"): 500}[(section, key)]


EXPECTED_OUTPUT = """\
  ok   every expansion reached the GTK field intact (tail ' MATCH')
  ok   input.latency reported at exit (daemon_spans)
  ok   tray.fill reported at exit (daemon_spans_tray)
  ok   startup: spawn to ready (median): 11 ms (budget 500 ms, [budgets] boot_total_ms)
  ok   boot: layout resolves before ready: 1 (budget 1, the X11 source proves the first resolve)
  ok   key: press to output (median): 12 ms (budget 16 ms, [logger] hotpath_slow_ms)
  ok   tap-hold: release to tap (median): 13 ms (budget 16 ms, [logger] hotpath_slow_ms)
  ok   hotstring: typing per character (median): 1.5 ms (budget 1.5 ms, keymap reuse between XKB notifications)
  ok   tray: submenu re-open (median of submenus): 4 ms (budget 12 ms, GLib descriptors in the idle wait)
  ok   typing, every trigger on: character callback (mean): 1.5 ms (budget 1.5 ms, a key claims its own admission and waits for nothing)
  ok   typing, every trigger on: expansions of plain words: 0 (budget 0, the prose holds no shipped trigger)
  ok   expansion: last trigger key to first character (median): 15 ms (budget 15 ms, one round trip per confirmation of the field)
  ok   pasted expansion: next key held (median): 120 ms (budget 120 ms, the keyboard is released once the text is taken)
  ok   pasted expansion: words out of order: 0 (budget 0, a key pressed meanwhile lands after the pasted text)
  ok   idle daemon: wake-ups per second: 60 (budget 60, the quiet wait of the event loop)
  ok   tray start: menu builds: 2 (budget 2, the first build waits for the loop's first turn)
  ok   tray: root re-open (median): 12 ms (budget 12 ms, GLib descriptors in the idle wait)
"""


class BudgetTests(unittest.TestCase):
    def judge(self, report):
        out = io.StringIO()
        with mock.patch.object(bench, "registry_ms", registry), contextlib.redirect_stdout(out):
            held = bench.judge_budgets(report)
        return held, out.getvalue()

    def failed(self, text):
        return [line.split(":")[0][7:] for line in text.splitlines() if line.startswith("  FAIL")]

    def test_a_report_at_its_limits_passes_and_says_each_budget(self):
        self.assertEqual(self.judge(healthy_report()), (True, EXPECTED_OUTPUT))

    def test_a_value_above_its_budget_fails_the_run(self):
        report = healthy_report()
        report["key_press_to_output_ms"]["median"] = 16.01
        held, text = self.judge(report)
        self.assertFalse(held)
        self.assertIn(
            "  FAIL key: press to output (median): 16.01 ms (budget 16 ms, "
            "[logger] hotpath_slow_ms)\n",
            text,
        )
        self.assertEqual(text.count("FAIL"), 1)

    def test_an_expansion_that_reached_the_field_broken_fails(self):
        for intact in (False, None, "yes"):
            report = healthy_report()
            report["hotstring_editor_intact"] = intact
            held, text = self.judge(report)
            self.assertFalse(held, intact)
            self.assertIn("  FAIL every expansion reached the GTK field intact", text)

    def test_a_missing_exit_span_fails(self):
        for section, name in (
            ("daemon_spans", "input.latency"),
            ("daemon_spans_tray", "tray.fill"),
        ):
            report = healthy_report()
            del report[section][name]
            held, text = self.judge(report)
            self.assertFalse(held)
            self.assertIn(f"  FAIL {name} reported at exit ({section})\n", text)

    def test_an_empty_report_fails_every_budget(self):
        held, text = self.judge({})
        self.assertFalse(held)
        rows = [line for line in text.splitlines() if ": None" in line]
        self.assertEqual(len(rows), 14)
        self.assertTrue(all(line.startswith("  FAIL") for line in rows))

    def test_one_submenu_with_no_figure_is_left_out_of_the_median(self):
        report = healthy_report()
        report["tray_submenus"] = {"d": {"reopen": {"n": 0}}}
        held, text = self.judge(report)
        self.assertFalse(held)
        self.assertIn("tray: submenu re-open (median of submenus): None ms", text)

    def test_words_out_of_order_are_counted(self):
        report = healthy_report()
        report["full_catalogue"]["pasted_expansion"]["words_in_order"] = 7
        _, text = self.judge(report)
        self.assertIn("  FAIL pasted expansion: words out of order: 3 (budget 0,", text)
        del report["full_catalogue"]["pasted_expansion"]["words_typed"]
        report["full_catalogue"]["pasted_expansion"]["words_in_order"] = 0
        held, text = self.judge(report)
        self.assertTrue(held)
        self.assertIn("ok   pasted expansion: words out of order: 0 ", text)


if __name__ == "__main__":
    unittest.main()
