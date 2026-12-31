#!/usr/bin/env python3
# tools/diagnostics/hs274/session/tests/native-build/hs274_native_build_bounds_mutation_test.py
"""Name each late or hostile input of the unsigned build by the guard that meets it."""

import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import hs274_native_build as build
import hs274_native_build_acquisition_test as acquisition
import hs274_native_build_candidate_test as candidate
import hs274_native_build_zip_test as zips

if os.name == "nt":
    raise unittest.SkipTest("owned directories, descriptors and process groups are POSIX only")

BINARY_BOUND = 16 * 1024 * 1024
SEAL_BOUND = 65536


class Inputs(unittest.TestCase):
    def test_a_dangling_owned_directory_is_unavailable(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        link = Path(directory.name).resolve() / "owned"
        link.symlink_to(link.parent / "gone")
        with self.assertRaisesRegex(build.NativeBuildError, "^Owned directory is unavailable$"):
            build.validate_owner_root(link)

    def test_any_ordinary_member_name_is_admitted(self):
        data = zips.archive(zips.ordinary(("xcodegen/mutated", b"", stat.S_IFREG | 0o644)))
        self.assertEqual(build._xcodegen_members(data)[-1], ("xcodegen/mutated", False, b""))

    def test_an_extracted_binary_grown_past_its_bound_is_unsafe(self):
        case = acquisition.Acquisition("run")
        case.setUp()
        self.addCleanup(case.doCleanups)
        extract = build.extract_xcodegen_zip

        def grown(*arguments):
            binary = extract(*arguments)
            os.truncate(binary, BINARY_BOUND + 1)
            return binary

        with patch.object(build, "extract_xcodegen_zip", grown):
            case.refused("unsafe_path", "Input exceeds its bounded file size: xcodegen")

    def test_a_seal_grown_past_its_bound_after_admission_is_unsafe(self):
        case = candidate.Candidate("run")
        case.setUp()
        self.addCleanup(case.doCleanups)
        seal = case.seal(case.good_patch())
        run = subprocess.run

        def growing(command, *arguments, **options):
            result = run(command, *arguments, **options)
            if "--whitespace=error-all" in command and "--check" not in command:
                os.truncate(seal, SEAL_BOUND + 1)
            return result

        with patch.object(build.subprocess, "run", growing):
            case.refused(
                "unsafe_path", "Input exceeds its bounded file size: seal.json", case.apply, seal
            )


class Cancellation(unittest.TestCase):
    def test_the_same_cancellation_met_twice_is_recorded_once(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        owner = Path(directory.name).resolve()
        owner.chmod(0o700)
        cancellation = KeyboardInterrupt()
        owned = []
        with (
            patch.object(build.subprocess, "Popen", side_effect=cancellation),
            self.assertRaises(KeyboardInterrupt),
        ):
            build.begin_phase(
                "phase", ["x"], owner, owner, build.time.monotonic() + 60, owned.append
            )
        with (
            patch.object(build.os, "fsync", side_effect=[cancellation, None, None, None, None]),
            self.assertRaises(KeyboardInterrupt) as caught,
        ):
            build.finish_phase(owned[0])
        self.assertIs(caught.exception, cancellation)
        self.assertEqual(owned[0].secondary_failures, ())


if __name__ == "__main__":
    unittest.main()
