#!/usr/bin/env python3
# tools/diagnostics/apple_shortcuts_probe/run_probe_refusal_mutation_test.py
"""Bound each native answer before parsing it."""

import json
import unittest

import run_probe as subject

PREFLIGHT_LIMIT = 1024


class Bounds(unittest.TestCase):
    def refused_unparsed(self, parser, raw):
        with self.assertRaisesRegex(ValueError, "^probe_refused$"):
            parser(raw)

    def test_a_one_byte_answer_reaches_its_parser(self):
        for parser in (subject.validate, subject.validate_permission_preflight):
            with self.assertRaises(json.JSONDecodeError):
                parser(b"{")
        with self.assertRaises(UnicodeDecodeError):
            subject.sdk_tool_path(b"\xff")

    def test_a_preflight_record_is_parsed_up_to_its_bound_only(self):
        with self.assertRaises(json.JSONDecodeError):
            subject.validate_permission_preflight(b"x" * PREFLIGHT_LIMIT)
        self.refused_unparsed(subject.validate_permission_preflight, b"x" * (PREFLIGHT_LIMIT + 1))


if __name__ == "__main__":
    unittest.main()
