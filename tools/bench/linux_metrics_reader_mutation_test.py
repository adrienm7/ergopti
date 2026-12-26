#!/usr/bin/env python3
# tools/bench/linux_metrics_reader_mutation_test.py
"""Mutation-killing tests for linux-metrics-reader.py with luajit faked.

The script runs at import, so each case runs it with runpy and inspects the
synthetic database from inside the faked subprocess.
"""

from __future__ import annotations

import contextlib
import datetime
import io
import json
import resource
import runpy
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "dev/tests"))

from script_loading_mutation_test import BENCH, ROOT, rel  # noqa: E402

SCRIPT = BENCH / "linux-metrics-reader.py"
TABLES = [
    "ngram_chars",
    "ngram_bigrams",
    "ngram_trigrams",
    "ngram_quadgrams",
    "ngram_pentagrams",
    "ngram_hexagrams",
    "ngram_heptagrams",
    "ngram_words",
    "ngram_word_bigrams",
]


class Reached(Exception):
    """Raised by the fake to stop before the workload is built."""


class ReaderTests(unittest.TestCase):
    def run_script(self, options, clock=(10.0, 10.25)):
        seen = {}

        def fake(command, **kwargs):
            seen["command"], seen["kwargs"] = command, kwargs
            database = Path(command[3])
            seen["database_name"] = database.name
            seen["folder_name"] = database.parent.name
            seen["bytes"] = database.stat().st_size
            with contextlib.closing(sqlite3.connect(database)) as connection:
                seen["app_days"] = connection.execute(
                    "SELECT device_id,date,app,chars,time_ms FROM agg_app_day ORDER BY date,app"
                ).fetchall()
                seen["hours"] = connection.execute(
                    "SELECT device_id,date,app,hour,c FROM agg_app_day_hourly ORDER BY date,app,hour"
                ).fetchall()
                seen["ngrams"] = {
                    table: connection.execute(
                        f"SELECT device_id,date,app,token,c,td,cd,e FROM {table} ORDER BY date,app,token"
                    ).fetchall()
                    for table in TABLES
                }
            return subprocess.CompletedProcess(command, 0, '{"rows": 5}', "warn")

        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary) / "evidence.json"
            argv = [str(SCRIPT), *options, "--output", str(output)]
            with (
                mock.patch("sys.argv", argv),
                mock.patch("subprocess.run", fake),
                mock.patch("time.monotonic", side_effect=list(clock)),
                mock.patch("resource.getrusage") as usage,
            ):
                usage.return_value.ru_maxrss = 1234
                runpy.run_path(str(SCRIPT), run_name="__main__")
            usage.assert_called_once_with(resource.RUSAGE_CHILDREN)
            seen["text"] = output.read_text()
        return seen

    def refusal(self, options):
        err = io.StringIO()
        with (
            mock.patch("sys.argv", ["r", *options, "--output", "/nonexistent/x"]),
            mock.patch("sqlite3.connect", side_effect=Reached),
            contextlib.redirect_stderr(err),
        ):
            try:
                runpy.run_path(str(SCRIPT))
            except SystemExit as exit_:
                self.assertEqual(exit_.code, 2)
                return err.getvalue().strip().splitlines()[-1].split("error: ", 1)[1]
            except Reached:
                return None
        self.fail("the script neither refused nor reached its database")

    def test_the_synthetic_database_and_the_evidence(self) -> None:
        seen = self.run_script(["--days", "2", "--apps", "2", "--events", "4"])
        today = datetime.date.today()
        days = sorted((today - datetime.timedelta(days=i)).isoformat() for i in (0, 1))
        apps = ["synthetic.app.0", "synthetic.app.1"]
        self.assertEqual(
            seen["app_days"], [("synthetic", d, a, 28, 4000) for d in days for a in apps]
        )
        self.assertEqual(
            seen["hours"],
            [("synthetic", d, a, f"{h:02d}", 4) for d in days for a in apps for h in range(24)],
        )
        rows = [
            ("synthetic", d, a, f"synthetic{e}", 7, 700, 7, [0, 1, 2, 0][e])
            for d in days
            for a in apps
            for e in range(4)
        ]
        self.assertEqual(seen["ngrams"], {table: rows for table in TABLES})
        command = seen["command"]
        self.assertEqual(
            command[:3],
            ["luajit", str(ROOT / rel("tools", "bench", "linux-metrics-reader.lua")), str(ROOT)],
        )
        self.assertEqual(command[4:], ["2", "2", "4"])
        self.assertEqual(seen["database_name"], "synthetic.sqlite")
        # mkdtemp appends exactly eight random characters to the prefix.
        self.assertEqual(seen["folder_name"][:-8], "ergopti-linux-metrics-")
        self.assertEqual(
            seen["kwargs"], {"capture_output": True, "text": True, "timeout": 600, "check": True}
        )
        expected = {
            "rows": 5,
            "database_bytes": seen["bytes"],
            "workload": {
                "days": 2,
                "apps": 2,
                "events_per_app_day_type": 4,
                "ngram_rows": 2 * 2 * 4 * 9,
                "description": "queried synthetic aggregates and nine n-gram tables; not raw event replay",
            },
            "elapsed_ms": 250.0,
            "children_peak_rss_kib": 1234,
            "stderr": "warn",
            "sqlite_version": sqlite3.sqlite_version,
        }
        self.assertEqual(seen["text"], json.dumps(expected, indent=2) + "\n")

    def test_the_defaults_are_seven_days_three_apps_sixteen_events(self) -> None:
        seen = self.run_script([])
        self.assertEqual(seen["command"][4:], ["7", "3", "16"])

    def test_the_bounds_are_inclusive(self) -> None:
        message = "Require days 2–730, apps 1–64, events 1–512"
        for options in (
            ["--days", "1"],
            ["--days", "731"],
            ["--apps", "0"],
            ["--apps", "65"],
            ["--events", "0"],
            ["--events", "513"],
        ):
            self.assertEqual(self.refusal(options), message, options)
        for options in (
            ["--days", "2", "--apps", "1", "--events", "1"],
            ["--days", "730", "--apps", "1", "--events", "1"],
            ["--days", "2", "--apps", "64", "--events", "1"],
            ["--days", "2", "--apps", "1", "--events", "512"],
        ):
            self.assertIsNone(self.refusal(options), options)

    def test_the_row_bound_is_eight_million(self) -> None:
        # 8,000,000 / 9 is not whole: 125 x 64 x 111 x 9 = 7,992,000 passes,
        # one more event is 8,064,000.
        self.assertIsNone(self.refusal(["--days", "125", "--apps", "64", "--events", "111"]))
        self.assertEqual(
            self.refusal(["--days", "125", "--apps", "64", "--events", "112"]),
            "Workload exceeds eight million queried n-gram rows",
        )

    def test_the_output_is_required_and_events_are_described(self) -> None:
        with mock.patch("sys.argv", ["r"]), contextlib.redirect_stderr(io.StringIO()) as err:
            with self.assertRaises(SystemExit):
                runpy.run_path(str(SCRIPT))
        self.assertIn("--output", err.getvalue())
        with (
            mock.patch("sys.argv", ["r", "--help"]),
            contextlib.redirect_stdout(io.StringIO()) as out,
        ):
            with self.assertRaises(SystemExit):
                runpy.run_path(str(SCRIPT))
        self.assertIn(
            "Distinct synthetic n-grams per app/day/type --output", " ".join(out.getvalue().split())
        )


if __name__ == "__main__":
    unittest.main()
