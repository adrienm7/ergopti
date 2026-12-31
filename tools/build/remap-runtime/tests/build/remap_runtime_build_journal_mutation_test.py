# tools/build/remap-runtime/tests/build/remap_runtime_build_journal_mutation_test.py
"""The boundary journal: a bounded private record that stops at the first doubt.

Covers: Records, Bounds, Custody, Closing.
"""

import json
import os
import stat
import unittest
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase

NAME = "owned-compilation-boundaries.jsonl"


class Case(OwnedCase):
    def setUp(self):
        super().setUp()
        self.journals = []

    def journal(self):
        journal = BUILD._BoundaryJournal(self.owner)
        self.addCleanup(journal.close)
        return journal

    @property
    def path(self):
        return self.owner / NAME

    def rows(self):
        return [json.loads(line) for line in self.path.read_text().splitlines()]

    def clock(self, values):
        ticks = iter(values)
        return patch.object(BUILD.time, "perf_counter_ns", lambda: next(ticks))

    def dead(self, journal):
        """One more record is refused and nothing more is written."""
        before = self.path.read_bytes() if self.path.is_file() else b""
        self.assertFalse(journal._append("probe"))
        self.assertTrue(journal.disabled)
        self.assertEqual(self.path.read_bytes() if self.path.is_file() else b"", before)


class Records(Case):
    def test_the_journal_opens_with_a_private_closed_record(self):
        old = os.umask(0o277)
        self.addCleanup(os.umask, old)
        with self.clock([100, 107, 110]):
            journal = self.journal()
        self.assertEqual(stat.S_IMODE(self.path.stat().st_mode), 0o600)
        self.assertFalse(os.get_inheritable(journal.descriptor))
        self.assertEqual(
            self.rows(),
            [
                {
                    "schema": 1,
                    "seq": 1,
                    "event": "writer_start",
                    "span": 0,
                    "parent": 0,
                    "stage": "compilation",
                    "phase": "",
                    "mono_ns": 100,
                    "elapsed_ns": 0,
                    "sync_ns": 0,
                    "code": "",
                }
            ],
        )
        self.assertEqual(self.path.read_bytes().count(b" "), 0)

    def test_the_time_spent_syncing_accumulates_on_later_records(self):
        with self.clock([1, 10, 17, 20, 30, 35, 40, 50, 50]):
            journal = self.journal()
            self.assertTrue(journal._append("a"))
            self.assertTrue(journal._append("b"))
        self.assertEqual([row["sync_ns"] for row in self.rows()], [0, 7, 12])
        self.assertEqual([row["mono_ns"] for row in self.rows()], [1, 20, 40])
        self.assertEqual([row["seq"] for row in self.rows()], [1, 2, 3])

    def test_a_clock_that_goes_back_around_a_sync_stops_the_journal(self):
        with self.clock([1, 10, 9]):
            journal = self.journal()
        self.assertTrue(journal.disabled)

    def test_a_sync_total_that_leaves_its_range_stops_the_journal(self):
        with self.clock([1, 0, 10**20 - 1, 5, 7, 8]):
            journal = self.journal()
            self.assertFalse(journal._append("a"))
        self.assertTrue(journal.disabled)

    def test_the_elapsed_time_is_a_bounded_integer(self):
        journal = self.journal()
        for elapsed in (0, 10**20 - 1):
            self.assertTrue(journal._append("a", elapsed=elapsed))
        for elapsed in (-1, 10**20, True, 1.0):
            with self.subTest(elapsed=elapsed):
                self.setUp()
                journal = self.journal()
                self.assertFalse(journal._append("a", elapsed=elapsed))
                self.assertTrue(journal.disabled)

    def test_a_span_end_carries_its_duration(self):
        journal = self.journal()
        with self.clock([150, 160, 161]):
            journal.finish_span("complete", 3, 2, "inputs", "p", 100, "c")
        row = self.rows()[-1]
        self.assertEqual(
            (row["event"], row["span"], row["parent"], row["stage"], row["phase"]),
            ("complete", 3, 2, "inputs", "p"),
        )
        self.assertEqual((row["elapsed_ns"], row["mono_ns"], row["code"]), (50, 150, "c"))

    def test_a_span_of_no_duration_is_recorded_and_a_negative_one_stops(self):
        journal = self.journal()
        with self.clock([100, 101, 102, 99]):
            journal.finish_span("complete", 1, 0, "inputs", "", 100)
            self.assertFalse(journal.disabled)
            journal.finish_span("complete", 1, 0, "inputs", "", 100)
        self.assertTrue(journal.disabled)
        self.assertEqual(len(self.rows()), 2)

    def test_a_value_that_cannot_be_written_stops_the_journal(self):
        journal = self.journal()
        self.assertFalse(journal._append("a", code=float("nan")))
        self.assertTrue(journal.disabled)


class Bounds(Case):
    def test_the_event_cap_ends_with_one_overflow_record(self):
        journal = self.journal()
        with patch.object(BUILD.os, "fsync", lambda descriptor: None):
            answers = [journal._append("e") for _ in range(511)]
        self.assertEqual(answers, [True] * 509 + [False] * 2)
        rows = self.rows()
        self.assertEqual(len(rows), 511)
        self.assertEqual((rows[-1]["event"], rows[-1]["code"]), ("overflow", "limit"))
        self.assertTrue(journal.truncated and journal.disabled)
        journal.close()
        self.assertEqual(len(self.rows()), 511)

    def test_the_reserved_tail_admits_exactly_up_to_the_event_cap(self):
        journal = self.journal()
        with patch.object(BUILD.os, "fsync", lambda descriptor: None):
            answers = [journal._append("e", reserved=True) for _ in range(512)]
        self.assertEqual(answers, [True] * 511 + [False])
        self.assertEqual(len(self.rows()), 512)

    def sized(self, total, reserved):
        """Append one record that makes the journal exactly `total` bytes long."""
        with self.clock([1] * 20):
            journal = self.journal()
            before = len(journal.data)
            journal._append("a")
            empty = len(journal.data) - before
            padding = total - len(journal.data) - empty
            answer = journal._append("a", code="x" * padding, reserved=reserved)
        return journal, answer

    def test_an_ordinary_record_leaves_the_reserved_kibibyte_free(self):
        limit = 128 * 1024 - 1024
        journal, answer = self.sized(limit, False)
        self.assertTrue(answer)
        self.assertEqual(self.path.stat().st_size, limit)
        self.setUp()
        journal, answer = self.sized(limit + 1, False)
        self.assertFalse(answer)
        self.assertTrue(journal.truncated)
        self.assertEqual(self.rows()[-1]["event"], "overflow")

    def test_a_reserved_record_stops_at_the_file_cap(self):
        limit = 128 * 1024
        _, answer = self.sized(limit, True)
        self.assertTrue(answer)
        self.assertEqual(self.path.stat().st_size, limit)
        self.setUp()
        journal, answer = self.sized(limit + 1, True)
        self.assertFalse(answer)
        self.assertEqual(len(self.rows()), 2)


class Custody(Case):
    def test_an_existing_journal_is_never_appended_to(self):
        self.path.write_text("earlier")
        journal = self.journal()
        self.assertTrue(journal.disabled and journal.closed)
        self.assertEqual(self.path.read_text(), "earlier")

    def test_any_outside_change_to_the_file_stops_the_writes(self):
        def replaced():
            data = self.path.read_bytes()
            self.path.unlink()
            self.path.write_bytes(data)
            self.path.chmod(0o600)

        changes = (
            lambda: self.path.chmod(0o644),
            lambda: os.truncate(self.path, 0),
            lambda: os.link(self.path, self.base / "second"),
            replaced,
            lambda: self.path.unlink(),
            lambda: self.owner.chmod(0o755),
        )
        for number, change in enumerate(changes):
            with self.subTest(number=number):
                self.setUp()
                journal = self.journal()
                change()
                self.dead(journal)

    def test_a_moved_owner_stops_the_writes(self):
        journal = self.journal()
        self.owner.rename(self.base / "moved")
        self.owner.symlink_to(self.base / "moved")
        self.dead(journal)

    def test_short_writes_are_finished(self):
        real = os.write
        with patch.object(BUILD.os, "write", lambda fd, data: real(fd, data[:7])):
            journal = self.journal()
        self.assertFalse(journal.disabled)
        self.assertEqual(self.rows()[0]["event"], "writer_start")

    def test_a_write_that_reports_nothing_or_too_much_stops_the_journal(self):
        real = os.write
        for answer in (lambda fd, data: 0, lambda fd, data: real(fd, data) + 1):
            self.setUp()
            journal = self.journal()
            with patch.object(BUILD.os, "write", answer):
                self.assertFalse(journal._append("a"))
            self.assertTrue(journal.disabled)

    def test_a_change_between_the_write_and_its_check_stops_the_journal(self):
        def rewritten():
            with self.path.open("r+b") as stream:
                stream.write(b"[")

        for change in (rewritten, lambda: os.link(self.path, self.base / "second")):
            self.setUp()
            journal = self.journal()
            with patch.object(BUILD.os, "fsync", lambda descriptor: change()):
                self.assertFalse(journal._append("a"))
            self.assertEqual(journal.sequence, 1)


class Closing(Case):
    def test_the_end_record_closes_the_descriptor_once(self):
        journal = self.journal()
        descriptor = journal.descriptor
        journal.close()
        self.assertEqual([row["event"] for row in self.rows()], ["writer_start", "writer_end"])
        self.assertEqual(self.rows()[-1]["stage"], "compilation")
        self.assertFalse(journal.close_debt)
        self.assertRaises(OSError, os.fstat, descriptor)
        with patch.object(BUILD.os, "close", side_effect=AssertionError("closed twice")):
            journal.close()
        self.assertEqual(len(self.rows()), 2)
        self.assertFalse(journal._append("late"))
        self.assertEqual(len(self.rows()), 2)

    def test_a_stopped_journal_still_closes_its_descriptor(self):
        journal = self.journal()
        descriptor = journal.descriptor
        journal.disabled = True
        journal.close()
        self.assertEqual(len(self.rows()), 1)
        self.assertRaises(OSError, os.fstat, descriptor)

    def reused(self, replacement):
        journal = self.journal()
        journal.disabled = True
        descriptor = journal.descriptor
        other = os.open(replacement, os.O_RDONLY)
        os.dup2(other, descriptor)
        os.close(other)
        self.addCleanup(os.close, descriptor)
        journal.close()
        self.assertTrue(journal.close_debt)
        os.fstat(descriptor)

    def test_a_reused_descriptor_is_never_closed(self):
        put_file = self.base / "foreign"
        put_file.write_bytes(b"x")
        self.reused(put_file)
        self.setUp()
        self.reused(self.base)

    def test_an_unknown_incarnation_is_not_closed(self):
        journal = self.journal()
        journal.disabled = True
        journal.stamp = None
        descriptor = journal.descriptor
        self.addCleanup(os.close, descriptor)
        journal.close()
        self.assertTrue(journal.close_debt)
        os.fstat(descriptor)

    def test_a_close_that_fails_is_kept_as_debt(self):
        journal = self.journal()
        descriptor = journal.descriptor
        real = os.close

        def failing(number):
            real(number)
            raise OSError("late")

        with patch.object(BUILD.os, "close", failing):
            journal.close()
        self.assertTrue(journal.close_debt)
        self.assertRaises(OSError, os.fstat, descriptor)

    def test_a_journal_that_never_opened_has_no_debt(self):
        self.path.write_text("earlier")
        journal = self.journal()
        self.assertIsNone(journal.descriptor)
        self.assertFalse(journal.close_debt)


if __name__ == "__main__":
    unittest.main()
