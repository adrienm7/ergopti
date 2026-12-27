# tools/compact_data_sql_mutation_test.py

"""What compacting one device keeps, writes, reports and cleans up.

No row may be lost, the compacted file must replay as intended and a run that
fails or is interrupted must leave the authoritative ledger as it was.
"""

import contextlib
import os
import shutil
import sqlite3
import time
import unittest
from pathlib import Path
from unittest.mock import patch

from compact_data_sql_mutation_support import (
    SCHEMA,
    TOOL,
    LedgerCase,
    batch,
    database,
    fill,
    rows,
    schema_tables,
)

# The tables the drivers write to a ledger. view_cache is a rebuildable cache.
NOT_EXPORTED = {"view_cache"}
FIXED_TIME = time.struct_time((2026, 1, 2, 3, 4, 5, 4, 2, 0))


class Clock:
    """A clock whose readings are chosen by the test."""

    def __init__(self):
        self.readings = iter([100.0, 101.5, 104.0])

    def time(self):
        return next(self.readings)

    def strftime(self, pattern):
        return time.strftime(pattern, FIXED_TIME)


class CompactCase(LedgerCase):
    def compact(self, path, succeeded=True):
        with patch.object(TOOL, "time", Clock()), self.console() as (out, err):
            self.assertEqual(succeeded, TOOL.compact_device(path, SCHEMA), out.text())
        return out, err


class PreservationTests(CompactCase):
    def test_every_row_of_every_ledger_table_survives(self):
        with contextlib.closing(database()) as source:
            tables = {k: v for k, v in schema_tables(source).items() if k not in NOT_EXPORTED}
            for name, declaration in tables.items():
                for number in (1, 2):
                    fill(source, name, declaration, number)
            source.commit()
            expected = {name: rows(source, name) for name in tables}
            # The schema already seeded some keys where the ledger is loaded.
            dumped = "\n".join(
                statement.replace("INSERT INTO", "INSERT OR REPLACE INTO", 1)
                for statement in source.iterdump()
                if statement.startswith("INSERT INTO")
            )
        path = self.ledger(f"BEGIN TRANSACTION;\n{dumped}\nCOMMIT;\n")
        self.compact(path)
        with contextlib.closing(database()) as result:
            result.executescript(path.read_bytes().decode("utf-8"))
            self.assertEqual(expected, {name: rows(result, name) for name in tables})

    def test_replaying_keeps_known_events_and_overrides_aggregates(self):
        path = self.ledger(
            "BEGIN;\nINSERT INTO meta (key,value) VALUES ('k','new');\n"
            "INSERT INTO ngram_chars (device_id,date,app,token,c) VALUES ('device','d','a','x',9);\n"
            "COMMIT;\n" + batch(1, "new")
        )
        self.compact(path)
        with contextlib.closing(database()) as conn:
            conn.executescript(batch(1, "old"))
            conn.executescript(
                "INSERT INTO meta (key,value) VALUES ('k','old');"
                "INSERT INTO ngram_chars (device_id,date,app,token,c) VALUES ('device','d','a','x',1);"
            )
            conn.executescript(path.read_text(encoding="utf-8"))
            values = [
                conn.execute(query).fetchone()[0]
                for query in (
                    "SELECT replacement FROM events_hotstring",
                    "SELECT value FROM meta WHERE key='k'",
                    "SELECT c FROM ngram_chars",
                )
            ]
        self.assertEqual(["old", "new", 9], values)


class ReportTests(CompactCase):
    def test_the_file_and_the_progress_report(self):
        text = batch(1) + "BEGIN;\nINSERT INTO meta (key,value) VALUES ('k','v');\nCOMMIT;\n"
        text += "BEGIN;\nINSERT INTO agg_app_day (device_id,date,app) VALUES ('device','d','a');\nCOMMIT;\n"
        # A comment brings the source to just above 1.05 MB.
        text += "--" + "x" * (1101110 - len(text) - 3) + "\n"
        path = self.ledger(text)
        out, err = self.compact(path)
        # The schema itself seeds four rows of meta.
        lines = path.read_text(encoding="utf-8").splitlines()
        self.assertEqual(
            [
                "-- ergopti metrics -- device device -- schema_version 1",
                "-- This file is APPEND-ONLY. Do not edit by hand.",
                "-- Compacted by compact_data_sql.py on 2026-01-02 03:04:05",
                "PRAGMA foreign_keys = OFF;",
                "",
                "BEGIN TRANSACTION;",
            ],
            lines[:6],
        )
        self.assertEqual("COMMIT;", lines[-1])
        self.assertEqual(
            [
                "\n[device]\n",
                "  Input:   1.1 MB\n",
                "  Phase 1/3: loading into SQLite...\n",
                "    1 batches loaded.\n",
                "  Phase 1/3: done in 1.5s\n",
                "  agg_app_day rows: 1\n",
                "  Phase 2/3: exporting compact SQL...\n",
                "    events_hotstring: 1 rows\n",
                "    agg_app_day: 1 rows\n",
                "    meta: 5 rows\n",
                "  Phase 2/3: 7 rows exported in 2.5s\n",
                "  Size:    1.1 MB -> 0.0 MB  (105.0x reduction)\n",
                "  Phase 3/3: replacing data.sql...\n",
                "  Done. Backup kept at data.sql.bak\n",
            ],
            out.flushed,
        )
        self.assertEqual("", out.pending)
        self.assertEqual("", err.getvalue())

    def test_the_size_of_the_compacted_file_is_reported_in_binary_megabytes(self):
        short = self.ledger(batch(1, "x"), "short")
        self.compact(short)
        # One ASCII character of replacement adds one byte to the export.
        padding = 1101110 - short.stat().st_size
        path = self.ledger(batch(1, "x" * (padding + 1)), "other")
        out, _ = self.compact(path)
        self.assertEqual(1101110, path.stat().st_size)
        self.assertIn("-> 1.1 MB  (1.0x reduction)\n", out.text())


class FailureTests(CompactCase):
    def test_a_failure_says_why_and_shows_where(self):
        path = self.ledger("NOT SQL;\n")
        out, err = self.compact(path, succeeded=False)
        self.assertEqual('  ERROR: near "NOT": syntax error\n', out.flushed[-1])
        self.assertIn("Traceback", err.getvalue())
        self.assertEqual("NOT SQL;\n", path.read_text(encoding="utf-8"))

    def test_a_work_database_that_cannot_be_removed_is_reported_at_once(self):
        path = self.ledger(batch(1))
        with patch.object(Path, "unlink", side_effect=PermissionError("held")):
            out, _ = self.compact(path, succeeded=False)
        self.assertIn("cannot remove disposable work database", out.flushed[-1])

    def test_a_stage_removed_by_someone_else_still_ends_as_a_failure(self):
        path = self.ledger(batch(1))
        source = path.read_bytes()

        def lose_stage(_source, _backup):
            path.with_suffix(".compact.tmp").unlink()
            raise OSError("disk full")

        with patch.object(shutil, "copy2", lose_stage):
            out, _ = self.compact(path, succeeded=False)
        self.assertEqual("  ERROR: disk full\n", out.flushed[-1])
        self.assertEqual(source, path.read_bytes())

    def test_an_interrupted_replacement_leaves_the_ledger_and_no_stage(self):
        path = self.ledger(batch(1))
        source = path.read_bytes()
        with patch.object(os, "replace", side_effect=OSError("interrupted")):
            self.compact(path, succeeded=False)
        self.assertEqual(source, path.read_bytes())
        self.assertEqual(
            ["data.sql", "data.sql.bak"], sorted(entry.name for entry in path.parent.iterdir())
        )

    def test_a_published_stage_name_belongs_to_the_next_writer(self):
        path = self.ledger(batch(1))
        replace = os.replace

        def publish_then_another_run_starts(source, target):
            replace(source, target)
            Path(source).write_text("another run", encoding="utf-8")

        with patch.object(os, "replace", publish_then_another_run_starts):
            self.compact(path)
        self.assertEqual("another run", path.with_suffix(".compact.tmp").read_text("utf-8"))

    def test_an_unrelated_file_named_data_is_not_touched(self):
        path = self.ledger(batch(1))
        other = path.parent / "data"
        other.write_text("mine", encoding="utf-8")
        self.compact(path)
        self.assertEqual("mine", other.read_text(encoding="utf-8"))


class DatabaseTests(CompactCase):
    def test_the_work_database_is_bounded_on_disk_and_closed_afterwards(self):
        path = self.ledger(batch(1))
        opened, settings = [], []
        connect, load = sqlite3.connect, TOOL.exec_large_file

        def remember(*args, **kwargs):
            opened.append(connect(*args, **kwargs))
            return opened[-1]

        def observe(conn, ledger):
            for name in ("temp_store", "cache_size"):
                settings.append(conn.execute(f"PRAGMA {name}").fetchone()[0])
            load(conn, ledger)

        spy = patch.object(sqlite3, "connect", remember)
        with spy, patch.object(TOOL, "exec_large_file", observe):
            self.compact(path)
        # Temporary tables on disk (1) and a 64 MB page cache.
        self.assertEqual([1, -65536], settings)
        with self.assertRaises(sqlite3.ProgrammingError):
            opened[0].execute("SELECT 1")
        self.assertEqual(
            ["data.sql", "data.sql.bak"], sorted(p.name for p in path.parent.iterdir())
        )


if __name__ == "__main__":
    unittest.main()
