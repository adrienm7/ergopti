# tools/build/remap-runtime/artifact/tests/remap_runtime_artifact_window_mutation_test.py
"""Changes made between two steps of the unsigned preparation.

Covers: Directories, Files.
"""

import os
import shutil
import stat
import unittest
from unittest.mock import patch

from remap_runtime_artifact_mutation_support import APP, SLUG, SUBJECT, PrepareFixture


class Window(PrepareFixture):
    """Act once on the real file system from inside one real system call."""

    def hook(self, name, chosen, before=None, after=None):
        real, done = getattr(os, name), []

        def call(*arguments, **options):
            hit = not done and chosen(*arguments, **options)
            if hit:
                done.append(True)
                if before:
                    before(*arguments)
            result = real(*arguments, **options)
            if hit and after:
                after(*arguments)
            return result

        patcher = patch.object(SUBJECT.os, name, call)
        patcher.start()
        self.addCleanup(patcher.stop)
        return done

    def target(self, descriptor):
        return os.readlink(f"/proc/self/fd/{descriptor}")

    def is_output(self, path, flags, *rest, **options):
        return bool(flags & os.O_EXCL)

    def change_stage(self, *arguments):
        (self.core / "Contents/Info.plist").write_bytes(b"other!\n")

    def impostor(self, directory):
        """Move a directory out of the root and leave an empty one in its place."""
        aside = self.owner / "aside"
        directory.rename(aside)
        directory.mkdir(mode=0o755)
        directory.chmod(0o755)
        return aside


class Directories(Window):
    def test_a_directory_replaced_before_it_is_pinned_is_left_untouched(self):
        runtime = self.root() / "Runtime"

        def swap(*arguments):
            self.impostor(runtime)
            runtime.chmod(0o700)

        self.hook("open", lambda path, *a, **k: str(path) == str(runtime), before=swap)
        self.refused("identity_changed", self.prepare)
        self.assertEqual(stat.S_IMODE(runtime.stat().st_mode), 0o700)

    def test_a_directory_replaced_after_it_is_widened_is_refused(self):
        runtime = self.root() / "Runtime"
        self.hook(
            "fchmod",
            lambda descriptor, mode: self.target(descriptor) == str(runtime),
            after=lambda *a: self.impostor(runtime),
        )
        self.refused("identity_changed", self.prepare)

    def test_a_parent_swapped_only_while_it_is_opened_receives_nothing(self):
        parent = self.root() / "Runtime/bin"
        opens = []

        def second_open(path, flags, *rest, **options):
            if str(path) == str(parent) and flags & os.O_DIRECTORY:
                opens.append(True)
            return len(opens) == 2

        real = os.open
        held = []

        def swap_open(path, flags, *rest, **options):
            if not held and second_open(path, flags):
                aside = self.impostor(parent)
                descriptor = real(path, flags, *rest, **options)
                held.append(os.open)
                parent.rename(self.owner / "impostor")
                aside.rename(parent)
                return descriptor
            return real(path, flags, *rest, **options)

        with patch.object(SUBJECT.os, "open", swap_open):
            self.refused("identity_changed", self.prepare)
        self.assertEqual(list((self.owner / "impostor").iterdir()), [])

    def test_a_stage_changed_while_a_parent_is_opened_creates_no_file(self):
        parent = self.root() / "Runtime/bin"
        opens = []

        def second(path, flags, *rest, **options):
            if str(path) == str(parent) and flags & os.O_DIRECTORY:
                opens.append(True)
            return len(opens) == 2

        self.hook("open", second, after=self.change_stage)
        self.refused("identity_changed", self.prepare)
        self.assertEqual(list(parent.iterdir()), [])


class Files(Window):
    def first_output(self):
        return self.root() / f"Runtime/{APP}-Remap-Console.app/Contents/Info.plist"

    def created(self, after):
        self.hook("open", self.is_output, after=after)

    def test_an_output_renamed_and_replaced_at_creation_receives_no_byte(self):
        def swap(*arguments):
            self.first_output().rename(self.owner / "moved")
            self.first_output().write_bytes(b"")

        self.created(swap)
        self.refused("identity_changed", self.prepare)
        self.assertEqual((self.owner / "moved").read_bytes(), b"")

    def test_a_stage_changed_at_creation_leaves_the_output_as_narrow_as_created(self):
        previous = os.umask(0o077)
        self.addCleanup(os.umask, previous)
        self.created(self.change_stage)
        self.refused("identity_changed", self.prepare)
        self.assertEqual(stat.S_IMODE(self.first_output().stat().st_mode), 0o600)

    def test_a_second_name_given_to_a_new_output_is_refused(self):
        self.created(lambda *a: os.link(self.first_output(), self.owner / "second-name"))
        self.refused("unsafe_path", self.prepare)

    def test_a_mode_that_could_not_be_applied_is_refused(self):
        previous = os.umask(0o077)
        self.addCleanup(os.umask, previous)
        real = os.fchmod

        def fchmod(descriptor, mode):
            if not self.target(descriptor).endswith("Info.plist"):
                real(descriptor, mode)

        with patch.object(SUBJECT.os, "fchmod", fchmod):
            self.refused("unsafe_path", self.prepare)

    def test_a_stage_changed_while_the_mode_is_applied_writes_no_byte(self):
        self.hook(
            "fchmod",
            lambda descriptor, mode: self.target(descriptor).endswith("Info.plist"),
            after=self.change_stage,
        )
        self.refused("identity_changed", self.prepare)
        self.assertEqual(self.first_output().read_bytes(), b"")

    def test_an_output_whose_mode_changed_during_the_write_is_refused(self):
        self.hook(
            "write",
            lambda *a: True,
            after=lambda descriptor, data: os.fchmod(descriptor, 0o600),
        )
        self.refused("identity_changed", self.prepare)

    def test_a_change_during_a_write_is_reported_before_the_output_is_reread(self):
        def change(descriptor, data):
            self.change_stage()
            self.first_output().unlink()

        self.hook("write", lambda *a: True, after=change)
        self.refused("identity_changed", self.prepare)

    def test_an_output_swapped_only_while_its_name_is_checked_is_refused(self):
        """The parent is swapped back before anything else looks at it."""
        parent = self.first_output().parent
        real, seen = SUBJECT._path, []

        def check(path):
            if str(path) == str(self.first_output()):
                seen.append(True)
                if len(seen) == 2:
                    aside = self.impostor(parent)
                    shutil.copy2(aside / "Info.plist", parent / "Info.plist")
                    answer = real(path)
                    shutil.rmtree(parent)
                    aside.rename(parent)
                    return answer
            return real(path)

        with patch.object(SUBJECT, "_path", check):
            self.refused("identity_changed", self.prepare)

    def test_the_write_never_reports_more_than_was_offered(self):
        big = b"b" * (1024 * 1024 + 8)
        (self.core / "Contents/big.bin").write_bytes(big)
        (self.core / "Contents/big.bin").chmod(0o644)
        real = os.write

        def claim(descriptor, data):
            real(descriptor, data)
            if len(data) == 1024 * 1024:
                return 1024 * 1024 + 1
            return len(data)

        with patch.object(SUBJECT.os, "write", claim):
            self.refused("consumer_failed", self.prepare)

    def test_after_a_short_write_only_the_rest_can_be_acknowledged(self):
        real, calls = os.write, []

        def claim(descriptor, data):
            calls.append(len(data))
            if len(calls) == 1:
                return real(descriptor, data[:2])
            written = real(descriptor, data)
            return written + 1 if len(calls) == 2 else written

        with patch.object(SUBJECT.os, "write", claim):
            self.refused("consumer_failed", self.prepare)

    def failing_open(self, chosen):
        def fail(*arguments):
            raise OSError("refused")

        self.hook("open", chosen, before=fail)
        self.refused("consumer_failed", self.prepare)

    def test_an_output_that_cannot_be_created_is_a_closed_refusal(self):
        self.failing_open(self.is_output)

    def test_a_parent_that_cannot_be_opened_is_a_closed_refusal(self):
        opens = []

        def second(path, flags, *rest, **options):
            if str(path).endswith("Runtime/bin") and flags & os.O_DIRECTORY:
                opens.append(True)
            return len(opens) == 2

        self.failing_open(second)

    def test_a_parent_close_that_is_not_acknowledged_refuses(self):
        opens = []

        def second(path, flags):
            if path.endswith("Runtime/bin") and flags & os.O_DIRECTORY:
                opens.append(True)
                return len(opens) == 2
            return False

        self.fail_close_of(second)
        self.assertEqual((self.root() / f"Runtime/bin/{SLUG}_remap_cli").stat().st_size, 10)


if __name__ == "__main__":
    unittest.main()
