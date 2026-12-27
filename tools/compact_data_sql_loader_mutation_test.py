# tools/compact_data_sql_loader_mutation_test.py

"""What the compaction tool finds, loads and writes, one function at a time.

The loader must hand SQLite whole transactions, lose no byte of the ledger and
refuse whatever it cannot frame; the dump must write every row once.
"""

import sqlite3
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

from compact_data_sql_mutation_support import (
    AWKWARD,
    SCHEMA,
    TOOL,
    TOOL_PATH,
    LedgerCase,
    Recorder,
    batch,
    database,
    load,
)
from mutation_support import ROOT, rel


class SchemaTests(LedgerCase):
    def test_the_tool_finds_its_own_libraries_before_any_namesake(self):
        # Another project's "tools" package comes first on the module path.
        decoy = self.tmp / "decoy" / rel("tools.lib")
        decoy.mkdir(parents=True)
        for file in (decoy.parent / "__init__.py", decoy / "__init__.py", decoy / "paths.py"):
            file.write_text("", encoding="utf-8")
        root = ROOT
        path = [entry for entry in sys.path if entry and Path(entry).resolve() != root]
        modules = {
            name: module
            for name, module in sys.modules.items()
            if name != "tools" and not name.startswith("tools.")
        }
        search = patch.object(sys, "path", [str(self.tmp / "decoy"), *path])
        with search, patch.dict(sys.modules, modules, clear=True):
            tool = load(TOOL_PATH, "compact_data_sql_alone")
            self.assertEqual(SCHEMA, tool.find_schema(self.metrics))

    def test_the_schema_beside_the_metrics_folder_is_the_fallback(self):
        metrics = self.tmp / "a" / "b" / "metrics"
        beside = self.tmp / TOOL.SHARED_REL / "metrics" / "data" / "db" / "schema.sql"
        with patch.object(TOOL, "shared", lambda *_: self.tmp / "absent.sql"):
            self.assertIsNone(TOOL.find_schema(metrics))
            beside.parent.mkdir(parents=True)
            beside.write_text("-- schema", encoding="utf-8")
            self.assertEqual(beside, TOOL.find_schema(metrics))


class FramingTests(LedgerCase):
    def test_every_quoting_state_is_resumed_on_the_next_line(self):
        # A quoted value or a block comment left open ends on the next line.
        for state, closing in enumerate(["end'", 'end"', "end`", "it's]", "end */"], start=1):
            with self.subTest(state=state):
                self.assertEqual(0, TOOL._sqlite_line_state(closing + "; SELECT 1;\n", state))

    def test_sql_outside_the_ledger_shape_is_refused(self):
        with self.assertRaisesRegex(
            ValueError, "^Ledger is outside the canonical SQL framing contract\\.$"
        ):
            TOOL._sqlite_line_state("CREATE TRIGGER t BEGIN SELECT 1;\n", 0)

    def test_an_unterminated_trigger_is_refused_before_sqlite_runs_it(self):
        path = self.ledger("CREATE TRIGGER t AFTER INSERT ON meta BEGIN\nSELECT 1;\n")
        with database() as conn, self.assertRaisesRegex(ValueError, "framing contract"):
            TOOL.exec_large_file(conn, path)

    def test_a_last_line_without_line_feed_is_scanned_as_a_line(self):
        self.assertEqual((0, 0), TOOL._scan_commit_lines("-- only a comment", 0))

    def test_sqlite_receives_whole_transactions_and_every_byte_once(self):
        text = "-- head\n" + batch(1, AWKWARD) + batch(2) + "\n" + batch(3) + "-- tail\n"
        path = self.ledger(text)
        # Every read size up to past the first transaction, then one read.
        for size in [*range(1, 180), len(text)]:
            with self.subTest(chunk=size), database() as conn:
                recorder = Recorder(conn)
                with patch.object(TOOL, "CHUNK_CHARS", size), self.console():
                    TOOL.exec_large_file(recorder, path)
                self.assertEqual(text, "".join(recorder.scripts))
                for script in recorder.scripts[:-1]:
                    self.assertTrue(script.endswith("COMMIT;\n"), repr(script))
                if size == 1:
                    self.assertEqual(4, len(recorder.scripts))
                ids = conn.execute("SELECT id FROM events_hotstring ORDER BY id").fetchall()
                self.assertEqual([(1,), (2,), (3,)], ids)

    def test_nothing_is_executed_after_the_last_commit_when_only_blanks_remain(self):
        text = batch(1) + "  \n"
        with database() as conn:
            recorder = Recorder(conn)
            with self.console():
                TOOL.exec_large_file(recorder, self.ledger(text))
        self.assertEqual([batch(1)], recorder.scripts)

    def test_progress_is_reported_every_ten_transactions(self):
        path = self.ledger("".join(batch(number) for number in range(1, 26)))
        length = len(batch(1))
        reads = patch.object(TOOL, "CHUNK_CHARS", length)
        with database() as conn, reads, self.console() as (out, _):
            TOOL.exec_large_file(conn, path)
        # One read holds about one transaction; the last ids are one char longer.
        self.assertEqual(
            [
                "    ...10 batches flushed\n",
                "    ...20 batches flushed\n",
                "    25 batches loaded.\n",
            ],
            out.flushed,
        )

    def test_a_batch_left_open_is_refused_before_its_source_is_dropped(self):
        class Refusing:
            scripts = 0
            in_transaction = True

            def executescript(self, _script):
                self.scripts += 1

        conn = Refusing()
        with self.assertRaisesRegex(
            sqlite3.DatabaseError, "^Ledger batch did not close its transaction\\.$"
        ):
            TOOL.exec_large_file(conn, self.ledger(batch(1) + batch(2)))
        self.assertEqual(1, conn.scripts)

    def test_a_ledger_ending_inside_a_transaction_is_refused(self):
        path = self.ledger(batch(1) + batch(2).removesuffix("COMMIT;\n"))
        refusal = "^Ledger ended inside an open transaction\\.$"
        with database() as conn, self.console():
            self.assertRaisesRegex(sqlite3.DatabaseError, refusal, TOOL.exec_large_file, conn, path)


class Writes:
    """Keeps each block handed to the exported file."""

    def __init__(self):
        self.blocks = []

    def write(self, block):
        self.blocks.append(block)


class DumpTests(unittest.TestCase):
    def setUp(self):
        self.conn = sqlite3.connect(":memory:")
        self.addCleanup(self.conn.close)

    def test_values_read_back_with_the_same_type_and_content(self):
        for value in [None, 0, -7, 2**62, 0.1, -1.5e-300, "", "'", "''x'", AWKWARD, "NULL", "1"]:
            with self.subTest(value=value):
                sql = "SELECT " + TOOL.quote_val(value)
                back = self.conn.execute(sql).fetchone()[0]
                self.assertEqual((type(value), value), (type(back), back))

    def test_an_absent_or_empty_table_exports_nothing(self):
        out = Writes()
        self.assertEqual(0, TOOL.dump_table(self.conn, out, "missing", replace=False))
        self.conn.execute("CREATE TABLE empty (a)")
        self.assertEqual(0, TOOL.dump_table(self.conn, out, "empty", replace=False))
        self.assertEqual([], out.blocks)

    def test_rows_are_written_once_in_blocks_of_five_hundred_lines(self):
        for total, sizes in [(1, [1]), (3, [3]), (500, [500]), (1001, [500, 500, 1])]:
            with self.subTest(total=total):
                self.conn.execute("DROP TABLE IF EXISTS t")
                self.conn.execute("CREATE TABLE t (a, b)")
                self.conn.executemany("INSERT INTO t VALUES (?, 'x')", [(n,) for n in range(total)])
                out = Writes()
                self.assertEqual(total, TOOL.dump_table(self.conn, out, "t", replace=False))
                self.assertEqual(sizes, [block.count("\n") for block in out.blocks])
                self.assertTrue(all(block.endswith("\n") for block in out.blocks))
                expected = [
                    f"INSERT OR IGNORE INTO t (a, b) VALUES ({n}, 'x');" for n in range(total)
                ]
                self.assertEqual(expected, "".join(out.blocks).splitlines())


if __name__ == "__main__":
    unittest.main()
