#!/usr/bin/env python3
# tools/diagnostics/apple_shortcuts_installed_target/installed_target_bounds_mutation_test.py
"""Refuse installed metadata on its size alone, before its bytes are consumed."""

import os
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

import collect_installed_target_main_mutation_test as collector
import installed_target_reader as reader

LARGEST_RESOLVER = 16777216


class Sizes(unittest.TestCase):
    def test_an_empty_property_list_is_refused_without_a_read(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        bundle = Path(directory.name).resolve() / "Owned.app"
        (bundle / "Contents").mkdir(parents=True)
        (bundle / "Contents/Info.plist").write_bytes(b"")
        with (
            mock.patch.object(reader.os, "read", side_effect=AssertionError("read")),
            self.assertRaisesRegex(reader.MetadataRefused, "^info_bound$"),
        ):
            reader.read_bundle(str(bundle), time.monotonic() + 60)

    def test_a_resolver_grown_past_its_bound_is_refused_as_a_source(self):
        case = collector.CollectorEntry("run")
        case.setUp()
        self.addCleanup(case.doCleanups)
        case.during_capture = lambda: os.truncate(case.binary, LARGEST_RESOLVER + 1)
        case.failed("source_refused")


if __name__ == "__main__":
    unittest.main()
