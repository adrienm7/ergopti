# tools/compact_data_sql_infinity_test.py

"""An infinite number read back from a ledger must be written back loadable.

SQLite reads an overflowing literal as an infinite REAL but knows no « inf »
keyword, so writing Python's spelling produced a data.sql that no longer loads.
"""

import contextlib
import math
import sqlite3
import unittest

from compact_data_sql_mutation_support import TOOL


class InfinityTests(unittest.TestCase):
    def test_an_infinite_number_reads_back_equal(self):
        for value in (math.inf, -math.inf):
            with self.subTest(value=value), contextlib.closing(sqlite3.connect(":memory:")) as conn:
                row = conn.execute(f"SELECT {TOOL.quote_val(value)}").fetchone()
                self.assertEqual(row[0], value)


if __name__ == "__main__":
    unittest.main()
