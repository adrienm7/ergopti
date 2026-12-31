# tools/build/remap-runtime/tests/build/remap_runtime_build_inputs_mutation_test.py
"""Retained source inputs: bounds, names, incarnations and the one deadline.

Covers: Deadline, Names, Reads, Snapshot, Stage.
"""

import contextlib
import io
import os
import stat
import unittest
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, put, sha

MIB = 1024 * 1024


class Deadline(OwnedCase):
    def admitted(self, deadline, now):
        with patch.object(BUILD.time, "monotonic", lambda: now):
            BUILD.check_deadline(deadline)

    def test_the_bounds_of_a_deadline(self):
        for deadline, now in ((0.5, 0), (1, 0), (10**20 - 1, 0), (5, 4)):
            self.admitted(deadline, now)
        for deadline, now in ((0, -1), (-1, -2), (10**20, 0), (5, 5), (5, 6), (True, 0)):
            with self.subTest(deadline=deadline, now=now):
                self.refused(
                    "phase_deadline",
                    lambda: self.admitted(deadline, now),
                    "The single calibration deadline expired or is invalid",
                )


class Names(OwnedCase):
    def test_an_ordinary_relative_name_is_answered_unchanged(self):
        for name in ("a", "a/b.txt", "..a/b"):
            self.assertEqual(BUILD._relative(name), name)

    def test_a_name_that_is_not_text_is_refused(self):
        for name in (5, b"a", None, "", "a\0b"):
            with self.subTest(name=name):
                self.refused(
                    "unsafe_path", lambda: BUILD._relative(name), "Invalid relative input path"
                )

    def test_a_name_that_escapes_or_aliases_is_refused(self):
        for name in ("/etc/passwd", "a//b", "./a", "a/", "..", "../a", "a/../b"):
            with self.subTest(name=name):
                self.refused(
                    "unsafe_path",
                    lambda: BUILD._relative(name),
                    "Input path escapes or aliases its owner",
                )


class Reads(OwnedCase):
    def setUp(self):
        super().setUp()
        self.root = self.base / "root"
        self.file = self.root / "sub" / "file"
        put(self.file, b"12345", 0o644)

    def read(self, maximum=64, path=None, root=None):
        return BUILD._ordinary(path or self.file, root or self.root, maximum)

    def test_the_row_is_relative_and_accepts_text_paths(self):
        row = self.read(path=str(self.file), root=str(self.root))
        self.assertEqual((row.path, row.data), ("sub/file", b"12345"))
        self.assertEqual(row.identity, BUILD._identity(self.file.lstat()))

    def test_the_read_bound_is_exact(self):
        self.assertEqual(self.read(5).data, b"12345")
        self.refused("unsafe_path", lambda: self.read(4), "Input exceeds its fixed read bound")
        self.assertEqual(self.read(128 * MIB).data, b"12345")
        for maximum in (0, -1, 128 * MIB + 1, 64.0, True):
            with self.subTest(maximum=maximum):
                self.refused(
                    "unsafe_path",
                    lambda: self.read(maximum),
                    "Input read bound is not a fixed positive integer",
                )

    def test_a_one_byte_bound_reads_a_one_byte_file(self):
        self.file.write_bytes(b"1")
        self.assertEqual(self.read(1).data, b"1")

    def test_what_is_refused_names_the_reason(self):
        link = self.root / "link"
        link.symlink_to(self.file)
        outside = self.base / "outside"
        put(outside, b"x", 0o644)
        for path, message in (
            (self.root / "absent", "Input is unavailable"),
            (link, "Input redirects or escapes the exact source owner"),
            (outside, "Input redirects or escapes the exact source owner"),
            (self.file.parent, "Input is not an ordinary singly linked owned file"),
        ):
            with self.subTest(path=path.name):
                self.refused("unsafe_path", lambda: self.read(path=path), message)

    def test_a_file_replaced_before_it_is_opened_is_refused(self):
        real = BUILD.os.open

        def replacing(path, flags):
            other = self.base / "other"
            put(other, b"12345", 0o644)
            os.replace(other, self.file)
            return real(path, flags)

        with patch.object(BUILD.os, "open", replacing):
            self.refused(
                "source_identity",
                self.read,
                "Actually opened input differs from selected filesystem incarnation",
            )

    def changed_during_read(self, change):
        real = BUILD.os.fstat
        seen = []

        def fstat(descriptor):
            seen.append(descriptor)
            if len(seen) == 2:
                change()
            return real(descriptor)

        with patch.object(BUILD.os, "fstat", fstat):
            self.refused(
                "source_identity",
                self.read,
                "Retained descriptor or selected input changed during read",
            )

    def test_a_file_edited_or_replaced_during_the_read_is_refused(self):
        self.changed_during_read(lambda: self.file.write_bytes(b"123456"))
        self.setUp()

        def replace():
            other = self.base / "other"
            put(other, b"12345", 0o644)
            os.replace(other, self.file)

        self.changed_during_read(replace)

    def test_a_refused_descriptor_is_reported(self):
        def refused(path, flags):
            raise PermissionError(path)

        with patch.object(BUILD.os, "open", refused):
            self.refused("unsafe_path", self.read, "Retained input descriptor read refused")


class Clocked(OwnedCase):
    """A source root and a clock the test moves past the deadline."""

    def setUp(self):
        super().setUp()
        self.root = self.base / "root"
        put(self.root / "a", b"alpha", 0o644)
        put(self.root / "deep" / "er" / "b", b"beta", 0o644)
        self.expected = {"a": sha(b"alpha"), "deep/er/b": sha(b"beta")}
        self.now = 0.0
        clock = patch.object(BUILD.time, "monotonic", lambda: self.now)
        clock.start()
        self.addCleanup(clock.stop)

    def expire(self):
        self.now = 100.0

    def after(self, name, action, call=1):
        """Run `action` just after the `call`-th use of the module function `name`."""
        real = getattr(BUILD, name)
        seen = []

        def wrapped(*arguments, **options):
            value = real(*arguments, **options)
            seen.append(arguments)
            if len(seen) == call:
                action()
            return value

        return patch.object(BUILD, name, wrapped)

    def snapshot(self, expected=None, root=None):
        return BUILD.snapshot_inputs(
            root or self.root, self.expected if expected is None else expected, 10
        )


class Snapshot(Clocked):
    def test_the_rows_follow_the_expected_inventory(self):
        snapshot = self.snapshot(root=str(self.root))
        self.assertEqual(snapshot.root, self.root)
        self.assertEqual([row.path for row in snapshot.files], ["a", "deep/er/b"])

    def test_the_root_is_a_canonical_folder(self):
        link = self.base / "link"
        link.symlink_to(self.root)
        for root in (link, os.path.relpath(self.root), self.root / "a"):
            with self.subTest(root=str(root)):
                self.refused(
                    "unsafe_path",
                    lambda: self.snapshot(root=root),
                    "Source input root is not canonical",
                )

    def test_the_inventory_holds_one_to_512_entries(self):
        many = {}
        for number in range(513):
            put(self.root / "many" / str(number), b"x", 0o644)
            many["many/%d" % number] = sha(b"x")
        for expected in ({}, many, list(self.expected.items())):
            with self.subTest(count=len(expected)):
                self.refused(
                    "source_identity",
                    lambda: self.snapshot(expected),
                    "Input inventory is empty or unbounded",
                )
        del many["many/512"]
        self.assertEqual(len(self.snapshot(many).files), 512)

    def test_hashes_are_lowercase_sha256_text_and_must_match(self):
        for wanted in (None, sha(b"alpha").upper(), sha(b"alpha")[:-1]):
            with self.subTest(wanted=wanted):
                self.refused(
                    "source_identity",
                    lambda: self.snapshot({"a": wanted}),
                    "Expected source hash is not closed",
                )
        self.refused(
            "source_identity",
            lambda: self.snapshot({"a": sha(b"other")}),
            "Fixed source preimage changed",
        )

    def test_an_aliased_name_is_refused_before_it_is_read(self):
        self.refused(
            "unsafe_path",
            lambda: self.snapshot({"deep/../a": sha(b"alpha")}),
            "Input path escapes or aliases its owner",
        )

    def test_a_file_edited_after_it_was_hashed_is_refused(self):
        with self.after("_ordinary", lambda: (self.root / "a").write_bytes(b"edit"), 2):
            with contextlib.redirect_stderr(io.StringIO()):
                self.refused("source_identity", self.snapshot, "Retained source changed")

    def test_an_expired_deadline_is_answered_before_anything_is_looked_at(self):
        self.expire()
        self.refused("phase_deadline", lambda: self.snapshot(root=self.root / "a"))
        self.refused("phase_deadline", lambda: BUILD.current_inputs(object(), 10))

    def test_time_spent_on_the_root_stops_the_first_file(self):
        with self.after("_directory_identity", self.expire):
            self.refused("phase_deadline", lambda: self.snapshot({"gone": "0" * 64}))

    def test_current_inputs_stops_before_the_first_file_when_late(self):
        snapshot = self.snapshot()
        (self.root / "a").unlink()
        with self.after("_directory_identity", self.expire):
            self.refused("phase_deadline", lambda: BUILD.current_inputs(snapshot, 10))

    def test_current_inputs_is_late_when_the_last_read_was(self):
        snapshot = self.snapshot()
        with self.after("_ordinary", self.expire, 2):
            self.refused("phase_deadline", lambda: BUILD.current_inputs(snapshot, 10))

    def test_only_the_typed_snapshot_is_current(self):
        self.refused(
            "source_identity",
            lambda: BUILD.current_inputs(object(), 10),
            "Source snapshot is not private typed input",
        )

    def test_a_replaced_root_is_refused_even_with_the_same_files(self):
        snapshot = self.snapshot()
        self.root.chmod(0o711)
        self.refused(
            "source_identity",
            lambda: BUILD.current_inputs(snapshot, 10),
            "Source owner changed",
        )

    def test_an_edited_input_is_named_on_the_log(self):
        snapshot = self.snapshot()
        (self.root / "a").write_bytes(b"edit!")
        screen = io.StringIO()
        with contextlib.redirect_stderr(screen):
            self.refused("source_identity", lambda: BUILD.current_inputs(snapshot, 10))
        self.assertIn("retained source changed: a (", screen.getvalue())


class Stage(Clocked):
    def setUp(self):
        super().setUp()
        self.inputs = self.snapshot()

    @property
    def destination(self):
        return self.owner / "source-inputs"

    def staged(self):
        return [path for path in self.owner.glob(".input-staging-*/**/*") if path.is_file()]

    def stage(self, owner=None):
        return BUILD.stage_inputs(self.inputs, owner or self.owner, 10)

    def test_the_whole_tree_is_published_privately(self):
        self.assertEqual(self.stage(str(self.owner)), self.destination)
        self.assertEqual((self.destination / "deep" / "er" / "b").read_bytes(), b"beta")
        self.assertEqual(stat.S_IMODE((self.destination / "deep" / "er").stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(self.destination.stat().st_mode), 0o700)
        self.assertEqual([path.name for path in self.owner.iterdir()], ["source-inputs"])

    def test_the_owner_is_checked_before_anything_is_written(self):
        self.owner.chmod(0o755)
        self.refused("owner_mode", self.stage)
        self.assertEqual(list(self.owner.iterdir()), [])

    def test_an_existing_destination_is_refused_before_any_copy(self):
        for kind in ("folder", "dangling link"):
            with self.subTest(kind=kind):
                self.setUp()
                if kind == "folder":
                    self.destination.mkdir()
                else:
                    self.destination.symlink_to("nowhere")
                self.refused("unsafe_path", self.stage, "Staging destination exists")
                self.assertEqual([path.name for path in self.owner.iterdir()], ["source-inputs"])

    def test_an_input_edited_beforehand_leaves_the_owner_empty(self):
        (self.root / "a").write_bytes(b"edit!")
        with contextlib.redirect_stderr(io.StringIO()):
            self.refused("source_identity", self.stage)
        self.assertEqual(list(self.owner.iterdir()), [])

    def test_time_spent_naming_the_staging_stops_the_first_copy(self):
        real = BUILD.uuid.uuid4

        def slow():
            self.expire()
            return real()

        with patch.object(BUILD.uuid, "uuid4", slow):
            self.refused("phase_deadline", self.stage)
        self.assertEqual(self.staged(), [])

    def edited_during(self, name, call):
        edit = self.after(name, lambda: (self.root / "a").write_bytes(b"edit!"), call)
        with edit, contextlib.redirect_stderr(io.StringIO()):
            self.refused("source_identity", self.stage, "Retained source changed")

    def test_an_input_edited_during_the_copy_is_not_even_reserved(self):
        self.edited_during("_WRITE_EXCLUSIVE", 1)
        self.assertFalse(self.destination.exists())

    def test_an_input_edited_during_the_verification_is_not_published(self):
        # Two reads check the inputs before the copy, two after it, two verify it.
        self.edited_during("_ordinary", 5)
        self.assertEqual(list(self.destination.iterdir()), [])

    def test_an_input_edited_at_publication_is_refused(self):
        real = BUILD.os.rename

        def rename(source, target):
            real(source, target)
            (self.root / "a").write_bytes(b"edit!")

        with patch.object(BUILD.os, "rename", rename), contextlib.redirect_stderr(io.StringIO()):
            self.refused("source_identity", self.stage, "Retained source changed")

    def test_a_copy_that_differs_is_refused(self):
        with patch.object(BUILD, "_WRITE_EXCLUSIVE", lambda path, data: put(path, b"!", 0o600)):
            self.refused("source_identity", self.stage, "Detached staging bytes changed")
        self.assertFalse(self.destination.exists())

    def test_a_late_verification_reserves_nothing(self):
        with self.after("_ordinary", self.expire, 6):
            self.refused("phase_deadline", self.stage)
        self.assertFalse(self.destination.exists())

    def test_a_replaced_owner_is_refused(self):
        def replace():
            self.owner.rename(self.base / "old")
            self.owner.mkdir(mode=0o700)

        with self.after("_ordinary", replace, 6):
            with self.assertRaises((BUILD.BASE.NativeBuildError, OSError)) as caught:
                self.stage()
        self.assertEqual(getattr(caught.exception, "code", None), "owner_identity")
        self.assertFalse(self.destination.exists())

    def test_a_destination_taken_at_the_last_moment_is_refused(self):
        with self.after("_OWNER", self.destination.mkdir, 2):
            self.refused("unsafe_path", self.stage, "Exclusive staging publication refused")

    def test_a_reserved_destination_that_changes_is_refused(self):
        def fill():
            (self.destination / "foreign").write_bytes(b"x")

        with self.after("current_inputs", fill, 3):
            self.refused("owner_identity", self.stage, "Reserved publication directory changed")
        self.assertEqual([path.name for path in self.destination.iterdir()], ["foreign"])


if __name__ == "__main__":
    unittest.main()
