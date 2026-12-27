#!/usr/bin/env python3
# tools/diagnostics/program_actions/signed_query_bounds_mutation_test.py
"""Bound a noisy supervisor's lines and keep its custody until it is proven retired."""

import unittest
from unittest import mock

import run_signed_query_probe as subject
import signed_query_custody_mutation_test as custody

RECEIPT = b"Q1 RETIRED 0\n"


class LineBound(unittest.TestCase):
    def noisy(self, lines):
        protocol = subject.QueryProtocol()
        for _ in range(lines):
            with self.assertRaisesRegex(subject.Refused, "^invalid_protocol$"):
                protocol.feed(b"noise\n")
        return protocol

    def test_a_receipt_is_admitted_as_the_fifth_line(self):
        protocol = self.noisy(4)
        protocol.feed(RECEIPT)
        self.assertEqual((protocol.receipt, protocol.status), (True, 0))

    def test_a_receipt_past_the_fifth_line_proves_nothing(self):
        protocol = self.noisy(5)
        with self.assertRaisesRegex(subject.Refused, "^invalid_protocol$"):
            protocol.feed(RECEIPT)
        self.assertEqual((protocol.receipt, protocol.status), (False, None))


class Supervisor(unittest.TestCase):
    def supervisor(self, out):
        case = custody.Custody("run")
        case.setUp()
        case.out = out
        return case

    def test_an_exited_supervisor_is_read_to_the_end_before_it_is_judged(self):
        rows = [dict(custody.packet()["rows"][0], name="n" * 4096)]
        value = custody.packet(rows=rows)
        case = self.supervisor(custody.transcript(value))
        self.assertEqual(case.query("discover", 7), value)
        self.assertIsNone(case.backend.group)

    def test_a_receipt_behind_one_long_refused_line_still_retires_custody(self):
        case = self.supervisor(b"j" * (4097 - len(RECEIPT) - 1) + b"\n" + RECEIPT)
        with self.assertRaisesRegex(subject.Refused, "^invalid_protocol$"):
            case.query("discover", 7)
        self.assertIsNone(case.backend.group)


class Arguments(unittest.TestCase):
    def test_a_malformed_source_is_refused_before_the_fixture_is_read(self):
        argv = ["x", "--source-root", ".", "--source-sha", "main", "--app", "a"]
        argv += ["--output", "o", "--build-receipt", "r", "--fixture-id", "bad"]
        with (
            mock.patch.object(subject.sys, "argv", argv),
            mock.patch.object(subject.sys, "platform", "darwin"),
            mock.patch.object(subject.sys, "version_info", (3, 13)),
            self.assertRaisesRegex(subject.Refused, "^source_refused$"),
        ):
            subject.main()


if __name__ == "__main__":
    unittest.main()
