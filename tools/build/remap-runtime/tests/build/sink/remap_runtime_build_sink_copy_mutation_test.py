# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_copy_mutation_test.py
"""The private copy stops at the very next member once something moved.

A refusal that only came after the whole copy would leave a complete tree built
from a retired source, so each case counts what was written before refusing.

Covers: Folders, Files.
"""

import errno
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, CLI, SigningCase


class Copy(SigningCase):
    def written(self, folders=False):
        if not self.tree.is_dir():
            return []
        return [path for path in self.tree.rglob("*") if path.is_dir() == folders]

    def patched(self, name, replacement):
        patcher = patch.object(BUILD.os, name, replacement)
        self.addCleanup(patcher.stop)
        patcher.start()

    def after_the_first(self, change, folders=False):
        """Apply a change once the first folder, or the first file, is complete."""
        close, done = BUILD.os.close, []

        def closing(descriptor):
            close(descriptor)
            if not done and len(self.written(folders)) == 1:
                done.append(descriptor)
                change()

        self.patched("close", closing)

    def stopped(self, code, folders=False):
        self.refused(code)
        self.assertEqual(len(self.written(folders)), 1)
        self.assertEqual(self.calls, [])

    def edit_input(self):
        (self.source_root / "input.txt").write_bytes(b"edited")

    def edit_unsigned_copy(self):
        (self.owner / ".unsigned-runtime-preparation" / CLI).write_bytes(b"other program")


class Folders(Copy):
    def test_no_second_folder_once_a_compilation_input_changed(self):
        self.after_the_first(self.edit_input, folders=True)
        self.stopped("source_identity", folders=True)

    def test_no_second_folder_once_the_unsigned_copy_changed(self):
        self.after_the_first(self.edit_unsigned_copy, folders=True)
        self.stopped("identity_changed", folders=True)

    def test_a_folder_exchanged_before_it_is_opened_is_never_adopted(self):
        real, done = BUILD.os.open, []

        def opening(path, *arguments, **keywords):
            if not done and self.tree in getattr(path, "parents", ()) and path.is_dir():
                done.append(path)
                # An empty folder of the same name, under a new inode.
                path.rename(self.base / "exchanged")
                path.mkdir(mode=0o700)
            return real(path, *arguments, **keywords)

        self.patched("open", opening)
        self.refused("signed_inventory")
        self.assertEqual(len(self.written(folders=True)), 1)
        self.assertEqual(self.calls, [])

    def test_no_file_is_copied_into_folders_that_stay_private(self):
        fchmod = BUILD.os.fchmod

        def keeping(descriptor, mode):
            opened = BUILD.os.fstat(descriptor).st_ino
            # Only folders of the signed tree; the unsigned copy keeps its modes.
            if not any(path.lstat().st_ino == opened for path in self.written(folders=True)):
                fchmod(descriptor, mode)

        self.patched("fchmod", keeping)
        self.refused("signed_inventory")
        self.assertEqual(self.written(), [])

    def test_a_tree_the_disk_refuses_is_a_collision(self):
        mkdir = BUILD.os.mkdir

        def full(path, *arguments, **keywords):
            if str(path) == str(self.tree):
                raise OSError(errno.ENOSPC, "no space left")
            return mkdir(path, *arguments, **keywords)

        self.patched("mkdir", full)
        self.refused("signed_collision")
        self.assertEqual(self.calls, [])


class Files(Copy):
    def test_no_second_file_once_a_compilation_input_changed(self):
        self.after_the_first(self.edit_input)
        self.stopped("source_identity")

    def test_no_second_file_once_the_unsigned_copy_changed(self):
        self.after_the_first(self.edit_unsigned_copy)
        self.stopped("identity_changed")

    def test_no_second_file_once_the_tree_root_was_exchanged(self):
        def exchange():
            old = self.tree.rename(self.base / "old-root")
            self.tree.mkdir(mode=0o700)
            for member in list(old.iterdir()):
                member.rename(self.tree / member.name)

        self.after_the_first(exchange)
        self.stopped("signed_inventory")

    def test_no_second_file_once_any_copied_folder_was_exchanged(self):
        def exchange():
            # A leaf folder that holds no file yet, so the count stays exact.
            folder = next(
                path
                for path in sorted(self.written(folders=True), reverse=True)
                if not any(path.iterdir())
            )
            folder.rename(self.base / "old-folder")
            folder.mkdir(mode=0o755)
            folder.chmod(0o755)

        self.after_the_first(exchange)
        self.stopped("signed_inventory")


if __name__ == "__main__":
    unittest.main()
