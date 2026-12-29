#!/usr/bin/env python3
# tools/dev/field-report/field_log_analyse_edges_cases_test.py
"""LLM lines, explained lines, rows without names, long lists and the console."""

from __future__ import annotations

import contextlib
import io
import json
import runpy
import sys
import unittest
from unittest import mock

from field_log_analyse_cases_test import SCRIPT, RunCase, load_analyzer, repo_root

MODULE = load_analyzer()


def rec(clock, body, level="INFO", module="m"):
    return f"2026-01-02 {clock} [{level}] [{module}] {body}"


class ExplainTests(unittest.TestCase):
    def measure(self, body, module="m"):
        item = MODULE.explain(rec("00:00:00", body, module=module))
        return [(m["metric"], m["value"]) for m in item["measures"]]

    def test_llm_lines_name_their_backend(self) -> None:
        for body, module, expected in (
            ("[x] #1 PARSED -> 2 result(s) in 5 ms", "llm.api_mlx", "llm.parsed:mlx"),
            ("answer of the local server received in 5 ms", "llm.ollama", "llm.local:ollama"),
            (
                "LLM request: kind=remote provider=openai family=x outcome=ok in 5 ms.",
                "llm",
                "llm.remote:openai",
            ),
            (
                "LLM request: kind=local provider=ollama family=x outcome=ok in 5 ms.",
                "llm",
                "llm.local:ollama",
            ),
        ):
            self.assertEqual(self.measure(body, module), [(expected, 5.0)], body)

    def test_a_repeat_line_gives_its_template_and_count(self) -> None:
        body = (
            '\u2191 "Slow preferences save %d ms" repeated 3 more times between '
            "2026-01-02 00:00:00 and 2026-01-02 00:01:00."
        )
        item = MODULE.explain(rec("00:00:00:123", body))
        self.assertEqual((item["template"], item["repeat"]), ("Slow preferences save <*> ms", 3))
        self.assertEqual(item["time"], "2026-01-02 00:00:00:123")

    def test_a_line_gives_its_summaries_check_and_submenus(self) -> None:
        item = MODULE.explain(rec("00:00:00", "check=idle_cost verdict=fail"))
        self.assertEqual(item["field_check"], {"id": "idle_cost", "verdict": "fail"})
        self.assertEqual(item["summaries"], [])
        menu = MODULE.explain(rec("00:00:00", "Menu tree rebuilt in 9 ms. Slowest: a=1 ms."))
        self.assertEqual(menu["measures"][1]["metric"], "menu.submenu:a")
        self.assertIsInstance(menu["measures"][1]["pattern"], int)
        submenu = MODULE.measures(menu)[1]
        self.assertEqual(submenu["context"], "")


class GroupingTests(unittest.TestCase):
    def test_hexadecimal_identifiers_do_not_split_a_group(self) -> None:
        self.assertEqual(MODULE.template_of("window deadbeefcafe gone"), "window <*> gone")

    def test_a_karabiner_warning_is_not_a_lease_failure(self) -> None:
        line = rec("00:00:00", "Karabiner restarted", "WARNING", "karabiner")
        self.assertEqual(MODULE.explain(line)["lifecycle"], [])


class PreviousReportTests(RunCase):
    def test_a_folder_without_a_stamp_is_not_a_previous_report(self) -> None:
        for name in ("mac", "mac-20260102"):
            (self.out.parent / name).mkdir()
        (self.out.parent / "mac" / "analysis.json").write_text("{}", encoding="utf-8")
        self.assertIsNone(MODULE.previous_analysis(self.out.parent / "mac-20260102"))


class AnalysisEdgeTests(RunCase):
    def test_every_debug_record_is_counted(self) -> None:
        (self.out / "env.json").write_text("{}", encoding="utf-8")
        log = self.log("a.log", rec("00:00:00", "a", "DEBUG"), rec("00:00:01", "b", "DEBUG"))
        _console, markdown, document = self.analyse(log)
        self.assertEqual(document["machine"]["debug_records"], 2)
        self.assertNotIn("No DEBUG record", markdown)

    def test_a_slow_warning_is_ranked_once(self) -> None:
        log = self.log("a.log", rec("00:00:00", "Slow preferences save 9999 ms", "WARNING"))
        _console, _markdown, document = self.analyse(log)
        self.assertEqual([item["kind"] for item in document["top_fixes"]], ["slow"])
        self.assertEqual(document["errors"][0]["perf"], True)
        self.assertEqual(document["error_keys"], ["WARNING|m|Slow preferences save <*> ms"])

    def test_a_sub_millisecond_maximum_is_kept(self) -> None:
        body = "Latency 'x': count=1, mean=0.5 ms, min=0.5 ms, max=0.5 ms, slow=0"
        _console, _markdown, document = self.analyse(self.log("a.log", rec("00:00:00", body)))
        self.assertEqual(document["performance"][0]["max"], 0.5)

    def test_a_table_cell_holds_one_line(self) -> None:
        self.assertEqual(MODULE.cell("a\n|"), "a \\|")

    def test_rows_without_names_read_as_unknown(self) -> None:
        env = {
            "instances": {},
            "remappers": [{"running": "yes", "conflict": "no"}, {"running": "yes"}],
            "permissions": [{}],
            "cpu": [{"window": "idle"}],
        }
        (self.out / "env.json").write_text(json.dumps(env), encoding="utf-8")
        _console, markdown, _document = self.analyse()
        lines = markdown.split("\n")
        for line in (
            "Ergopti drivers at most at once: 0 (\u2014 phase); driver processes seen: 0; "
            "restarts: 0; sampler snapshots: 0.",
            "- ? (no conflict: )",
            "- ? (conflicts)",
            "- ?: ? (?)",
            "- ? (idle window): ? ms, ? %",
        ):
            self.assertIn(line, lines)

    def test_a_report_of_nothing_says_so_line_by_line(self) -> None:
        _console, markdown, _document = self.analyse()
        lines = markdown.split("\n")
        self.assertIn(
            "Logs: none (0 lines, 0 records, 0 continuation lines); span \u2014 to \u2014.", lines
        )
        self.assertIn("Previous report compared: none of this OS tag in this folder.", lines)
        self.assertIn(MODULE.NO_RECORD + "\n\n", markdown)
        self.assertNotIn("| Level |", markdown)
        self.assertNotIn("### Counters", markdown)

    def test_two_logs_are_listed_and_other_families_have_their_title(self) -> None:
        first = self.log("a.log", rec("00:00:00", "TTFT captured: 5 ms"))
        latency = "Latency 'x': count=1, mean=1 ms, min=1 ms, max=1 ms, slow=0"
        second = self.log("b.log", rec("00:00:01", latency))
        _console, markdown, _document = self.analyse(first, second)
        self.assertIn("Logs: a.log, b.log (2 lines", markdown)
        self.assertIn("### LLM requests", markdown.split("\n"))
        document = json.loads((self.out / "analysis.json").read_text(encoding="utf-8"))
        row = dict(document["performance"][0], metric="zzz", budget=None, worst=[])
        document["performance"] = [row]
        self.assertIn("### Other\n", MODULE.render(document))

    def test_worst_occurrences_stop_at_twelve_measures_of_three_samples(self) -> None:
        lines = []
        for index in range(13):
            for value in (1, 2, 3, 4):
                body = f"Slow m{index:02d}: {value} ms own, 9 ms total, parent p"
                lines.append(rec("00:00:00", body + " (0 similar since the last line)."))
        _console, markdown, _document = self.analyse(self.log("a.log", *lines))
        listed = [line for line in markdown.split("\n") if line.startswith("- hotpath:")]
        self.assertEqual(len(listed), 12)
        self.assertEqual(listed[0].count(" ms at "), 3)

    def test_a_worst_occurrence_names_its_context(self) -> None:
        body = "Main-thread hold of {} ms in an hs.timer.doAfter callback (refresh)"
        log = self.log("a.log", rec("00:00:00", body.format(300)), rec("00:00:01", body.format(9)))
        _console, markdown, _document = self.analyse(log)
        self.assertIn(
            "- main_thread.hold: 300 ms at 2026-01-02 00:00:00 (refresh), "
            "9 ms at 2026-01-02 00:00:01 (refresh)",
            markdown.split("\n"),
        )

    def test_the_written_json_is_sorted_readable_and_ends_with_a_newline(self) -> None:
        log = self.log("a.log", rec("00:00:00", "d\u00e9j\u00e0", "ERROR"))
        self.analyse(log)
        text = (self.out / "analysis.json").read_text(encoding="utf-8")
        self.assertIn("d\u00e9j\u00e0", text)
        self.assertTrue(text.endswith("}\n"))
        self.assertLess(text.index('"continuations"'), text.index('"counters"'))
        self.assertLess(text.index('"lines"'), text.index('"logs"'))
        self.assertTrue(text.startswith('{\n "'))
        keys = list(json.loads(text))
        self.assertEqual(keys, sorted(keys))


class ConsoleTests(RunCase):
    def test_long_findings_are_cut_and_errors_counted_apart(self) -> None:
        env = {"permissions": [{"name": "n" * 200, "state": "denied"}]}
        env["instances"] = {"overlapping_drivers": [{}, {}]}
        (self.out / "env.json").write_text(json.dumps(env), encoding="utf-8")
        log = self.log("a.log", rec("00:00:00", "boom", "ERROR"))
        console, _markdown, _document = self.analyse(log)
        lines = console.split("\n")
        self.assertIn(
            "[field-report] !! multiple_drivers: 2 Ergopti drivers ran at once (None phase): "
            "every key and expansion check of this run is suspect",
            lines,
        )
        self.assertIn("[field-report] !! permission: " + "n" * 160, lines)
        self.assertIn("[field-report]   fix first #2: " + "n" * 140 + " (permission x1)", lines)
        self.assertIn(
            "[field-report] Log analysis: 1 error group(s), 0 warning group(s), 0 measure(s) "
            "over budget; see analysis.md.",
            lines,
        )

    def test_a_windows_console_still_prints_the_marks(self) -> None:
        raw = io.BytesIO()
        stream = io.TextIOWrapper(raw, encoding="cp1252")
        argv = [str(SCRIPT), "--repo", str(repo_root()), "--out", str(self.out)]
        with mock.patch.object(sys, "argv", argv), contextlib.redirect_stdout(stream):
            with self.assertRaises(SystemExit) as raised:
                runpy.run_path(str(SCRIPT), run_name="__main__")
            stream.flush()
        self.assertEqual(raised.exception.code, 0)
        self.assertIn("\u2705 0 pass", raw.getvalue().decode("utf-8"))


class OptionTests(RunCase):
    def test_help_names_every_option(self) -> None:
        with mock.patch.dict("os.environ", {"COLUMNS": "300"}):
            code, out, _err = self.run_script("--help")
        self.assertEqual(code, 0)
        for text in (
            MODULE.__doc__.splitlines()[0],
            "the clone root (budget declarations)",
            "the report folder to write into",
            "print what each stdin line is read as, one JSON per line (the test vectors)",
            "print the pattern count, the lifecycle categories and the resolved budgets",
            "the scrubbed day logs, oldest first",
        ):
            self.assertIn(text, out)

    def test_the_clone_root_is_required(self) -> None:
        err = io.StringIO()
        with mock.patch.object(sys, "argv", [str(SCRIPT), "--describe"]):
            with contextlib.redirect_stderr(err), self.assertRaises(SystemExit) as raised:
                runpy.run_path(str(SCRIPT), run_name="__main__")
        self.assertEqual(raised.exception.code, 2)
        self.assertIn("--repo", err.getvalue())

    def test_describe_lists_the_budget_sources_and_succeeds(self) -> None:
        code, out, _err = self.run_script("--describe")
        sources = json.loads(out)["sources"]
        self.assertEqual(code, 0)
        self.assertIn(MODULE.IDLE_BUDGET[0], sources)
        self.assertIn(MODULE.WINDOWS_SEGMENT_BUDGETS[0], sources)
        self.assertEqual(out, json.dumps(json.loads(out), sort_keys=True) + "\n")

    def test_explain_prints_sorted_readable_lines_and_succeeds(self) -> None:
        line = rec("00:00:00", "nothing d\u00e9clar\u00e9 here")
        code, out, _err = self.run_script("--explain", stdin=(line + "\n").encode("utf-8"))
        self.assertEqual(code, 0)
        self.assertIn("d\u00e9clar\u00e9", out)

    def test_explain_reports_no_budget_for_an_undeclared_measure(self) -> None:
        line = rec("00:00:00", "Boot CPU: 5 ms of process CPU over 6 ms")
        code, out, _err = self.run_script("--explain", stdin=line.encode("utf-8"))
        self.assertEqual(code, 0)
        self.assertIsNone(json.loads(out)["measures"][0]["declared"])
        self.assertEqual(
            out, json.dumps(json.loads(out), ensure_ascii=False, sort_keys=True) + "\n"
        )


if __name__ == "__main__":
    unittest.main()
