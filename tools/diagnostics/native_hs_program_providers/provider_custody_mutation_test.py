#!/usr/bin/env python3
# tools/diagnostics/native_hs_program_providers/provider_custody_mutation_test.py
"""Keep the provider probe's token short-lived and its case folder owner-only."""

import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import run_native as subject
import provider_main_mutation_test as commands

SHA = "a" * 40


class Token(unittest.TestCase):
    def test_the_token_is_dropped_before_the_application_is_verified(self):
        held, verified = [], []

        class Calls(list):
            def append(calls, call):
                if call[0] == "zip":
                    frame = sys._getframe()
                    while frame.f_code is not subject.main.__code__:
                        frame = frame.f_back
                    held.extend(k for k, value in frame.f_locals.items() if value == "secret-tok")
                    verified.append(call)
                list.append(calls, call)

        command = commands.Command("main")
        command.setUp()
        self.addCleanup(command.doCleanups)
        command.calls = Calls()
        command.main("--app", "/x.app", "--archive", "/x.zip", token="secret-tok")
        self.assertEqual(verified, [("zip", (Path("/x.zip"), commands.ASSET))])
        self.assertEqual(held, [])


class CaseFolder(unittest.TestCase):
    def test_the_case_folder_stays_owner_only_under_a_restrictive_umask(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        output = Path(directory.name)
        modes = []

        def prepare(base, *arguments):
            modes.append(base.stat().st_mode & 0o777)
            raise ValueError("stopped")

        previous = os.umask(0o200)
        try:
            with mock.patch.object(subject, "prepare", prepare), self.assertRaises(ValueError):
                subject.run_case("full", "/a/bin", Path("/root"), SHA, output, {}, None, None)
        finally:
            os.umask(previous)
        self.assertEqual(modes, [0o700])


if __name__ == "__main__":
    unittest.main()
