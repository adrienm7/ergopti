#!/usr/bin/env python3
# tools/dev/field-report/field_log_analyse_reading_cases_test.py
"""Which lines of a day log count as what, and what a sparse report says."""

from __future__ import annotations

import unittest

from field_log_analyse_cases_test import RunCase, load_analyzer

MODULE = load_analyzer()


def rec(clock, body, level="INFO", module="m"):
    return f"2026-01-02 {clock} [{level}] [{module}] {body}"


def read(*lines):
    analysis = MODULE.Analysis()
    for item in lines:
        analysis.add(item)
    return analysis


def categories(body, level="INFO", module="m"):
    return MODULE.explain(rec("00:00:00", body, level, module))["lifecycle"]


class TemplateTests(unittest.TestCase):
    def test_quoted_values_keep_their_quotes_and_lose_their_text(self) -> None:
        for body, template in (
            ("open 'a' failed", "open '<*>' failed"),
            ('open "a b" failed', 'open "<*>" failed'),
            ("open \u2018a\u2019 failed", "open \u2018<*>\u2019 failed"),
            ("open \u00ab a \u00bb failed", "open \u00ab<*>\u00bb failed"),
        ):
            self.assertEqual(MODULE.template_of(body), template)


class LevelTests(unittest.TestCase):
    def test_a_permission_counts_from_warning_on(self) -> None:
        body = "Permission denied"
        for level in ("WARN", "WARNING", "ERROR", "CRITICAL", "FATAL"):
            self.assertEqual(categories(body, level), ["permission_refused"], level)
        for level in ("TRACE", "DEBUG", "INFO", "START", "DONE", "SUCCESS", "CONSOLE", "NOTICE"):
            self.assertEqual(categories(body, level), [], level)

    def test_a_crash_counts_from_error_on(self) -> None:
        for level in ("ERROR", "CRITICAL", "FATAL"):
            self.assertEqual(categories("uncaught", level), ["crash"], level)
        for level in ("WARN", "WARNING", "INFO"):
            self.assertEqual(categories("uncaught", level), [], level)


class LeaseTests(unittest.TestCase):
    def test_one_counted_failure_is_a_failure_and_none_is_not(self) -> None:
        self.assertEqual(
            categories("1 Karabiner lease failure(s)", "WARNING"), ["karabiner_lease_failure"]
        )
        self.assertEqual(categories("0 Karabiner lease failure(s)", "WARNING"), [])

    def test_another_lease_is_not_karabiners(self) -> None:
        self.assertEqual(categories("DHCP lease failed", "WARNING"), [])
        self.assertEqual(
            categories("lease failed", "WARNING", "karabiner"), ["karabiner_lease_failure"]
        )


class MeasureTests(unittest.TestCase):
    def test_a_hot_path_label_with_a_colon_finds_its_budget(self) -> None:
        budget = MODULE.budget_for("latency:a:b", {}, {"a:b": (4.0, "s")})
        self.assertEqual(budget, {"value": 4.0, "source": "s", "inclusive": False})

    def test_a_backend_is_the_last_part_of_the_module(self) -> None:
        self.assertEqual(MODULE.backend_of("core.llm.api_remote"), "remote")
        self.assertEqual(MODULE.backend_of("core.llm.ollama"), "ollama")
        self.assertEqual(MODULE.backend_of("mlx"), "mlx")

    def test_a_context_is_the_name_the_metric_does_not_carry(self) -> None:
        def measure(body):
            return MODULE.measures({"body": body, "module": "m"})[0]

        held = measure("Main-thread hold of 260 ms in an hs.timer.doAfter callback (refresh)")
        self.assertEqual(held["context"], "refresh")
        slow = measure("Slow x: 9 ms own, 9 ms total, parent p (0 similar since the last line).")
        self.assertEqual(slow["context"], "")

    def test_only_a_menu_rebuild_lists_submenus(self) -> None:
        found = MODULE.measures({"body": "Boot complete in 5 ms. Slowest: a=1 ms.", "module": "m"})
        self.assertEqual([item["metric"] for item in found], ["boot.total"])

    def test_a_phase_line_tolerates_padding(self) -> None:
        body = "Phase summary [f] over 6 s:   a n=1 mean=2 max=3 total=2  |  #c=1  ."
        self.assertEqual(
            [item["metric"] for item in MODULE.summaries({"body": body})],
            ["phase:f.a", "counter:f.c"],
        )


class StreamTests(unittest.TestCase):
    def test_a_log_may_open_on_a_suppression_or_a_served_line(self) -> None:
        analysis = read(
            rec("00:00:00", "\u2191 2 identical lines suppressed"),
            rec("00:00:01", "Keys served again 5 ms after the reload's launch"),
        )
        self.assertEqual((analysis.records, analysis.groups, analysis.samples), (2, {}, {}))

    def test_suppressed_lines_belong_to_the_line_before_them(self) -> None:
        analysis = read(
            rec("00:00:00", "a", "ERROR"),
            rec("00:00:01", "b", "ERROR"),
            rec("00:00:02", "\u2191 2 identical lines suppressed", "ERROR"),
            rec(
                "00:00:03",
                '\u2191 "a" repeated 1 more time between 2026-01-02 00:00:00 and 2026-01-02 00:00:01.',
                "ERROR",
            ),
            rec("00:00:04", "\u2191 5 identical lines suppressed", "ERROR"),
        )
        self.assertEqual(
            {key: group["count"] for key, group in analysis.groups.items()},
            {"ERROR|m|a": 7, "ERROR|m|b": 3},
        )

    def test_keys_unserved_last_from_the_exit_to_the_served_line(self) -> None:
        analysis = read(
            rec("00:00:00", "Exit requested: reason=Reload"),
            rec("00:00:01", "unrelated"),
            rec("00:00:03", "Keys served again 5 ms after the reload's launch"),
        )
        self.assertEqual(
            [item["value"] for item in analysis.samples["reload.keys_unserved"]], [3000.0]
        )

    def test_the_span_starts_at_the_earliest_line(self) -> None:
        analysis = read(rec("00:00:01", "a"), rec("00:00:05", "b"))
        self.assertEqual(analysis.first, "2026-01-02 00:00:01")


class OrderTests(unittest.TestCase):
    def test_over_budget_leads_then_within_then_undeclared(self) -> None:
        analysis = read(
            rec("00:00:00", "Slow ingest tick 300 ms"),
            rec("00:00:01", "Boot complete in 5 ms"),
            rec("00:00:02", "Menu tree rebuilt in 5 ms"),
            rec("00:00:03", "Boot CPU: 5 ms of process CPU over 6 ms"),
        )
        budgets = {
            "keystats.ingest": (200.0, "s", True),
            "menu.rebuild": (50.0, "s", False),
        }
        self.assertEqual(
            [(row["metric"], row["verdict"]) for row in analysis.performance(budgets, {})],
            [
                ("keystats.ingest", "over"),
                ("menu.rebuild", "within"),
                ("boot.total", "no_budget"),
                ("boot.cpu", "no_budget"),
            ],
        )

    def test_a_within_row_precedes_an_undeclared_one_of_an_earlier_family(self) -> None:
        analysis = read(
            rec("00:00:00", "Slow ingest tick 30 ms"), rec("00:00:01", "Boot complete in 5 ms")
        )
        rows = analysis.performance({"keystats.ingest": (200.0, "s", True)}, {})
        self.assertEqual([row["metric"] for row in rows], ["keystats.ingest", "boot.total"])


class SparseReportTests(RunCase):
    def test_a_report_of_boot_lines_alone(self) -> None:
        raw = (
            b"\xef\xbb\xbf2026-01-02 00:00:00 [INFO] [m] Boot timing started.\r\n"
            b"2026-01-02 00:00:01 [DEBUG] [m] bad byte \xff here\r\n"
            b"2026-01-02 00:00:02 [ERROR] [m] broke\r\n"
        )
        _console, markdown, document = self.analyse(self.log("a.log", raw=raw))
        lines = markdown.split("\n")
        self.assertEqual(document["lifecycle"]["start"]["count"], 1)
        self.assertNotIn("boot_timing", document["lifecycle"])
        self.assertEqual(document["errors"][0]["example"], "2026-01-02 00:00:02 [ERROR] [m] broke")
        self.assertEqual(document["machine"]["debug_records"], 1)
        self.assertIn(
            "No env.json in this report (a collector older than the machine facts).", lines
        )
        self.assertIn("No timeline.json in this report.", lines)
        self.assertIn("No check verdict in the logs or the collector's probes.", lines)
        self.assertNotIn("Ergopti drivers at most", markdown)
        self.assertIn(
            "1 error group(s), 0 warning group(s); 1 occurrence(s); no previous report, so none "
            "marked new since the previous report.",
            lines,
        )

    def test_an_empty_environment_writes_no_environment_line(self) -> None:
        (self.out / "env.json").write_text('{"permissions": []}', encoding="utf-8")
        _console, markdown, _document = self.analyse()
        self.assertIn("## Machine and instances\n\n\nErgopti drivers at most", markdown)
        for line in (
            "- none",
            "- none recorded",
            "- no measure",
            "No lifecycle event in the logs.",
        ):
            self.assertIn(line, markdown.split("\n"))

    def test_only_an_older_report_of_the_same_system_is_compared(self) -> None:
        for name in ("linux", "linuxbis-2026-01-01_000000", "mac-2026-01-01_000000"):
            other = self.root / name
            other.mkdir()
            (other / "analysis.json").write_text('{"error_keys": []}', encoding="utf-8")
        _console, _markdown, document = self.analyse()
        self.assertIsNone(document["previous"])


if __name__ == "__main__":
    unittest.main()
