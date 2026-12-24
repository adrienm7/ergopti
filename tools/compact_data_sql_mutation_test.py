# tools/compact_data_sql_mutation_test.py

"""
==============================================================================
MODULE: data.sql Compaction Mutation Tests
DESCRIPTION:
Complements the compaction regressions with the exact export, report,
refusals and cleanup that mutation testing found unguarded. Every ledger is
constructed in a temporary directory against the shipped schema.
==============================================================================
"""

from __future__ import annotations

import contextlib
import io
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import compact_data_sql as owner  # noqa: E402

SCHEMA = owner.shared("metrics", "data", "db", "schema.sql")
MB = 1024 * 1024


def quiet(function, *args):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        result = function(*args)
    return result, out.getvalue(), err.getvalue()


class Temporary(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="compact-mutation-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()


class Recorder:
    """A connection that records the scripts and statements it is given."""

    def __init__(self, conn, in_transaction=None):
        self.conn = conn
        self.scripts, self.statements = [], []
        self.forced = in_transaction
        self.closed = False

    def execute(self, sql, *args):
        self.statements.append(sql)
        return self.conn.execute(sql, *args)

    def executescript(self, sql):
        self.scripts.append(sql)
        return self.conn.executescript(sql)

    @property
    def in_transaction(self):
        return self.conn.in_transaction if self.forced is None else self.forced

    def close(self):
        self.closed = True
        self.conn.close()


class Schema(Temporary):
    def test_the_shared_schema_wins_over_the_relative_one(self):
        self.assertEqual(owner.find_schema(self.root), SCHEMA)

    def test_a_copied_tree_is_searched_three_levels_up_then_nothing(self):
        metrics = self.root / "a" / "b" / "metrics"
        relative = self.root / owner.SHARED_REL / "metrics" / "data" / "db" / "schema.sql"
        with patch.object(owner, "shared", lambda *parts: self.root / "absent"):
            self.assertIsNone(owner.find_schema(metrics))
            relative.parent.mkdir(parents=True)
            relative.write_text("", encoding="utf-8")
            self.assertEqual(owner.find_schema(metrics), relative)

    def test_exported_tables_exist_and_cover_the_persistent_schema(self):
        tables = set(
            re.findall(
                r"^CREATE TABLE IF NOT EXISTS (\w+)",
                SCHEMA.read_text(encoding="utf-8"),
                re.MULTILINE,
            )
        )
        exported = owner.EVENT_TABLES + owner.AGG_TABLES + owner.NGRAM_TABLES
        self.assertEqual(len(exported), len(set(exported)))
        self.assertEqual(set(exported) - tables, set())
        # view_cache is a rebuildable projection. The other four are a reported
        # data-loss defect: this guard allows the fix and refuses a new omission.
        unexported = {
            "view_cache",
            "events_av",
            "events_network",
            "events_clipboard",
            "events_roi",
        }
        self.assertEqual(tables - set(exported) - unexported, set())


class LexicalState(unittest.TestCase):
    def test_each_quote_and_comment_is_recovered_and_reopened(self):
        for state, opener, closer in (
            (1, "SELECT 'a", "b';"),
            (2, 'SELECT "a', 'b";'),
            (3, "SELECT `a", "b`;"),
            (4, "SELECT [a", "b];"),
            (5, "SELECT 1 /* a", "b */;"),
        ):
            with self.subTest(state=state):
                self.assertEqual(owner._sqlite_line_state(opener + "\n", 0), state)
                self.assertEqual(owner._sqlite_line_state("more\n", state), state)
                self.assertEqual(owner._sqlite_line_state(closer + "\n", state), 0)
        self.assertEqual(owner._sqlite_line_state("", 0), 0)

    def test_an_unterminated_trigger_is_outside_the_contract(self):
        with self.assertRaisesRegex(
            ValueError, r"^Ledger is outside the canonical SQL framing contract\.$"
        ):
            owner._sqlite_line_state("CREATE TRIGGER t AFTER INSERT ON x BEGIN SELECT 1;\n", 0)

    def test_commit_lines_are_offsets_only_outside_quotes(self):
        for commit in ("COMMIT;\n", " \tCOMMIT; \t\r\n", "COMMIT;"):
            text = "BEGIN;\n" + commit
            with self.subTest(commit=commit):
                self.assertEqual(owner._scan_commit_lines(text, 0), (0, len(text)))
        self.assertEqual(owner._scan_commit_lines("SELECT 'a\nCOMMIT;\n", 0), (1, 0))
        self.assertEqual(owner._scan_commit_lines("COMMIT; x\n", 0), (0, 0))
        self.assertEqual(owner._scan_commit_lines("-- tail", 0), (0, 0))
        self.assertEqual(owner._scan_commit_lines("';\nCOMMIT;\nSELECT 1;\n", 1), (0, 11))


class Loading(Temporary):
    def load(self, data, chunk=None, in_transaction=None):
        path = self.root / "data.sql"
        path.write_bytes(data)
        conn = Recorder(sqlite3.connect(":memory:"), in_transaction)
        self.addCleanup(conn.conn.close)
        with patch.object(owner, "CHUNK_CHARS", chunk or owner.CHUNK_CHARS):
            _result, out, _err = quiet(owner.exec_large_file, conn, path)
        return conn, out

    def test_the_chunk_is_two_mebibytes(self):
        self.assertEqual(owner.CHUNK_CHARS, 2 * MB)

    def test_each_batch_runs_as_soon_as_its_commit_is_complete(self):
        batches = [f"BEGIN;\nCREATE TABLE t{i}(x);\nCOMMIT;\n" for i in range(21)]
        for chunk in (1, 7, len(batches[0]), len(batches[0]) + 3):
            with self.subTest(chunk=chunk):
                conn, out = self.load("".join(batches).encode(), chunk)
                if chunk <= len(batches[0]):
                    self.assertEqual(conn.scripts, batches)
                else:
                    self.assertEqual("".join(conn.scripts), "".join(batches))
        conn, out = self.load("".join(batches).encode(), 1)
        self.assertEqual(
            out, "    ...10 batches flushed\n    ...20 batches flushed\n    21 batches loaded.\n"
        )

    def test_a_tail_runs_once_and_blank_tails_never(self):
        conn, out = self.load(b"BEGIN;\nCOMMIT;\n  \n\t\n", 4)
        self.assertEqual(conn.scripts, ["BEGIN;\nCOMMIT;\n"])
        self.assertEqual(out, "    1 batches loaded.\n")
        conn, out = self.load(b"\xef\xbb\xbfCREATE TABLE t(x);\r\n-- end")
        self.assertEqual(conn.scripts, ["CREATE TABLE t(x);\r\n-- end"])
        self.assertEqual(out, "    0 batches loaded.\n")

    def test_captured_line_endings_and_bad_bytes_are_not_rewritten(self):
        data = b"BEGIN;\r\nCREATE TABLE t(x);\r\nINSERT INTO t VALUES('a\r\nb');\r\nCOMMIT;\r\n"
        conn, _out = self.load(data, 5)
        self.assertEqual(conn.conn.execute("SELECT x FROM t").fetchall(), [("a\r\nb",)])
        with self.assertRaises(UnicodeDecodeError):
            self.load(b"-- \xff\n")

    def test_an_open_transaction_is_never_accepted(self):
        with self.assertRaisesRegex(
            sqlite3.DatabaseError, r"^Ledger ended inside an open transaction\.$"
        ):
            self.load(b"BEGIN;\nCREATE TABLE t(x);\n")
        with self.assertRaisesRegex(
            sqlite3.DatabaseError, r"^Ledger batch did not close its transaction\.$"
        ):
            self.load(b"BEGIN;\nCOMMIT;\n", in_transaction=True)


class Export(unittest.TestCase):
    def test_literals(self):
        for value, expected in (
            (None, "NULL"),
            (0, "0"),
            (-12, "-12"),
            (1.5, "1.5"),
            (True, "True"),
            ("", "''"),
            ("l'é''", "'l''é'''''"),
        ):
            self.assertEqual(owner.quote_val(value), expected)

    def dump(self, rows, replace=False, table="t"):
        conn = sqlite3.connect(":memory:")
        self.addCleanup(conn.close)
        conn.execute("CREATE TABLE t(a, b)")
        conn.executemany("INSERT INTO t VALUES (?, ?)", rows)
        writes = []

        class Handle:
            def write(self, text):
                writes.append(text)

        return owner.dump_table(conn, Handle(), table, replace), writes

    def test_missing_and_empty_tables_write_nothing(self):
        self.assertEqual(self.dump([], table="absent"), (0, []))
        self.assertEqual(self.dump([]), (0, []))

    def test_rows_are_inserts_of_the_requested_verb(self):
        for replace, verb in ((True, "INSERT OR REPLACE"), (False, "INSERT OR IGNORE")):
            self.assertEqual(
                self.dump([(1, "x"), (None, "y")], replace),
                (
                    2,
                    [
                        f"{verb} INTO t (a, b) VALUES (1, 'x');\n"
                        f"{verb} INTO t (a, b) VALUES (NULL, 'y');\n"
                    ],
                ),
            )

    def test_rows_are_flushed_in_batches_of_five_hundred(self):
        for count, sizes in ((500, [500]), (1001, [500, 500, 1])):
            written, writes = self.dump([(i, i) for i in range(count)])
            self.assertEqual(written, count)
            self.assertEqual([text.count("\n") for text in writes], sizes)
            self.assertTrue(all(text.endswith(";\n") for text in writes))


LEDGER = (
    "BEGIN TRANSACTION;\n"
    "INSERT OR REPLACE INTO meta (key, value) VALUES ('k', 'v');\n"
    "INSERT OR IGNORE INTO events_hotstring "
    "(device_id,id,ts,date,app,kind,trigger,replacement,h_type,net_saved_chars) VALUES "
    "('d',1,'2026-07-18 09:00:00.000','2026-07-18','a','fired','t','r',NULL,1);\n"
    "COMMIT;\n"
)


class Ledgers(Temporary):
    def device(self, name="dev-1", text=LEDGER):
        folder = self.root / "by_device" / name
        folder.mkdir(parents=True)
        (folder / "data.sql").write_bytes(text.encode("utf-8"))
        return folder / "data.sql"


class Device(Ledgers):
    def compact(self, sql, schema=SCHEMA):
        opened = []
        connect = sqlite3.connect

        def recording(path):
            conn = Recorder(connect(path))
            conn.path = path
            opened.append(conn)
            return conn

        clock = iter([100.0, 102.0, 105.0])
        with (
            patch.object(owner.sqlite3, "connect", recording),
            patch.object(owner.time, "time", lambda: next(clock)),
            patch.object(owner.time, "strftime", lambda form: f"<{form}>"),
        ):
            ok, out, err = quiet(owner.compact_device, sql, schema)
        return ok, out, err, opened

    def test_the_compact_ledger_report_backup_and_cleanup(self):
        padding = "-- " + "x" * 1020 + "\n"
        original = padding * 3 * 1024 + LEDGER
        sql = self.device(text=original)
        stale = sql.parent / "_compact_work.db"
        stale.write_bytes(b"not a database")
        ok, out, err, opened = self.compact(sql)
        self.assertIs(ok, True, out + err)
        compacted = sql.read_bytes().decode("utf-8")
        head = (
            "-- ergopti metrics -- device dev-1 -- schema_version 1\n"
            "-- This file is APPEND-ONLY. Do not edit by hand.\n"
            "-- Compacted by compact_data_sql.py on <%Y-%m-%d %H:%M:%S>\n"
            "PRAGMA foreign_keys = OFF;\n\n"
            "BEGIN TRANSACTION;\n"
        )
        self.assertTrue(compacted.startswith(head), compacted[:300])
        self.assertTrue(compacted.endswith(";\nCOMMIT;\n"))
        self.assertIn("\nINSERT OR IGNORE INTO events_hotstring (", compacted)
        self.assertIn("\nINSERT OR REPLACE INTO meta (key, value) VALUES ('k', 'v');\n", compacted)
        # Events come before the aggregates.
        self.assertLess(compacted.index("INTO events_hotstring"), compacted.index("INTO meta ("))
        meta_rows = compacted.count("INTO meta (")
        for line in (
            "\n[dev-1]\n",
            "  Input:   3.0 MB\n",
            "  Phase 1/3: loading into SQLite...\n",
            "    1 batches loaded.\n",
            "  Phase 1/3: done in 2.0s\n",
            "  agg_app_day rows: 0\n",
            "  Phase 2/3: exporting compact SQL...\n",
            "    events_hotstring: 1 rows\n",
            f"    meta: {meta_rows} rows\n",
            f"  Phase 2/3: {meta_rows + 1} rows exported in 3.0s\n",
            "  Size:    3.0 MB -> 0.0 MB  (300.0x reduction)\n",
            "  Phase 3/3: replacing data.sql...\n",
            "  Done. Backup kept at data.sql.bak\n",
        ):
            self.assertIn(line, out)
        self.assertEqual(out.count(" rows\n"), 2)
        self.assertEqual(sorted(p.name for p in sql.parent.iterdir()), ["data.sql", "data.sql.bak"])
        self.assertEqual((sql.parent / "data.sql.bak").read_bytes(), original.encode("utf-8"))
        conn = opened[0]
        self.assertEqual(conn.path, str(stale))
        self.assertTrue(conn.closed)
        self.assertEqual(
            conn.statements[:4],
            [
                "PRAGMA temp_store = FILE",
                "PRAGMA cache_size = -65536",
                "PRAGMA journal_mode = OFF",
                "PRAGMA synchronous = OFF",
            ],
        )

    def test_a_large_export_divides_by_its_real_size(self):
        rows = "".join(
            f"INSERT INTO meta (key, value) VALUES ('k{i}', '{'y' * 1000}');\n" for i in range(3000)
        )
        sql = self.device(text="BEGIN;\n" + rows + "COMMIT;\n")
        before = sql.stat().st_size
        ok, out, _err, _opened = self.compact(sql)
        self.assertTrue(ok)
        after = sql.stat().st_size
        self.assertIn(
            f"  Size:    {before / MB:.1f} MB -> {after / MB:.1f} MB"
            f"  ({before / after:.1f}x reduction)\n",
            out,
        )

    def test_a_failure_keeps_the_original_and_removes_the_work_files(self):
        sql = self.device(text="BEGIN;\nnonsense;\nCOMMIT;\n")
        ok, out, err, opened = self.compact(sql)
        self.assertIs(ok, False)
        self.assertIn('  ERROR: near "nonsense": syntax error\n', out)
        self.assertIn("Traceback", err)
        self.assertEqual(sql.read_bytes(), b"BEGIN;\nnonsense;\nCOMMIT;\n")
        self.assertEqual([p.name for p in sql.parent.iterdir()], ["data.sql"])
        self.assertTrue(opened[0].closed)

    def test_a_refused_replacement_removes_the_stage(self):
        sql = self.device()
        with patch.object(owner.os, "replace", side_effect=OSError("refused")):
            ok, out, _err, _opened = self.compact(sql)
        self.assertIs(ok, False)
        self.assertIn("  ERROR: refused\n", out)
        self.assertEqual(sql.read_bytes(), LEDGER.encode())
        self.assertEqual(sorted(p.name for p in sql.parent.iterdir()), ["data.sql", "data.sql.bak"])

    def test_a_locked_work_database_stops_before_opening_it(self):
        sql = self.device()
        (sql.parent / "_compact_work.db").mkdir()
        ok, out, _err, opened = self.compact(sql)
        self.assertIs(ok, False)
        self.assertEqual(opened, [])
        self.assertIn(
            f"  ERROR: cannot remove disposable work database "
            f"'{sql.parent / '_compact_work.db'}': ",
            out,
        )

    def test_a_refused_final_removal_does_not_change_the_result(self):
        sql = self.device()
        native = Path.unlink
        calls = []

        def unlink(path, missing_ok=False):
            if path.name == "_compact_work.db":
                calls.append(missing_ok)
                if len(calls) > 1:
                    raise PermissionError("held")
            return native(path, missing_ok=missing_ok)

        with patch.object(Path, "unlink", unlink):
            ok, _out, _err, _opened = self.compact(sql)
        self.assertIs(ok, True)
        self.assertEqual(calls, [True, True])


class Command(Ledgers):
    def run_main(self, *argv):
        out = io.StringIO()
        status = None
        with patch.object(sys, "argv", ["compact", *argv]), contextlib.redirect_stdout(out):
            try:
                owner.main()
            except SystemExit as exit_:
                status = exit_.code
        return status, out.getvalue()

    def test_usage_and_each_missing_requirement(self):
        self.assertEqual(self.run_main(), (1, "Usage: python compact_data_sql.py <metrics_dir>\n"))
        self.assertEqual(
            self.run_main(str(self.root)),
            (1, f"ERROR: by_device/ not found under {self.root}\n"),
        )
        (self.root / "by_device").mkdir()
        with patch.object(owner, "find_schema", return_value=None):
            self.assertEqual(self.run_main(str(self.root)), (1, "ERROR: schema.sql not found.\n"))
        (self.root / "by_device" / "empty").mkdir()
        (self.root / "by_device" / "data.sql").write_bytes(b"")
        self.assertEqual(
            self.run_main(str(self.root)), (0, f"Schema: {SCHEMA}\nNo data.sql files found.\n")
        )

    def devices(self, outcomes):
        for name, size in (("big", 30), ("small", 10), ("mid", 20)):
            self.device(name, "-" * size)
        (self.root / "by_device" / "empty").mkdir()
        calls = []

        def compact(sql, schema):
            calls.append((sql.parent.name, sql.name, schema))
            return outcomes.get(sql.parent.name, True)

        with patch.object(owner, "compact_device", compact):
            status, out = self.run_main(str(self.root))
        self.assertEqual(calls, [(name, "data.sql", SCHEMA) for name in ("small", "mid", "big")])
        return status, out

    def test_devices_run_smallest_first_and_are_summarised(self):
        status, out = self.devices({})
        self.assertIsNone(status)
        self.assertEqual(
            out,
            f"Schema: {SCHEMA}\nFound 3 device(s).\n\n"
            "\n=== Summary ===\n  small: OK\n  mid: OK\n  big: OK\n",
        )

    def test_one_failure_fails_the_command(self):
        status, out = self.devices({"mid": False})
        self.assertEqual(status, 1)
        self.assertIn("  mid: FAILED\n  big: OK\n", out)

    def test_the_script_runs_main(self):
        result = subprocess.run(
            [sys.executable, str(HERE / "compact_data_sql.py")],
            capture_output=True,
            text=True,
            check=False,
            env=dict(os.environ),
        )
        self.assertEqual(result.returncode, 1)
        self.assertIn("Usage:", result.stdout)


if __name__ == "__main__":
    unittest.main()
