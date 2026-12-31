"""Boundaries of the publisher: durable receipts, product location and cleanup signals."""

import shutil
import signal
import unittest
from unittest import mock

from automation_query_ci_publisher_mutation_support import LAUNCHER, OBSERVER, P, Product
from automation_query_ci_publisher_product_mutation_test import Group, Native
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import FORMER_STEM, TempCase


class Receipts(TempCase):
    def test_a_receipt_is_whole_on_disk_when_it_is_synced(self):
        path = self.tmp / "receipt.json"
        seen = []
        with mock.patch.object(P.os, "fsync", lambda descriptor: seen.append(path.read_text())):
            P.write_once(path, {"b": 1, "a": 2})
        self.assertEqual(seen, ['{"a":2,"b":1}\n'])

    def test_a_receipt_is_never_overwritten(self):
        path = self.tmp / "receipt.json"
        path.write_text("first")
        with self.assertRaises(FileExistsError):
            P.write_once(path, {})
        self.assertEqual(path.read_text(), "first")


class Build(Product):
    def inside(self, relative):
        return self.directory / "package" / relative

    def test_nested_native_sources_are_staged(self):
        name = LAUNCHER + "Sources/Deep/er/Nested.swift"
        self.put(name, b"nested")
        self.paths.append(name)
        self.put_observer()
        self.compile()
        self.assertEqual(self.inside("Sources/Deep/er/Nested.swift").read_bytes(), b"nested")

    def put_observer(self):
        self.put(OBSERVER, f"def source_paths(root, sha):\n    return {self.paths!r}\n".encode())

    def test_a_staged_copy_that_differs_stops_before_compiling(self):
        real = shutil.copyfile

        def corrupt(source, target):
            real(source, target)
            target.write_bytes(b"corrupted")

        with mock.patch.object(P.shutil, "copyfile", corrupt):
            self.refused("staged_input_mismatch", self.compile)
        self.assertEqual(self.runs, [])

    def test_a_missing_compiler_is_refused_before_compiling(self):
        self.swift.unlink()
        with self.assertRaises(FileNotFoundError):
            self.compile()
        self.assertEqual(self.runs, [])

    def test_a_compiler_removed_during_the_build_is_refused(self):
        self.after = self.swift.unlink
        with self.assertRaises(FileNotFoundError):
            self.compile()
        self.assertFalse((self.directory / "automation-query-publisher.json").exists())

    def test_a_product_outside_the_build_folder_is_refused(self):
        self.bin_path = f"{self.inside('elsewhere')}\n".encode()

        def forge():
            self.inside("elsewhere").mkdir()
            (self.inside("elsewhere") / FORMER_STEM).write_bytes(b"binary")

        self.after = forge
        self.refused("foreign_compiler_product", self.compile)

    def test_a_compiler_path_answer_of_4096_bytes_is_too_long(self):
        for length, refused in ((4095, False), (4096, True)):
            with self.subTest(length=length):
                self.directory = self.tmp / f"d{length}"
                text = str(self.inside(".build/release"))
                padding = length - 1 - len(text)
                text += "/" * (padding % 2) + "/." * (padding // 2)
                self.bin_path = (text + "\n").encode()
                self.assertEqual(len(self.bin_path), length)
                if refused:
                    self.refused("compiler_path_refused", self.compile)
                else:
                    self.compile()


class Cleanup(unittest.TestCase):
    setUp = Native.setUp
    run_native = Native.run_native

    def test_a_signal_during_the_cleanup_does_not_abandon_the_compiler(self):
        for sig in (signal.SIGINT, signal.SIGTERM):
            with self.subTest(signal=sig):
                group = self.group = Group(script=(False, True))
                received = []

                def interrupt(_seconds, sig=sig, received=received):
                    received.append(sig)
                    signal.raise_signal(sig)

                with mock.patch.object(P.time, "sleep", interrupt):
                    self.run_native()
                self.assertEqual((received, group.settles), ([sig], 2))
                self.assertEqual(P._RETAINED_COMPILERS, {})


del Native

if __name__ == "__main__":
    unittest.main()
