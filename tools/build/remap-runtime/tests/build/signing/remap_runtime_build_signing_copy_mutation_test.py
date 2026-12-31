# tools/build/remap-runtime/tests/build/signing/remap_runtime_build_signing_copy_mutation_test.py
"""The private copy that gets signed is written under its own watch.

Covers: Folders, Descriptors, Files.
"""

import os
from pathlib import Path
import shutil
import stat
import unittest
from unittest.mock import patch

from remap_runtime_build_signing_mutation_support import (
    BUILD,
    CLI,
    CORE,
    CORE_PRIMARY,
    CORE_RESOURCE,
    STAGED,
    SigningCase,
    put,
)


class Copying(SigningCase):
    """A fault injected into one system call of the signed copy."""

    def faulty(self, name, stand_in):
        patcher = patch.object(BUILD.os, name, stand_in(getattr(os, name)))
        self.addCleanup(patch.stopall)
        return patcher.start

    def inside(self, descriptor, relative):
        """Whether an open descriptor is that member of the signed copy."""
        try:
            return os.readlink("/proc/self/fd/%d" % descriptor) == str(self.tree / relative)
        except OSError:
            return False

    def copy_refused(self, name, stand_in, code="signed_inventory"):
        result = self.refused(code, before=self.faulty(name, stand_in))
        patch.stopall()
        self.assertEqual(self.calls, [], "nothing is signed")
        self.assertEqual(result.preparation.status, "prepared_unsigned_snapshot")


class Folders(Copying):
    def test_a_folder_swapped_before_it_is_opened_is_refused(self):
        def stand_in(usual):
            def opening(path, flags, *rest, **keywords):
                if Path(path) == self.tree / "Runtime/bin" and flags & os.O_DIRECTORY:
                    os.rename(path, self.base / "swapped")
                    os.mkdir(path, 0o700)
                return usual(path, flags, *rest, **keywords)

            return opening

        self.copy_refused("open", stand_in)

    def test_a_folder_that_keeps_its_private_mode_is_refused(self):
        def stand_in(usual):
            def changing(descriptor, mode):
                if not self.inside(descriptor, "Runtime/bin"):
                    usual(descriptor, mode)

            return changing

        self.copy_refused("fchmod", stand_in)

    def test_a_folder_swapped_while_its_mode_is_set_is_refused(self):
        def stand_in(usual):
            def changing(descriptor, mode):
                usual(descriptor, mode)
                if self.inside(descriptor, "Runtime/bin"):
                    path = self.tree / "Runtime/bin"
                    path.rename(self.base / "swapped")
                    path.mkdir(mode=0o755)
                    path.chmod(0o755)

            return changing

        self.copy_refused("fchmod", stand_in)


class Descriptors(Copying):
    def test_the_copy_leaves_no_descriptor_open(self):
        counts = []
        self.hooks["signing_identity"] = lambda: counts.append(len(os.listdir("/proc/self/fd")))
        before = len(os.listdir("/proc/self/fd"))
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)
        self.assertEqual(counts, [before])


class Files(Copying):
    def writing(self, relative, act):
        def stand_in(usual):
            def write(descriptor, data):
                if not self.inside(descriptor, relative):
                    return usual(descriptor, data)
                return act(usual, descriptor, data)

            return write

        return stand_in

    def test_short_writes_are_continued_until_the_file_is_whole(self):
        start = self.faulty(
            "write",
            self.writing(CORE_PRIMARY, lambda usual, fd, data: usual(fd, data[:100])),
        )
        self.assertEqual(self.sign(before=start).signing.status, "prepared_signed_snapshot")

    def test_an_impossible_write_count_is_refused(self):
        def nothing_once():
            answered = []

            def act(usual, descriptor, data):
                if not answered:
                    answered.append(True)
                    return 0
                return usual(descriptor, data)

            return act

        def more_than_the_rest(usual, descriptor, data):
            if len(data) > 100:
                return usual(descriptor, data[:100])
            usual(descriptor, data)
            return len(data) + 1

        for name, act in (
            ("nothing", nothing_once()),
            ("more than asked", lambda usual, fd, data: len(data) + 1),
            ("more than the rest", more_than_the_rest),
        ):
            with self.subTest(name=name):
                self.setUp()
                put(self.stage / STAGED["core"] / CORE_RESOURCE[len(CORE) + 1 :], b"r" * 150, 0o644)
                self.copy_refused("write", self.writing(CORE_RESOURCE, act))

    def test_large_members_are_written_in_bounded_pieces(self):
        pieces = []

        def act(usual, descriptor, data):
            pieces.append(len(data))
            return usual(descriptor, data)

        put(
            self.stage / STAGED["core"] / CORE_RESOURCE[len(CORE) + 1 :],
            b"r" * 70000,
            0o644,
        )
        start = self.faulty("write", self.writing(CORE_RESOURCE, act))
        self.assertEqual(self.sign(before=start).signing.status, "prepared_signed_snapshot")
        self.assertEqual(pieces, [65536, 70000 - 65536])

    def test_a_copy_that_changes_under_the_writer_is_refused(self):
        def longer(usual, descriptor, data):
            count = usual(descriptor, data)
            os.pwrite(descriptor, b"+", len(data))
            return count

        def replaced(usual, descriptor, data):
            count = usual(descriptor, data)
            self.replace_file(self.tree / CLI)
            return count

        def reopened(usual, descriptor, data):
            count = usual(descriptor, data)
            os.fchmod(descriptor, 0o600)
            return count

        for act in (longer, replaced, reopened):
            with self.subTest(act=act.__name__):
                self.setUp()
                self.copy_refused("write", self.writing(CLI, act))

    def test_a_copy_that_is_linked_or_replaced_at_creation_is_refused(self):
        for name in ("linked", "replaced"):
            with self.subTest(name=name):
                self.setUp()

                def stand_in(usual, name=name):
                    def changing(descriptor, mode):
                        usual(descriptor, mode)
                        if not self.inside(descriptor, CLI):
                            return
                        if name == "linked":
                            os.link(self.tree / CLI, self.base / "second")
                        else:
                            self.replace_file(self.tree / CLI)

                    return changing

                self.copy_refused("fchmod", stand_in)
                self.assertEqual((self.tree / CLI).stat().st_size, 0, "nothing was written")

    def test_a_folder_that_moves_between_two_files_is_refused(self):
        def swap(target):
            def act(usual, descriptor, data):
                count = usual(descriptor, data)
                moved = self.base / "moved"
                if not moved.exists():
                    mode = stat.S_IMODE(target().stat().st_mode)
                    target().rename(moved)
                    shutil.copytree(moved, target(), copy_function=os.link)
                    target().chmod(mode)
                    shutil.rmtree(moved)
                    moved.mkdir()
                return count

            return act

        first = CORE + "/Contents/Info.plist"
        for name, target in (
            ("the root", lambda: self.tree),
            ("a later folder", lambda: self.tree / "Runtime/bin"),
        ):
            with self.subTest(name=name):
                self.setUp()
                self.copy_refused("write", self.writing(first, swap(target)))


if __name__ == "__main__":
    unittest.main()
