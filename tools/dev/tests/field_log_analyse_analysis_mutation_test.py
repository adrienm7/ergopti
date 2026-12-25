#!/usr/bin/env python3
# tools/dev/tests/field_log_analyse_analysis_mutation_test.py
"""Accumulation, percentiles and performance rows of field-log-analyse.py."""

from __future__ import annotations

import unittest

from script_loading_mutation_test import DEV, load_script

SCRIPT = DEV / "field-report/field-log-analyse.py"
MODULE = load_script(SCRIPT, "field_log_analyse_analysis_m")


def line(clock, body, level="INFO", module="m"):
    return f"2026-01-02 {clock} [{level}] [{module}] {body}"


def read(*lines):
    analysis = MODULE.Analysis()
    for item in lines:
        analysis.add(item)
    return analysis


def stamp(clock):
    return f"2026-01-02 {clock}"


class HelperTests(unittest.TestCase):
    def test_percentile_is_nearest_rank(self) -> None:
        values = [1, 2, 3, 4]
        self.assertEqual(MODULE.percentile(values, 0.5), 2)
        self.assertEqual(MODULE.percentile(values, 0.95), 4)
        self.assertEqual(MODULE.percentile(values, 0.0), 1)
        self.assertIsNone(MODULE.percentile([], 0.5))

    def test_clip(self) -> None:
        self.assertEqual(MODULE.EXAMPLE_CHARS, 300)
        self.assertEqual(MODULE.clip("a" * 300), "a" * 300)
        self.assertEqual(MODULE.clip("a" * 301), "a" * 299 + "\u2026")

    def test_seconds_between(self) -> None:
        self.assertEqual(MODULE.seconds_between(stamp("01:02:03"), stamp("02:03:04:500")), 3661.5)
        self.assertIsNone(MODULE.seconds_between(stamp("00:00:00"), "2026-01-03 00:00:01"))
        self.assertIsNone(MODULE.seconds_between("x", stamp("00:00:00")))
        self.assertIsNone(MODULE.seconds_between(stamp("00:00:00"), "x"))

    def test_families(self) -> None:
        cases = {
            "boot.total": "boot",
            "reload.total": "reload",
            "menu.rebuild": "menu",
            "hotpath:menu.x": "menu",
            "main_thread.hold": "main_thread",
            "llm.ttft": "llm",
            "preferences.save": "storage",
            "keystats.ingest": "storage",
            "healthcheck.sync": "storage",
            "input.late_key_event": "input",
            "hotpath:x.Hotstring": "hotstrings",
            "latency:hse.run": "hotstrings",
            "latency:OnChar": "hotstrings",
            "latency:a.tooltip": "tooltip",
            "latency:preview": "tooltip",
            "hotpath:llm.x": "tooltip",
            "latency:prefix.y": "tooltip",
            "hotpath:other": "hotpath",
            "latency:other": "hotpath",
            "phase:a.b": "phase",
            "counter:a.b": "phase",
            "zzz": "other",
        }
        for metric, family in cases.items():
            self.assertEqual(MODULE.family_of(metric), family, metric)


class AccumulationTests(unittest.TestCase):
    def test_counts_span_and_levels(self) -> None:
        analysis = read(
            "===== 2026-01-02 00:00:00 v App session opened =====",
            line("00:00:05", "b"),
            "  continuation",
            "",
            line("00:00:01", "a", "DEBUG"),
        )
        self.assertEqual(
            (analysis.lines, analysis.records, analysis.continuations, analysis.banners),
            (5, 2, 1, 1),
        )
        self.assertEqual((analysis.first, analysis.last), (stamp("00:00:01"), stamp("00:00:05")))
        self.assertEqual(analysis.levels, {"INFO": 1, "DEBUG": 1})
        self.assertEqual(analysis.lifecycle["start"]["count"], 1)

    def test_groups(self) -> None:
        analysis = read(
            line("00:00:05", "bad 1", "ERROR"),
            line("00:00:01", "bad 2", "CRITICAL"),
            line("00:00:09", "bad 3", "FATAL"),
            line("00:00:02", "odd", "WARN"),
            line("00:00:03", "odd", "WARNING"),
            line("00:00:04", "odd", "WARNING", "n"),
            line("00:00:06", "fine"),
        )
        self.assertEqual(
            analysis.groups["ERROR|m|bad <*>"],
            {
                "key": "ERROR|m|bad <*>",
                "level": "ERROR",
                "module": "m",
                "template": "bad <*>",
                "count": 3,
                "first": stamp("00:00:01"),
                "last": stamp("00:00:09"),
                "example": line("00:00:05", "bad 1", "ERROR"),
            },
        )
        self.assertEqual(
            {k: (g["count"], g["level"]) for k, g in analysis.groups.items()},
            {
                "ERROR|m|bad <*>": (3, "ERROR"),
                "WARNING|m|odd": (2, "WARNING"),
                "WARNING|n|odd": (1, "WARNING"),
            },
        )

    def test_repeats_and_suppressions_count(self) -> None:
        repeat = (
            '\u2191 "bad %d" repeated 4 more times between 2026-01-02 00:00:00 and '
            "2026-01-02 00:10:00"
        )
        analysis = read(
            line("00:00:05", "bad 1", "ERROR"),
            line("00:00:06", repeat + ".", "ERROR"),
            line("00:00:07", "\u2191 2 identical lines suppressed", "ERROR"),
            line("00:00:08", "\u2191 1 identical line suppressed", "ERROR"),
        )
        group = analysis.groups["ERROR|m|bad <*>"]
        self.assertEqual(group["count"], 8)
        self.assertEqual((group["first"], group["last"]), (stamp("00:00:00"), stamp("00:10:00")))
        self.assertEqual(analysis.perf_groups, set())
        self.assertEqual(analysis.samples, {})

    def test_a_repeat_of_a_measure_marks_its_group(self) -> None:
        def repeated(level, sample):
            return line(
                "00:00:06",
                f'\u2191 "Slow preferences save %d ms" repeated 1 more time between a b and c d'
                f" (last: {sample}).",
                level,
            )

        analysis = read(repeated("WARNING", "Slow preferences save 9 ms"))
        self.assertEqual(analysis.perf_groups, {"WARNING|m|Slow preferences save <*> ms"})
        self.assertEqual(read(repeated("WARNING", "nothing")).perf_groups, set())
        self.assertEqual(read(repeated("INFO", "Slow preferences save 9 ms")).perf_groups, set())
        # An unrepeated line after an info one is not a suppression of a group.
        analysis = read(
            line("00:00:01", "x"), line("00:00:02", "\u2191 3 identical lines suppressed")
        )
        self.assertEqual((analysis.groups, analysis.records), ({}, 2))

    def test_measures_and_perf_groups(self) -> None:
        analysis = read(
            line("00:00:01", "Slow preferences save 9 ms", "WARNING"),
            line("00:00:02", "Slow preferences save 7 ms"),
            line("00:00:03", "Over budget: a.b took 5 ms (budget 1 ms).", "WARNING"),
        )
        self.assertEqual(
            analysis.samples["preferences.save"],
            [
                {"value": 9.0, "time": stamp("00:00:01"), "budget": None, "context": ""},
                {"value": 7.0, "time": stamp("00:00:02"), "budget": None, "context": ""},
            ],
        )
        self.assertEqual(
            analysis.perf_groups,
            {
                "WARNING|m|Slow preferences save <*> ms",
                "WARNING|m|Over budget: a.b took <*> ms (budget <*> ms).",
            },
        )

    def test_distributions_and_counters(self) -> None:
        latency = "Latency 'k': count={}, mean={} ms, min=0 ms, max={} ms, slow={}"
        phase = "Phase summary [f] over 60 s: a n=1 mean=2 max=3 total=2 | #c={}."
        analysis = read(
            line("00:00:01", latency.format(2, 3.0, 9, 1)),
            line("00:00:02", latency.format(1, 6.0, 9, 2)),
            line("00:00:03", latency.format(1, 1.0, 4, 0)),
            line("00:00:04", phase.format(2)),
            line("00:00:05", phase.format(5)),
        )
        self.assertEqual(
            analysis.distributions["latency:k"],
            {"n": 4, "total": 13.0, "max": 9.0, "slow": 3, "worst_time": stamp("00:00:02")},
        )
        self.assertEqual(analysis.distributions["phase:f.a"]["slow"], None)
        self.assertEqual(analysis.counters, {"counter:f.c": 7})

    def test_lifecycle_checks_and_events(self) -> None:
        lines = [line(f"00:00:{i:02d}", "Reloading " + "x" * 400) for i in range(12)]
        analysis = read(*lines, line("00:00:30", "Boot timing started. check=a verdict=fail"))
        reload_ = analysis.lifecycle["reload"]
        self.assertEqual(
            (reload_["count"], reload_["first"], reload_["last"], len(reload_["events"])),
            (12, stamp("00:00:00"), stamp("00:00:11"), 10),
        )
        self.assertEqual(reload_["events"][0]["line"], MODULE.clip(lines[0]))
        self.assertEqual(reload_["events"][0]["time"], stamp("00:00:00"))
        self.assertEqual(
            analysis.checks,
            [{"id": "a", "verdict": "fail", "time": stamp("00:00:30"), "source": "log"}],
        )
        self.assertEqual(
            read(line("00:00:00", "Boot timing started.")).lifecycle.keys(), {"boot_timing"}
        )

    def test_reload_durations(self) -> None:
        analysis = read(
            line("00:00:01", "Reloading a"),
            line("00:00:02", "Reloading b"),
            line("00:00:04", "Boot complete in 5 ms."),
            line("00:00:05", "Boot complete in 5 ms."),
            line("00:00:10", "Exit requested: reason=Reload"),
            line("00:00:11", "Exit requested: reason=Single"),
            line("00:00:13", "Keys served again 2 ms after the reload's launch"),
            line("00:00:14", "Keys served again 2 ms after the reload's launch"),
        )
        self.assertEqual(
            analysis.samples["reload.request_to_boot"],
            [{"value": 3000.0, "time": stamp("00:00:01"), "budget": None, "context": ""}],
        )
        self.assertEqual(
            [(s["value"], s["time"]) for s in analysis.samples["reload.keys_unserved"]],
            [(2000.0, stamp("00:00:11"))],
        )
        other_day = read(
            line("00:00:01", "Reloading"), "2026-01-03 00:00:02 [INFO] [m] Boot complete in 5 ms."
        )
        self.assertNotIn("reload.request_to_boot", other_day.samples)


def budget(value, inclusive=False):
    return (float(value), "src", inclusive)


class PerformanceTests(unittest.TestCase):
    def samples(self, values, stated=None):
        return [
            {"value": float(v), "time": f"t{v}", "budget": stated, "context": f"c{v}"}
            for v in values
        ]

    def test_an_occurrence_row(self) -> None:
        analysis = MODULE.Analysis()
        analysis.samples["m.a"] = self.samples([5, 1, 6, 2, 3, 4])
        row = analysis.performance({"m.a": budget(5)}, {})[0]
        self.assertEqual(
            {k: row[k] for k in ("metric", "kind", "count", "p50", "p95", "max", "mean", "over")},
            {
                "metric": "m.a",
                "kind": "occurrences",
                "count": 6,
                "p50": 3.0,
                "p95": 6.0,
                "max": 6.0,
                "mean": 3.5,
                "over": 1,
            },
        )
        self.assertEqual(
            row["worst"],
            [{"value": float(v), "time": f"t{v}", "context": f"c{v}"} for v in (6, 5, 4, 3, 2)],
        )
        self.assertEqual(row["budget"], {"value": 5.0, "source": "src", "inclusive": False})
        self.assertEqual(row["verdict"], "over")
        inclusive = analysis.performance({"m.a": budget(5, True)}, {})[0]
        self.assertEqual(inclusive["over"], 2)
        within = analysis.performance({"m.a": budget(6)}, {})[0]
        self.assertEqual((within["verdict"], within["over"]), ("within", 0))
        free = analysis.performance({}, {})[0]
        self.assertEqual((free["verdict"], free["budget"], free["over"]), ("no_budget", None, 0))

    def test_budgets_stated_in_the_line(self) -> None:
        analysis = MODULE.Analysis()
        analysis.samples["m.a"] = self.samples([7], 8.0) + self.samples([7], 4.0)
        row = analysis.performance({}, {})[0]
        self.assertEqual(
            row["budget"],
            {"value": 4.0, "source": "stated in the log line", "inclusive": False},
        )
        self.assertEqual(row["over"], 1)

    def test_summary_rows_and_the_order(self) -> None:
        analysis = MODULE.Analysis()

        def entry(n, total, peak, slow):
            return {"n": n, "total": total, "max": peak, "slow": slow, "worst_time": "w"}

        analysis.distributions = {
            "latency:s": entry(2, 6.0, 9.0, 2),
            "latency:q": entry(2, 6.0, 9.0, 0),
            "phase:p.a": entry(0, 0.0, 1.0, None),
            "latency:big": entry(1, 30.0, 30.0, None),
            "latency:edge": entry(1, 5.0, 5.0, None),
        }
        analysis.samples["boot.total"] = self.samples([2])
        rows = analysis.performance({"hotpath:": budget(5), "boot.total": budget(1)}, {})
        self.assertEqual(
            [(r["metric"], r["verdict"], r["over"]) for r in rows],
            [
                ("boot.total", "over", 1),
                ("latency:big", "over", 1),
                ("latency:s", "over", 2),
                ("latency:q", "within", 0),
                ("latency:edge", "within", 0),
                ("phase:p.a", "no_budget", 0),
            ],
        )
        row = next(r for r in rows if r["metric"] == "latency:s")
        self.assertEqual(
            {k: row[k] for k in ("kind", "count", "p50", "p95", "max", "mean", "worst")},
            {
                "kind": "summaries",
                "count": 2,
                "p50": None,
                "p95": None,
                "max": 9.0,
                "mean": 3.0,
                "worst": [{"value": 9.0, "time": "w", "context": "window maximum"}],
            },
        )
        self.assertIsNone(rows[-1]["mean"])


if __name__ == "__main__":
    unittest.main()
