#!/usr/bin/env python3
# tools/dev/tests/field_log_analyse_fixes_mutation_test.py
"""Budgets, ranking, machine findings and report lookup of field-log-analyse.py."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from script_loading_mutation_test import DEV, ROOT, load_script

SCRIPT = DEV / "field-report/field-log-analyse.py"
MODULE = load_script(SCRIPT, "field_log_analyse_fixes_m")


class Folder(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.dir = Path(temporary.name)

    def write(self, relative, text):
        path = self.dir / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path


class BudgetTests(Folder):
    def test_toml_keys(self) -> None:
        import re

        text = "[a]\nk = 1\n[b]\nother = 3\nk = 2.5\n[c]\nz = 1\n"
        self.assertEqual(re.search(MODULE.toml_key("b", "k"), text).group(1), "2.5")
        self.assertIsNone(re.search(MODULE.toml_key("c", "k"), text))

    def declare(self, skip=None, segments=True):
        """Writes one synthetic declaration per budget source; value = index."""
        sources = {}
        for index, (prefix, relative, pattern, _) in enumerate(MODULE.BUDGETS):
            if prefix == skip:
                continue
            if relative.endswith(".toml"):
                key = prefix
                sources.setdefault(relative, "")
            elif "COUNT_MS" in pattern:
                sources[relative] = f"  COUNT_MS = {index}\n"
            elif "SAVE" in pattern:
                sources[relative] = f"local SLOW_SAVE_REPORT_MS = {index}\n"
            else:
                sources[relative] = f"M.REPORT_THRESHOLD_MS = {index}\n"
        sources[MODULE.TIMINGS] = (
            "[budgets]\nboot_total_ms = 10\ndriver_reload_ms = 20\nmenu_rebuild_ms = 30\n"
            "llm_local_request_ms = 40\nllm_remote_request_ms = 50\nprediction_display_ms = 60\n"
            "[logger]\nhotpath_slow_ms = 70\n"
        )
        if segments:
            sources[MODULE.WINDOWS_SEGMENT_BUDGETS[0]] = (
                '_HOTPATH_SLOW_MS_BY_SEGMENT := Map(\n  "a.b", 5, "c", 2.5\n)\n'
            )
        for relative, text in sources.items():
            self.write(relative, "\ufeff" + text)

    def test_every_budget_is_read_from_its_source(self) -> None:
        self.declare()
        budgets, segments = MODULE.load_budgets(self.dir)
        self.assertEqual(
            {k: (v[0], v[2]) for k, v in budgets.items()},
            {
                "boot.total": (10.0, False),
                "reload.total": (20.0, False),
                "reload.request_to_boot": (20.0, False),
                "menu.rebuild": (30.0, False),
                "llm.local:": (40.0, False),
                "llm.remote:": (50.0, False),
                "llm.ttft": (60.0, False),
                "hotpath:": (70.0, False),
                "main_thread.hold": (8.0, True),
                "preferences.save": (9.0, True),
                "keystats.ingest": (10.0, True),
            },
        )
        self.assertEqual(budgets["boot.total"][1], MODULE.TIMINGS)
        source = MODULE.WINDOWS_SEGMENT_BUDGETS[0]
        self.assertEqual(segments, {"a.b": (5.0, source), "c": (2.5, source)})

    def test_the_repository_still_declares_them(self) -> None:
        budgets, segments = MODULE.load_budgets(ROOT)
        self.assertEqual(len(budgets), len(MODULE.BUDGETS))
        self.assertTrue(segments)
        percent, source = MODULE.load_idle_budget(ROOT)
        self.assertEqual((source, percent > 0), (MODULE.IDLE_BUDGET[0], True))

    def refusal(self, function):
        with self.assertRaises(SystemExit) as caught:
            function(self.dir)
        return str(caught.exception)

    def test_a_moved_declaration_stops_the_run(self) -> None:
        first = f"field-log-analyse: cannot read the budget declaration {MODULE.TIMINGS}: "
        self.assertTrue(self.refusal(MODULE.load_budgets).startswith(first))
        self.declare()
        self.write(MODULE.TIMINGS, "")
        self.assertEqual(
            self.refusal(MODULE.load_budgets),
            f"field-log-analyse: {MODULE.TIMINGS} no longer declares the boot.total budget.",
        )
        self.declare()
        segments = MODULE.WINDOWS_SEGMENT_BUDGETS[0]
        self.write(segments, "")
        self.assertEqual(
            self.refusal(MODULE.load_budgets),
            f"field-log-analyse: {segments} no longer declares its per-segment budgets.",
        )
        (self.dir / segments).unlink()
        self.assertTrue(
            self.refusal(MODULE.load_budgets).startswith(
                f"field-log-analyse: cannot read the budget declaration {segments}: "
            )
        )

    def test_the_idle_budget(self) -> None:
        relative = MODULE.IDLE_BUDGET[0]
        self.assertTrue(
            self.refusal(MODULE.load_idle_budget).startswith(
                f"field-log-analyse: cannot read the idle budget {relative}: "
            )
        )
        self.write(relative, "x")
        self.assertEqual(
            self.refusal(MODULE.load_idle_budget),
            f"field-log-analyse: {relative} no longer declares the idle CPU budget.",
        )
        self.write(relative, "\ufeffM.IDLE_CPU_PERCENT_MAX = 1.5\n")
        self.assertEqual(MODULE.load_idle_budget(self.dir), (1.5, relative))

    def test_budget_for(self) -> None:
        budgets = {
            "hotpath:": (7.0, "h", True),
            "llm.local:": (4.0, "l", False),
            "boot.total": (1.0, "b", False),
        }
        segments = {"a": (2.0, "s")}

        def of(metric, table=budgets):
            found = MODULE.budget_for(metric, table, segments)
            return found and (found["value"], found["source"], found["inclusive"])

        self.assertEqual(of("hotpath:a"), (2.0, "s", False))
        self.assertEqual(of("latency:a"), (2.0, "s", False))
        self.assertEqual(of("latency:z"), (7.0, "h", True))
        self.assertIsNone(of("latency:z", {}))
        self.assertEqual(of("llm.local:x"), (4.0, "l", False))
        self.assertEqual(of("boot.total"), (1.0, "b", False))
        self.assertIsNone(of("boot.totalx"))
        self.assertIsNone(of("other"))
        self.assertIsNone(of("hotpath:", {"boot.total": (1.0, "b", False)}))


class RankingTests(unittest.TestCase):
    def test_scores_and_order(self) -> None:
        groups = [
            {"level": "ERROR", "module": "m", "template": "e", "count": 3, "example": "ex"},
            {"level": "WARNING", "module": "m", "template": "w", "count": 4, "example": "wx"},
            {
                "level": "ERROR",
                "module": "m",
                "template": "p",
                "count": 9,
                "example": "",
                "perf": True,
            },
        ]
        performance = [
            {
                "verdict": "over",
                "over": 2,
                "metric": "a",
                "max": 12.0,
                "budget": {"value": 5.0},
                "worst": [{"time": "T"}],
            },
            {"verdict": "within"},
        ]
        lifecycle = {"crash": {"count": 2, "events": [{"line": "boom"}, {"line": "later"}]}}

        def item(score, kind, what, count, detail):
            return dict(score=score, kind=kind, what=what, count=count, detail=detail)

        self.assertEqual(
            MODULE.top_fixes(groups, performance, lifecycle),
            [
                item(20, "crash", "crash lines", 2, "boom"),
                item(15, "error", "[m] e", 3, "ex"),
                item(6, "slow", "a over its 5 ms budget", 2, "max 12 ms at T"),
                item(4, "warning", "[m] w", 4, "wx"),
            ],
        )
        many = [dict(groups[0], template=str(i), count=1) for i in range(11, 0, -1)]
        ranked = MODULE.top_fixes(many, [], {})
        self.assertEqual([r["what"] for r in ranked][:3], ["[m] 1", "[m] 10", "[m] 11"])
        self.assertEqual(len(ranked), 10)

    def test_numbers(self) -> None:
        cases = {
            None: "\u2014",
            100: "100",
            100.4: "100",
            99.5: "99.5",
            10.0: "10",
            1.25: "1.25",
            0: "0",
        }
        for value, text in cases.items():
            self.assertEqual(MODULE.fmt(value), text, value)

    def test_marks(self) -> None:
        for verdict, mark in (
            ("pass", "✅"),
            ("fail", "❌"),
            ("skip", "⏭️"),
            ("needs_typing", "⌨️"),
            ("x", "⚠️"),
        ):
            self.assertEqual(MODULE.verdict_mark(verdict), mark)
        self.assertEqual(
            MODULE.summary_line(
                {"pass": 1, "fail": 2, "skip": 3, "needs_typing": 4, "a": 5, "b": 1}
            ),
            "Check verdicts summary: ✅ 1 pass, ❌ 2 fail, ⏭️ 3 skip, ⌨️ 4 needs_typing, ⚠️ 6 other.",
        )
        self.assertIn(
            "✅ 0 pass, ❌ 0 fail, ⏭️ 0 skip, ⌨️ 0 needs_typing, ⚠️ 0 other", MODULE.summary_line({})
        )


class ReportLookupTests(Folder):
    def test_the_previous_report_of_the_same_tag(self) -> None:
        for name, document in (
            ("mac-1/analysis.json", '{"n": 1}'),
            ("mac-2/0_main/analysis.json", '{"n": 2}'),
            ("mac-2/analysis.json", '{"n": 20}'),
            ("mac-4/analysis.json", '{"n": 4}'),
            ("win-9/analysis.json", '{"n": 9}'),
        ):
            self.write(name, document)
        self.write("mac-2b/other", "")
        self.write("mac-2c", "a file")
        self.assertEqual(MODULE.previous_analysis(self.dir / "mac-3"), {"n": 2, "_folder": "mac-2"})
        self.assertIsNone(MODULE.previous_analysis(self.dir / "mac-1"))
        self.assertIsNone(MODULE.previous_analysis(self.dir / "absent" / "mac-3"))

    def test_checks(self) -> None:
        history = [
            {"id": "a", "verdict": "fail", "time": 1},
            {"id": "b", "verdict": "pass", "time": 2},
            {"id": "a", "verdict": "pass", "time": 3},
        ]
        self.assertEqual(
            MODULE.latest_checks(history),
            [
                {"runs": 2, "failures": 1, "id": "a", "verdict": "pass", "time": 3},
                {"runs": 1, "failures": 0, "id": "b", "verdict": "pass", "time": 2},
            ],
        )
        self.write("b.txt", "check=two verdict=skip\n x check=no verdict=pass\n")
        self.write("a.txt", "check=one verdict=fail trailing\n")
        (self.dir / "c.txt").write_bytes(b"\xff\ncheck=bad verdict=pass\n")
        self.write("d.log", "check=log verdict=pass\n")
        self.assertEqual(
            [(c["id"], c["verdict"], c["source"]) for c in MODULE.collector_checks(self.dir)],
            [("one", "fail", "a"), ("two", "skip", "b"), ("bad", "pass", "c")],
        )

    def test_read_json(self) -> None:
        self.assertEqual(MODULE.read_json(self.write("a.json", '{"é": 1}')), {"é": 1})
        self.assertIsNone(MODULE.read_json(self.write("b.json", "{")))
        self.assertIsNone(MODULE.read_json(self.dir / "absent"))


class MachineTests(unittest.TestCase):
    ENV = {
        "instances": {
            "overlapping_drivers": [
                {"name": "A", "pid": 1, "origin": "o", "version": "2", "path": "/p"},
                {},
            ],
            "max_drivers_at": {"phase": "end"},
            "driver_restarts": 2,
            "drivers_seen": [{"name": "B"}, {"name": "C"}],
        },
        "remappers": [
            {"running": "yes", "name": "R", "version": "3", "detail": "d"},
            {"running": "yes", "conflict": "no", "name": "S"},
            {"running": "no", "name": "T"},
            {"running": "yes"},
        ],
        "permissions": [
            {"name": "ax", "state": "denied", "subject": "app", "detail": "pd"},
            {"state": "held_by_other"},
            {"name": "ok", "state": "granted"},
        ],
        "cpu": [
            {"window": "idle", "name": "e", "percent": "3.5", "cpu_ms": "9", "window_ms": "100"},
            {"window": "idle", "name": "low", "percent": "1"},
            {"window": "busy", "percent": "90"},
            {"window": "idle", "percent": "x"},
            {"window": "idle"},
        ],
        "idle_window_cpu": {"processes": [{"percent": 2, "span_ms": 50}]},
    }
    TIMELINE = {
        "over_budget": [
            {"source": "driver"},
            {"source": "collector", "name": "n", "duration_s": 9, "budget_s": 5, "status": "ok"},
        ]
    }

    def test_every_finding(self) -> None:
        def item(score, kind, what, count, detail):
            return dict(score=score, kind=kind, what=what, count=count, detail=detail)

        self.assertEqual(
            MODULE.machine_findings(self.ENV, self.TIMELINE, (1.0, "decl")),
            [
                item(
                    1000,
                    "multiple_drivers",
                    "2 Ergopti drivers ran at once (end phase): every key"
                    " and expansion check of this run is suspect",
                    2,
                    "A pid 1 (o, 2) /p; ? pid ? (?)",
                ),
                item(
                    80,
                    "driver_restart",
                    "the driver process changed 2 time(s) during the collection",
                    2,
                    "B pid ? (?); C pid ? (?)",
                ),
                item(200, "foreign_remapper", "another remapper is active: R 3", 1, "d"),
                item(200, "foreign_remapper", "another remapper is active: ?", 1, ""),
                item(150, "permission", "ax is denied for app", 1, "pd"),
                item(150, "permission", "? is held_by_other for ?", 1, ""),
                item(
                    100,
                    "idle_cpu",
                    "e spent 3.5 % CPU while idle (idle window), over the 1 % budget",
                    1,
                    "9 ms of CPU over 100 ms; budget from decl",
                ),
                item(
                    100,
                    "idle_cpu",
                    "? spent 2.0 % CPU while idle (field_idle_cost window), over the 1 % budget",
                    1,
                    "? ms of CPU over 50 ms; budget from decl",
                ),
                item(3, "slow_step", "collector step n over its budget", 1, "9 s (budget 5 s), ok"),
            ],
        )
        self.assertEqual(MODULE.machine_findings(None, None, (1.0, "d")), [])
        self.assertEqual(MODULE.machine_findings({}, {}, (1.0, "d")), [])
        self.assertEqual(MODULE.machine_findings({"idle_window_cpu": None}, None, (1.0, "d")), [])
        at_budget = {"cpu": [{"window": "idle", "percent": "1"}]}
        self.assertEqual(MODULE.machine_findings(at_budget, None, (1.0, "d")), [])

    def test_the_summary(self) -> None:
        self.assertEqual(
            MODULE.machine_summary(None, None, (1.0, "d"), 4),
            {
                "present": False,
                "environment": {},
                "instances": {},
                "remappers": [],
                "permissions": [],
                "idle_cpu": [],
                "idle_window_cpu": None,
                "idle_budget": {"percent": 1.0, "source": "d"},
                "debug_records": 4,
                "slowest": [],
                "over_budget": [],
                "timeline_span": None,
            },
        )
        env = {
            "environment": {"a": 1},
            "instances": {"b": 2},
            "remappers": [3],
            "permissions": [4],
            "idle_window_cpu": {"s": 1},
            "cpu": [{"window": "idle"}, {"window": "x"}],
        }
        timeline = {"slowest": list(range(12)), "over_budget": [1], "span": {"s": 2}}
        result = MODULE.machine_summary(env, timeline, (1.0, "d"), 0)
        self.assertEqual(
            (
                result["present"],
                result["environment"],
                result["instances"],
                result["remappers"],
                result["permissions"],
                result["idle_cpu"],
                result["idle_window_cpu"],
            ),
            (True, {"a": 1}, {"b": 2}, [3], [4], [{"window": "idle"}], {"s": 1}),
        )
        self.assertEqual(
            (result["slowest"], result["over_budget"], result["timeline_span"]),
            (list(range(10)), [1], {"s": 2}),
        )


if __name__ == "__main__":
    unittest.main()
