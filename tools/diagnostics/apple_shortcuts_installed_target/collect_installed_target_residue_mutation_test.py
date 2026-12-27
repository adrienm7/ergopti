# tools/diagnostics/apple_shortcuts_installed_target/collect_installed_target_residue_mutation_test.py
"""Relative names, swapped outputs and leaked descriptors of the metadata collector."""

import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import collect_installed_target as subject


class Base(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        previous = os.getcwd()
        os.chdir(self.root)
        self.addCleanup(os.chdir, previous)

    def refused(self, reason, function, *arguments):
        with self.assertRaises(subject.MetadataRefused) as caught:
            function(*arguments)
        self.assertEqual(str(caught.exception), reason)


class Sources(Base):
    def test_every_pinned_dependency_carries_a_complete_digest(self):
        for relative, digest in subject.DEPENDENCIES.items():
            self.assertRegex(digest, r"\A[0-9a-f]{64}\Z", relative)

    def test_relative_names_are_anchored_to_the_current_folder(self):
        (self.root / "sub").mkdir()
        (self.root / "sub" / "s").write_bytes(b"x")
        self.assertEqual(subject.retained_source("sub/s"), b"x")
        directory = subject.RetainedDirectory("sub")
        self.addCleanup(directory.close)
        directory.check()
        self.assertEqual(os.fstat(directory.fd).st_ino, (self.root / "sub").stat().st_ino)

    def test_a_missing_source_is_reported_as_missing(self):
        with self.assertRaises(FileNotFoundError):
            subject.retained_source(self.root / "absent")

    def test_a_held_descriptor_that_changes_is_refused(self):
        source = self.root / "s"
        source.write_bytes(b"x")
        real = os.fstat
        reads = []

        def fstat(descriptor):
            value = real(descriptor)
            if value.st_ino != source.stat().st_ino:
                return value
            reads.append(descriptor)
            if len(reads) < 2:
                return value
            fields = list(value)
            fields[6] += 1
            return os.stat_result(fields)

        with mock.patch.object(subject.os, "fstat", fstat):
            self.refused("source_changed", subject.retained_source, source)


class Output(Base):
    def output(self):
        output = subject.OwnedOutput(self.root / "out")
        self.addCleanup(output.close)
        return output

    def test_no_descriptor_outlives_a_write(self):
        output = self.output()
        before = set(os.listdir("/proc/self/fd"))
        output.write("observation.json", b"{}")
        self.assertEqual(set(os.listdir("/proc/self/fd")), before)

    def test_a_published_name_turned_into_a_link_is_refused(self):
        output = self.output()
        published = self.root / "out" / "observation.json"
        real = os.fstat
        seen = []

        def fstat(descriptor):
            if published.exists() and descriptor != output.fd:
                if real(descriptor).st_ino == published.stat().st_ino:
                    seen.append(descriptor)
                    if len(seen) == 2:
                        published.rename(published.with_name("moved"))
                        published.symlink_to("moved")
            return real(descriptor)

        with mock.patch.object(subject.os, "fstat", fstat):
            self.refused("output_changed", output.write, "observation.json", b"{}")

    def test_nothing_is_created_in_a_parent_that_was_moved_away(self):
        parent = self.root / "parent"
        parent.mkdir()
        real = subject.RetainedDirectory

        def retain(path):
            directory = real(path)
            parent.rename(self.root / "moved")
            parent.mkdir()
            return directory

        with mock.patch.object(subject, "RetainedDirectory", retain):
            with self.assertRaises(subject.MetadataRefused):
                subject.OwnedOutput(parent / "out")
        self.assertEqual(list((self.root / "moved").iterdir()), [])

    def test_an_output_replaced_while_it_is_opened_is_refused(self):
        real = os.open

        def opening(name, flags, *arguments, **options):
            descriptor = real(name, flags, *arguments, **options)
            if name == "out":
                (self.root / "out").rename(self.root / "moved")
                (self.root / "out").mkdir()
            return descriptor

        with mock.patch.object(subject.os, "open", opening):
            self.refused("output_replaced", subject.OwnedOutput, self.root / "out")


class Resolver(Base):
    def test_a_malformed_digest_is_refused_before_the_resolver_is_read(self):
        argv = ["x", "--source-root", "r", "--resolver", "absent", "--resolver-sha256", "A" * 64]
        argv += ["--output", "o"]
        with (
            mock.patch.object(subject.sys, "argv", argv),
            mock.patch.object(subject.sys, "platform", "darwin"),
            mock.patch.object(subject.sys, "version_info", (3, 13)),
        ):
            self.refused("resolver_source", subject.main)


if __name__ == "__main__":
    unittest.main()
