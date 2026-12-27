# tools/compact_data_sql_cli_mutation_test.py

"""What the compaction command line accepts, processes and answers.

It refuses a wrong argument with a reason, processes every device ledger from
the smallest one and fails when any device failed.
"""

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

from compact_data_sql_mutation_support import SCHEMA, TOOL, LedgerCase, batch


class CliCase(LedgerCase):
    def run_tool(self, *arguments):
        """Returns the exit code and the console of one run."""
        code = 0
        command = patch.object(sys, "argv", ["compact_data_sql.py", *arguments])
        with command, self.console() as (out, _):
            try:
                TOOL.main()
            except SystemExit as stop:
                code = stop.code
        return code, out


class ArgumentTests(CliCase):
    def test_a_missing_argument_shows_the_usage(self):
        code, out = self.run_tool()
        self.assertEqual(
            (1, "Usage: python compact_data_sql.py <metrics_dir>\n"), (code, out.text())
        )

    def test_a_folder_without_devices_is_refused_by_name(self):
        code, out = self.run_tool(str(self.tmp))
        self.assertEqual((1, f"ERROR: by_device/ not found under {self.tmp}\n"), (code, out.text()))

    def test_a_missing_schema_is_refused(self):
        with patch.object(TOOL, "shared", lambda *_: self.tmp / "absent.sql"):
            code, out = self.run_tool(str(self.metrics))
        self.assertEqual((1, "ERROR: schema.sql not found.\n"), (code, out.text()))

    def test_no_ledger_is_a_success_that_says_so(self):
        (self.by_device / "empty").mkdir()
        (self.by_device / "stray.txt").write_text("x", encoding="utf-8")
        code, out = self.run_tool(str(self.metrics))
        self.assertEqual(0, code)
        self.assertEqual([f"Schema: {SCHEMA}\n"], out.flushed)
        self.assertEqual("No data.sql files found.\n", out.pending)


class DeviceTests(CliCase):
    def test_every_ledger_is_processed_from_the_smallest_and_summed_up(self):
        sizes = {"large": 30, "small": 1, "middle": 10}
        for device, count in sizes.items():
            self.ledger("".join(batch(n) for n in range(count)), device)
        (self.by_device / "empty").mkdir()
        order = ["large", "empty", "small", "middle"]
        listing = [self.by_device / name for name in order]
        with patch.object(Path, "iterdir", lambda _: iter(listing)):
            code, out = self.run_tool(str(self.metrics))
        self.assertEqual(0, code)
        self.assertEqual([f"Schema: {SCHEMA}\n", "Found 3 device(s).\n\n"], out.flushed[:2])
        headers = [chunk for chunk in out.flushed if chunk.startswith("\n[")]
        self.assertEqual(["\n[small]\n", "\n[middle]\n", "\n[large]\n"], headers)
        self.assertEqual(
            ["\n=== Summary ===\n", "  small: OK\n", "  middle: OK\n", "  large: OK\n"],
            out.flushed[-4:],
        )

    def test_one_refused_ledger_fails_the_run_and_the_others_are_done(self):
        bad = self.ledger("NOT SQL;\n", "bad")
        good = self.ledger(batch(1) * 3, "good")
        code, out = self.run_tool(str(self.metrics))
        self.assertEqual(1, code)
        self.assertEqual(["  bad: FAILED\n", "  good: OK\n"], sorted(out.flushed[-2:]))
        self.assertEqual("NOT SQL;\n", bad.read_text(encoding="utf-8"))
        self.assertTrue(good.with_suffix(".sql.bak").exists())


if __name__ == "__main__":
    unittest.main()
