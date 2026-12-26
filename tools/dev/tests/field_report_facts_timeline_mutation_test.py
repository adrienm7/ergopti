#!/usr/bin/env python3
# tools/dev/tests/field_report_facts_timeline_mutation_test.py
"""env.json, the timeline and its text from field-report-facts.py, in UTC."""

from __future__ import annotations

import contextlib
import io
import json
import os
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, load_script, run_script

SCRIPT = DEV / "field-report/field-report-facts.py"
MODULE = load_script(SCRIPT, "field_report_facts_timeline_m")

# 2026-01-01T00:00:00Z
EPOCH = 1767225600.0
ZONE = mock.patch.dict(os.environ, {"TZ": "UTC"})


def setUpModule() -> None:
    ZONE.start()
    time.tzset()


def tearDownModule() -> None:
    ZONE.stop()
    time.tzset()


def stamp(offset):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(EPOCH + offset))


class Folder(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name) / "report-x"
        self.folder.mkdir()

    def write(self, name, text):
        path = self.folder / name
        path.parent.mkdir(exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path


class ResultTests(Folder):
    def test_iso_epoch(self) -> None:
        self.assertEqual(MODULE.iso_epoch("2026-01-01T00:00:00Z"), EPOCH)
        for text in (None, "", "yesterday", "2026-01-01T00:00:00X"):
            self.assertIsNone(MODULE.iso_epoch(text))
        with mock.patch.dict(os.environ, {"TZ": "Europe/Paris"}):
            time.tzset()
            try:
                self.assertEqual(MODULE.iso_epoch("2026-01-01T00:00:00Z"), EPOCH)
            finally:
                os.environ["TZ"] = "UTC"
                time.tzset()

    def test_results_of_every_attempt(self) -> None:
        self.write("field_run/02_b.json", '{"step": "b"}')
        self.write("field_run/01_a.json", '{"step": "a"}')
        self.write("field_run/03_c.json", "not json")
        self.write("field_run/04_d.json", '["step"]')
        self.write("field_run/05_e.json", '{"step": ""}')
        self.write("field_run/x_f.json", '{"step": "f"}')
        self.write("field_run_attempt_1/01_g.json", '{"step": "g"}')
        self.write("field_guided/01_h.json", '{"step": "h"}')
        self.write("field_run.txt", "x")
        self.assertEqual(
            MODULE.field_run_results(self.folder),
            [
                {"step": "a", "_attempt": "field_run"},
                {"step": "b", "_attempt": "field_run"},
                {"step": "g", "_attempt": "field_run_attempt_1"},
            ],
        )

    def test_build_env(self) -> None:
        facts = [
            ("env", {"os": "x"}, "a"),
            ("env", {"ram": "1"}, "a"),
            ("remapper", {"r": "1"}, "a"),
            ("permission", {"p": "1"}, "a"),
            ("device", {"d": "1"}, "a"),
            ("layout", {"l": "1"}, "a"),
            ("cpu", {"c": "1"}, "src"),
            ("instance", {"pid": "1", "started": "s", "t": str(EPOCH), "cpu_s": "0"}, "a"),
            ("instance", {"pid": "1", "started": "s", "t": str(EPOCH + 10), "cpu_s": "1"}, "a"),
        ]
        results = [
            {"step": "other", "started_at": stamp(0), "finished_at": stamp(10)},
            {
                "step": "idle_cost",
                "verdict": "pass",
                "started_at": stamp(2),
                "finished_at": stamp(8),
            },
            {"step": "field_idle_cost", "started_at": stamp(2)},
            {"step": "field_idle_cost", "finished_at": stamp(2)},
        ]
        env = MODULE.build_env(self.folder, "linux", facts, results)
        self.assertEqual(
            {k: env[k] for k in ("schema", "os", "report", "environment")},
            {
                "schema": 1,
                "os": "linux",
                "report": "report-x",
                "environment": {"os": "x", "ram": "1"},
            },
        )
        self.assertEqual(env["remappers"], [{"r": "1"}])
        self.assertEqual(env["permissions"], [{"p": "1"}])
        self.assertEqual(env["devices"], [{"d": "1"}])
        self.assertEqual(env["layouts"], [{"l": "1"}])
        self.assertEqual(env["cpu"], [{"c": "1", "source": "src"}])
        self.assertEqual(env["instances"]["max_drivers"], 0)
        idle = env["idle_window_cpu"]
        self.assertEqual(
            {k: idle[k] for k in ("step", "verdict", "started_at", "finished_at")},
            {
                "step": "idle_cost",
                "verdict": "pass",
                "started_at": stamp(2),
                "finished_at": stamp(8),
            },
        )
        self.assertEqual(idle["processes"][0]["percent"], 10.0)
        self.assertIsNone(MODULE.build_env(self.folder, "mac", [], [])["idle_window_cpu"])


class EventTests(Folder):
    def test_step_times(self) -> None:
        rows = [
            "name\tkind\tstart\tend\tstatus\tbudget",
            "a\t\t10\t12.5\tok\t0",
            "b\tphase\t10\t12\tok\t2",
            "c\tk\t10\t11.9999\t1\t2",
            "short\tk\t1\t2\tok",
            "d\tk\tx\t2\tok\t1",
            "e\tk\t1\tx\tok\t1",
            "f\tk\t1\t2\tok\tx",
        ]
        rows.append("g\tname\t1\t2\t\ufffd\t1")
        self.write("step_times.tsv", "\n".join(rows))
        path = self.folder / "step_times.tsv"
        path.write_bytes(path.read_bytes().replace("\ufffd".encode(), b"\xff"))
        self.write("0_main/step_times.tsv", "z\tk\t1\t2\tok\t1\n")
        events = MODULE.read_step_times(self.folder)

        def event(source, name, start, end, duration, status, budget, over):
            return dict(
                source=source,
                name=name,
                start=start,
                end=end,
                duration_s=duration,
                status=status,
                budget_s=budget,
                over=over,
            )

        self.assertEqual(
            events,
            [
                event("collector", "a", 10.0, 12.5, 2.5, "ok", None, False),
                event("phase", "b", 10.0, 12.0, 2.0, "ok", 2.0, True),
                event("k", "c", 10.0, 11.9999, 2.0, "1", 2.0, False),
                event("k", "f", 1.0, 2.0, 1.0, "ok", None, False),
                event("name", "g", 1.0, 2.0, 1.0, "\ufffd", 1.0, True),
            ],
        )
        (self.folder / "step_times.tsv").unlink()
        self.assertEqual([e["name"] for e in MODULE.read_step_times(self.folder)], ["z"])
        (self.folder / "0_main/step_times.tsv").unlink()
        self.assertEqual(MODULE.read_step_times(self.folder), [])

    def test_result_events(self) -> None:
        def run(attempt="field_run", **fields):
            return dict(step="s", _attempt=attempt, **fields)

        events = MODULE.result_events(
            [
                run(
                    started_at=stamp(0),
                    finished_at=stamp(10),
                    elapsed_ms=4000,
                    verdict="pass",
                    deadline_ms=4000,
                ),
                run(
                    "field_run_attempt_1", finished_at=stamp(10), elapsed_ms=2500, deadline_ms=2000
                ),
                run(started_at=stamp(5), elapsed_ms=1000, verdict="timeout"),
                run(started_at=stamp(0), finished_at=stamp(1), elapsed_ms=3000),
                run(elapsed_ms=1),
            ]
        )
        self.assertEqual(
            events[0],
            dict(
                source="field_run",
                name="s",
                start=EPOCH,
                end=EPOCH + 10,
                duration_s=4.0,
                status="pass",
                budget_s=4.0,
                over=False,
            ),
        )
        self.assertEqual(
            events[1],
            dict(
                source="field_run_attempt_1",
                name="s",
                start=EPOCH + 7.5,
                end=EPOCH + 10,
                duration_s=2.5,
                status="?",
                budget_s=2.0,
                over=True,
            ),
        )
        self.assertEqual(
            (events[2]["start"], events[2]["end"], events[2]["over"], events[2]["budget_s"]),
            (EPOCH + 5, EPOCH + 6, True, None),
        )
        self.assertEqual((events[3]["start"], events[3]["end"]), (EPOCH, EPOCH + 3))
        self.assertEqual(len(events), 4)
        unmeasured = MODULE.result_events([run(started_at=stamp(0))])[0]
        self.assertEqual((unmeasured["duration_s"], unmeasured["over"]), (0.0, False))

    def test_result_precision_and_a_short_deadline(self) -> None:
        event = MODULE.result_events(
            [
                {
                    "step": "s",
                    "_attempt": "a",
                    "started_at": stamp(0),
                    "elapsed_ms": 1.5,
                    "deadline_ms": 1,
                }
            ]
        )[0]
        self.assertEqual((event["duration_s"], event["over"]), (0.002, True))

    def test_every_timed_spelling_and_precision(self) -> None:
        bodies = [
            "Boot completed with 2 warnings",
            "Boot CPU: of process",
            "Main-thread hold of 1.5 ms",
            "[HotPath] segment fiX",
        ]
        path = self.folder / "a.log"
        path.write_bytes(
            b"".join(b"2026-01-01 00:00:00 [INFO] " + b.encode() + b"\r\n" for b in bodies)
            + b"2026-01-01 00:00:00 [INFO] Slow \xff\r\n"
        )
        events = MODULE.driver_events(self.folder, None, None)
        self.assertEqual(sorted(e["name"] for e in events), sorted([*bodies, "Slow \ufffd"]))
        self.assertEqual(events[0]["duration_s"], 0.002)

    def test_driver_lines(self) -> None:
        def line(clock, body, level="INFO"):
            return f"2026-01-01 {clock}:123 [{level}] {body}"

        self.write(
            "a.log",
            "\ufeff"
            + "\n".join(
                [
                    line("00:00:00", "Boot complete in 1500 ms."),
                    line("00:00:01", "not timed 9 ms"),
                    "Boot complete without a record",
                    "2026-13-01 00:00:00 [INFO] Slow thing",
                    line("00:01:59", "Over budget: x took 30 ms.", "WARNING"),
                    line("00:02:01", "Slow late"),
                ]
            ),
        )
        self.write("1_logs/b.log", line("00:00:00", "Slow " + "x" * 300) + "\n")
        events = MODULE.driver_events(self.folder, EPOCH + 60, EPOCH + 60)

        def event(offset, name, duration, status, over):
            return dict(
                source="driver",
                name=name,
                start=EPOCH + offset,
                end=EPOCH + offset,
                duration_s=duration,
                status=status,
                budget_s=None,
                over=over,
            )

        self.assertEqual(
            events,
            [
                event(0, "Boot complete in 1500 ms.", 1.5, "info", False),
                event(119, "Over budget: x took 30 ms.", 0.03, "warning", True),
                event(0, "Slow " + "x" * 195, 0.0, "info", False),
            ],
        )
        self.assertEqual(len(MODULE.driver_events(self.folder, None, None)), 4)
        self.assertEqual(
            [e["start"] - EPOCH for e in MODULE.driver_events(self.folder, EPOCH + 61, EPOCH + 61)],
            [119.0, 121.0],
        )

    def test_only_the_slowest_driver_lines_are_kept(self) -> None:
        lines = [f"2026-01-01 00:00:00 [INFO] Slow {i} ms" for i in range(1, 203)]
        self.write("a.log", "\n".join(lines))
        events = MODULE.driver_events(self.folder, None, None)
        self.assertEqual(len(events), 200)
        self.assertEqual((events[0]["name"], events[-1]["name"]), ("Slow 202 ms", "Slow 3 ms"))


class TimelineTests(Folder):
    def test_document_and_text(self) -> None:
        start = EPOCH
        self.write(
            "step_times.tsv",
            f"first\t\t{start}\t{start + 30}\tok\t20\n"
            f"second\tphase\t{start + 30}\t{start + 31.25}\tok\t0\n"
            f"third\tcollector\t{start + 31.25}\t{start + 31.5}\tok\t0\n",
        )
        results = [
            {
                "step": "r",
                "_attempt": "field_run",
                "started_at": stamp(40),
                "finished_at": stamp(42),
                "elapsed_ms": 2000,
                "verdict": "pass",
            }
        ]
        self.write("a.log", "2026-01-01 00:00:05 [WARNING] Over budget: y took 7000 ms.\n")
        document, text = MODULE.build_timeline(self.folder, results)
        self.assertEqual(document["schema"], 1)
        self.assertEqual(document["span"], {"start": start, "end": start + 42, "seconds": 42.0})
        self.assertEqual(
            [e["name"][:5] for e in document["events"]], ["first", "Over ", "secon", "third", "r"]
        )
        self.assertEqual(
            [e["name"] for e in document["slowest"]], ["first", "r", "second", "third"]
        )
        self.assertEqual([e["source"] for e in document["over_budget"]], ["collector", "driver"])
        self.assertEqual(document["collector_seconds"], 30.2)
        self.assertEqual(
            text,
            "# Timeline of field report report-x\n\n"
            "Run: 2026-01-01 00:00:00 to 2026-01-01 00:00:42 (42 s); collector steps 30 s in all.\n\n"
            "## Slowest steps\n\n"
            " 1.      30.0 s  [collector] first  (budget 20 s)  OVER BUDGET\n"
            " 2.       2.0 s  [field_run] r\n"
            " 3.       1.2 s  [phase] second\n"
            " 4.       0.2 s  [collector] third\n\n"
            "## Over budget\n\n"
            "- [collector] first: 30.0 s (budget 20 s)\n"
            "- [driver] Over budget: y took 7000 ms.: 7.0 s\n\n"
            "## Chronological\n\n"
            "2026-01-01 00:00:00     +0 s  [collector] first  30.0 s  ok  OVER BUDGET\n"
            "2026-01-01 00:00:05     +5 s  [driver] Over budget: y took 7000 ms.  7.0 s  warning"
            "  OVER BUDGET\n"
            "2026-01-01 00:00:30    +30 s  [phase] second  1.2 s  ok\n"
            "2026-01-01 00:00:31    +31 s  [collector] third  0.2 s  ok\n"
            "2026-01-01 00:00:40    +40 s  [field_run] r  2.0 s  pass\n",
        )

    def test_the_span_and_the_collector_total_keep_one_decimal(self) -> None:
        self.write("step_times.tsv", "a\t\t0\t2.25\tok\t0\n")
        document, _ = MODULE.build_timeline(self.folder, [])
        self.assertEqual((document["span"]["seconds"], document["collector_seconds"]), (2.2, 2.2))

    def test_an_empty_timeline(self) -> None:
        document, text = MODULE.build_timeline(self.folder, [])
        self.assertEqual(document["span"], {"start": None, "end": None, "seconds": None})
        self.assertEqual(
            text,
            "# Timeline of field report report-x\n\n\n## Slowest steps\n\nNo timed step.\n\n"
            "## Over budget\n\nNothing over its budget.\n\n## Chronological\n\n",
        )

    def test_driver_lines_without_a_step_have_no_offset(self) -> None:
        self.write("a.log", "2026-01-01 00:00:05 [INFO] Slow 1 ms\n")
        _, text = MODULE.build_timeline(self.folder, [])
        self.assertTrue(
            text.endswith("2026-01-01 00:00:05           [driver] Slow 1 ms  0.0 s  info\n")
        )

    def test_fifteen_slowest_and_the_order_of_equal_starts(self) -> None:
        rows = [f"n{i}\tz\t100\t{101 + i}\tok\t0" for i in range(16)]
        rows.append("other\ta\t100\t101\tok\t0")
        self.write("step_times.tsv", "\n".join(rows))
        document, text = MODULE.build_timeline(self.folder, [])
        self.assertEqual(len(document["slowest"]), 15)
        self.assertEqual(document["slowest"][0]["name"], "n15")
        self.assertEqual(document["events"][0]["name"], "other")
        self.assertIn("\n15.       2.0 s  [z] n1\n", text)


class BuildTests(Folder):
    def test_build_writes_the_three_files_in_lf(self) -> None:
        self.write(
            "sys.txt",
            "fact\tinstance\trole=driver\tpid=1\tname=é\tphase=a\tt=1\n"
            "fact\tremapper\tz=1\ta=2\nfact\tpermission\tn=1\nfact\tpermission\tn=2\n",
        )
        real_open, real_write = Path.open, Path.write_text

        def windows_open(path, mode="r", *args, **kwargs):
            if mode == "w" and kwargs.get("newline") is None:
                kwargs["newline"] = "\r\n"
            return real_open(path, mode, *args, **kwargs)

        def windows_write(path, data, encoding=None, errors=None, newline=None):
            return real_write(path, data, encoding, errors, "\r\n" if newline is None else newline)

        out = io.StringIO()
        with (
            mock.patch.object(Path, "open", windows_open),
            mock.patch.object(Path, "write_text", windows_write),
            contextlib.redirect_stdout(out),
        ):
            self.assertEqual(MODULE.build(self.folder, "win"), 0)
        for name in ("env.json", "timeline.json", "timeline.txt"):
            data = (self.folder / name).read_bytes()
            self.assertNotIn(b"\r", data)
            self.assertTrue(data.endswith(b"\n"))
        text = (self.folder / "env.json").read_text(encoding="utf-8")
        self.assertTrue(text.startswith('{\n "cpu": [],\n'), text)
        self.assertIn('"name": "é"', text)
        self.assertEqual(json.loads(text)["os"], "win")
        self.assertEqual(
            out.getvalue(),
            "[field-report] Facts: 1 driver instance(s) at most at once, 1 remapper fact(s),"
            " 2 permission fact(s), 0 timed step(s); see env.json and timeline.txt.\n",
        )

    def test_every_os_is_accepted_and_the_commands_are_described(self) -> None:
        for os_tag in ("linux", "win"):
            self.assertEqual(run_script(SCRIPT, "build", str(self.folder), "--os", os_tag)[0], 0)
        text = " ".join(run_script(SCRIPT, "-h")[1].split())
        self.assertIn("Field report facts, environment summary and timeline positional", text)
        self.assertIn("build write env.json, timeline.json and timeline.txt karabiner", text)
        self.assertIn("karabiner summarise a Karabiner-Elements configuration hid", text)
        self.assertIn("hid list the keyboards of an ioreg -a IOHIDDevice dump options:", text)

    def test_the_build_command(self) -> None:
        code, _, _ = run_script(SCRIPT, "build", str(self.folder), "--os", "mac")
        self.assertEqual(code, 0)
        self.assertEqual(json.loads((self.folder / "env.json").read_text())["os"], "mac")
        code, _, err = run_script(SCRIPT, "build", str(self.folder / "no"), "--os", "mac")
        self.assertEqual(
            (code, err), (2, f"field-report-facts: {self.folder / 'no'} is not a folder.\n")
        )
        for arguments in (["build", str(self.folder)], ["build", ".", "--os", "bsd"], []):
            code, _, err = run_script(SCRIPT, *arguments)
            self.assertEqual(code, 2)
            self.assertIn("error:", err)


if __name__ == "__main__":
    unittest.main()
