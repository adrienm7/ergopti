# tools/build/remap-runtime/artifact/tests/remap_runtime_artifact_declarations_mutation_test.py
"""Edges of the unsigned snapshot custody: every refusal code, limit and recheck.

Covers: Declarations, Primitives, Reading.
"""

import dataclasses
import os
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from remap_runtime_artifact_mutation_support import (
    APP,
    Base,
    PRIMARY,
    SLUG,
    SOURCES,
    SUBJECT,
    write,
)


class Declarations(Base):
    def test_product_table_and_native_magics(self):
        self.assertEqual(
            SUBJECT._PRODUCTS,
            (
                ("core", SOURCES["core"], ("Runtime/" + APP + "-Remap-Core.app"), PRIMARY["core"]),
                (
                    "console",
                    SOURCES["console"],
                    ("Runtime/" + APP + "-Remap-Console.app"),
                    PRIMARY["console"],
                ),
                ("cli", SOURCES["cli"], ("Runtime/bin/" + SLUG + "_remap_cli"), "."),
            ),
        )
        # <mach-o/loader.h> and <mach-o/fat.h> magics, both byte orders.
        magics = (0xFEEDFACE, 0xFEEDFACF, 0xCAFEBABE, 0xCAFEBABF)
        expected = {m.to_bytes(4, order) for m in magics for order in ("big", "little")}
        self.assertEqual(SUBJECT._MACHO_MAGIC, expected)
        self.assertEqual(
            SUBJECT._NESTED_CODE,
            (".app", ".framework", ".xpc", ".appex", ".bundle", ".dylib", ".so"),
        )

    def test_records_are_frozen(self):
        for record in (
            SUBJECT.OwnerSnapshot(self.owner, (1,)),
            SUBJECT.DirectoryObservation(".", (1,), 0o755),
            SUBJECT.FileObservation(".", (1,), 0o644, b""),
            SUBJECT.ShippingSnapshot("cli", self.owner, (), self.owner, (), (), ()),
            SUBJECT.PreparationOutcome("s", self.owner, ("a", "b", "c"), False, False, False),
        ):
            with self.subTest(record=type(record).__name__):
                first = dataclasses.fields(record)[0].name
                with self.assertRaises(dataclasses.FrozenInstanceError):
                    setattr(record, first, None)
                self.assertFalse(hasattr(record, "__dict__"))


class Primitives(Base):
    def test_deadline_values(self):
        with patch.object(SUBJECT.time, "monotonic", return_value=10.0):
            SUBJECT._deadline(11)
            SUBJECT._deadline(10**20 - 1)
            for value in (10, 10.0, 0, -1, 10**20, "11", True, float("inf"), float("nan")):
                with self.subTest(value=value):
                    self.refused("deadline", lambda: SUBJECT._deadline(value))
        # Zero is not a deadline even on a clock that has not reached it.
        with patch.object(SUBJECT.time, "monotonic", return_value=-5.0):
            self.refused("deadline", lambda: SUBJECT._deadline(0))
            SUBJECT._deadline(0.5)

    def test_identity_fields(self):
        info = SimpleNamespace(
            st_dev=1,
            st_ino=2,
            st_uid=3,
            st_mode=4,
            st_nlink=5,
            st_size=6,
            st_mtime_ns=7,
            st_ctime_ns=8,
        )
        self.assertEqual(SUBJECT._identity(info), (1, 2, 3, 4, 5, 6, 7, 8))
        self.assertEqual(SUBJECT._stable(info), (1, 2, 3, 4))

    def test_relative_names(self):
        for good in ("a", "a/b", "é/ü", "x" * 255, "/".join(["y" * 204] * 5)):
            self.assertEqual(SUBJECT._relative(good), good)
        bad = (
            None,
            b"a",
            "",
            ".",
            "/a",
            "a//b",
            "a/",
            "./a",
            "a/../b",
            "..",
            "x" * 256,
            "é" * 128,
            "/".join(["y" * 204] * 5) + "y",
            "a\nb",
            "a\x7fb",
            "\x1f",
            "a\udcff",
        )
        for value in bad:
            with self.subTest(value=value):
                self.refused("unsafe_path", lambda: SUBJECT._relative(value))
        self.assertEqual(SUBJECT._relative("a b"), "a b")

    def test_bounds(self):
        SUBJECT._validate_bounds(0, 0, 0)
        for values in (
            (-1, 0, 0),
            (0, -1, 0),
            (0, 0, -1),
            (0, 0, 134217729),
            (2049, 0, 0),
            (0, 536870913, 0),
            (1.0, 0, 0),
            (0, 1.0, 0),
            (0, 0, 1.0),
        ):
            with self.subTest(values=values):
                self.refused("inventory", lambda: SUBJECT._validate_bounds(*values))

    def test_paths_must_be_canonical_and_owned(self):
        target = self.stage / SOURCES["cli"]
        self.assertEqual(SUBJECT._path(str(target))[0], target)
        link = self.owner / "link"
        link.symlink_to(target)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.owner)
        for value in (link, "stage", self.owner / "absent"):
            with self.subTest(value=value):
                self.refused("unsafe_path", lambda: SUBJECT._path(value))
        with patch.object(SUBJECT.os, "getuid", return_value=os.getuid() + 1):
            self.refused("unsafe_path", lambda: SUBJECT._path(target))

    def test_directory_modes(self):
        SUBJECT._directory(self.stage)
        SUBJECT._directory(self.stage, 0o755)
        self.refused("unsafe_path", lambda: SUBJECT._directory(self.stage, 0o700))
        self.refused("unsafe_path", lambda: SUBJECT._directory(self.stage / SOURCES["cli"]))
        for mode in (0o775, 0o757, 0o1755, 0o2755, 0o4755):
            self.stage.chmod(mode)
            with self.subTest(mode=mode):
                self.refused("unsafe_path", lambda: SUBJECT._directory(self.stage))

    def test_owner_must_be_private(self):
        self.assertEqual(self.stamp().path, self.owner)
        self.owner.chmod(0o755)
        self.refused("unsafe_path", self.stamp)
        self.owner.chmod(0o700)
        self.refused("deadline", lambda: SUBJECT.capture_owner(self.owner, 1))

    def test_current_owner(self):
        stamp = self.stamp()
        SUBJECT._current_owner(stamp, self.deadline)
        self.refused("inventory", lambda: SUBJECT._current_owner((stamp.path,), self.deadline))
        self.refused("deadline", lambda: SUBJECT._current_owner(stamp, 1))
        self.owner.chmod(0o755)
        self.refused("identity_changed", lambda: SUBJECT._current_owner(stamp, self.deadline))
        self.owner.chmod(0o700)
        other = SUBJECT.OwnerSnapshot(stamp.path, (0, 0, 0, 0))
        self.refused("identity_changed", lambda: SUBJECT._current_owner(other, self.deadline))
        with patch.object(
            SUBJECT, "capture_owner", side_effect=SUBJECT.ArtifactRefusal("deadline")
        ):
            self.refused("deadline", lambda: SUBJECT._current_owner(stamp, self.deadline))


class Reading(Base):
    def setUp(self):
        super().setUp()
        self.leaf = self.owner / "leaf"
        write(self.leaf, b"abcdef", 0o644)

    def read(self, expected=None, deadline=None):
        return SUBJECT._read(self.leaf, expected or self.leaf.lstat(), deadline or self.deadline)

    def test_reads_all_bytes_in_bounded_chunks(self):
        data = os.urandom(1024 * 1024 + 7)
        self.leaf.write_bytes(data)
        sizes = []
        actual = os.read

        def counted(descriptor, size):
            sizes.append(size)
            return actual(descriptor, size)

        with patch.object(SUBJECT.os, "read", side_effect=counted):
            self.assertEqual(self.read(), data)
        self.assertEqual(sizes, [1048576, 7, 1])

    def test_open_flags_forbid_following_and_blocking(self):
        opened = []
        actual = os.open

        def record(path, flags, *rest, **kwargs):
            opened.append(flags)
            return actual(path, flags, *rest, **kwargs)

        with patch.object(SUBJECT.os, "open", side_effect=record):
            self.read()
        self.assertEqual(opened[0] & os.O_ACCMODE, os.O_RDONLY)
        self.assertTrue(opened[0] & os.O_NOFOLLOW)
        self.assertTrue(opened[0] & os.O_NONBLOCK)

    def test_identity_and_length_changes(self):
        expected = self.leaf.lstat()
        self.leaf.write_bytes(b"abcdefg")
        self.refused("identity_changed", lambda: self.read(expected))
        with patch.object(SUBJECT.os, "read", return_value=b""):
            self.refused("identity_changed", self.read)
        with patch.object(SUBJECT.os, "read", return_value=b"abcdefg"):
            self.refused("identity_changed", self.read)

    def test_replacement_during_read(self):
        actual = os.read

        def swap(descriptor, size):
            data = actual(descriptor, size)
            if size == 1:
                other = self.owner / "other"
                write(other, b"abcdef", 0o644)
                os.replace(other, self.leaf)
            return data

        with patch.object(SUBJECT.os, "read", side_effect=swap):
            self.refused("identity_changed", self.read)

    def test_failures_and_single_close(self):
        expected = self.leaf.lstat()
        self.leaf.unlink()
        self.refused("consumer_failed", lambda: self.read(expected))
        write(self.leaf, b"abcdef", 0o644)
        closes = []
        actual = os.close

        def close(descriptor):
            closes.append(descriptor)
            actual(descriptor)
            raise OSError("unacknowledged")

        with patch.object(SUBJECT.os, "close", side_effect=close):
            self.refused("consumer_failed", self.read)
        self.assertEqual(len(closes), 1)
        closes.clear()
        with patch.object(SUBJECT.os, "close", side_effect=lambda fd: closes.append(actual(fd))):
            self.read()
        self.assertEqual(len(closes), 1)

    def test_deadline_is_checked_around_the_read(self):
        self.refused("deadline", lambda: self.read(deadline=1))
        for reads, size in ((2, 6), (3, 6)):
            clock = iter([0.0] * (reads - 1) + [100.0] * 10)
            with patch.object(SUBJECT.time, "monotonic", lambda: next(clock)):
                with self.subTest(expire=reads):
                    self.refused("deadline", lambda: self.read(deadline=50))


if __name__ == "__main__":
    unittest.main()
