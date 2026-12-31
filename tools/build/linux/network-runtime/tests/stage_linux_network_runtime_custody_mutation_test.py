# tools/build/linux/network-runtime/tests/stage_linux_network_runtime_custody_mutation_test.py
"""The owned AppDir root and the exclusive copy, against replacement and close faults.

Covers: Root, Retirement, Copy.
"""

import contextlib
import io
import os
import stat
import unittest
from unittest import mock

from stage_linux_network_runtime_mutation_support import PYTHON, STAGER, Base

CHANGED = "Owned native package root changed."
ACQUISITION = "Native packaging directory acquisition refused."
MOVED = "Native packaging destination changed during acquisition."


class Root(Base):
    def setUp(self):
        super().setUp()
        self.root = self.tmp / "app"
        self.root.mkdir()

    def replace_root(self):
        self.root.rename(self.tmp / "old")
        self.root.mkdir()

    def under_replaced_root(self, operation):
        """Swap the root inside its ownership, and require the operation to refuse."""
        with self.assertRaises(STAGER.RuntimeRefused), STAGER.owned_root(self.root):
            self.replace_root()
            self.refused(CHANGED, operation)

    def test_nothing_is_created_under_a_replaced_root(self):
        self.under_replaced_root(lambda: STAGER.destination_directory(self.root / "usr"))
        self.assertEqual(list(self.root.iterdir()), [])
        self.assertEqual(list((self.tmp / "old").iterdir()), [])

    def test_a_replaced_root_is_not_offered_for_inspection(self):
        self.under_replaced_root(STAGER.inspection_prefix)

    def test_no_command_is_started_under_a_replaced_root(self):
        marker = self.tmp / "ran"
        code = f"open({str(marker)!r}, 'w')"
        self.under_replaced_root(lambda: STAGER.run([PYTHON, "-c", code]))
        self.assertFalse(marker.exists())

    def test_a_command_inherits_the_owned_root(self):
        code = (
            "import os\n"
            "found = []\n"
            "for fd in range(3, 256):\n"
            "    try:\n"
            "        found.append(os.fstat(fd).st_ino)\n"
            "    except OSError:\n"
            "        pass\n"
            "print(*found)\n"
        )
        with STAGER.owned_root(self.root):
            inodes = STAGER.run([PYTHON, "-c", code]).split()
        self.assertIn(str(self.root.stat().st_ino), inodes)

    def test_a_missing_root_is_refused_and_never_created(self):
        absent = self.tmp / "absent"
        with self.assertRaises(STAGER.RuntimeRefused) as caught, STAGER.owned_root(absent):
            pass
        self.assertEqual(str(caught.exception), ACQUISITION)
        self.assertFalse(absent.exists())
        with self.assertRaises(STAGER.RuntimeRefused), STAGER.owned_root(self.root):
            self.root.rmdir()
            self.refused(ACQUISITION, STAGER.root_current)
        self.assertFalse(self.root.exists())

    def test_a_root_swapped_during_acquisition_never_reaches_the_body(self):
        real, swapped, ran = STAGER.directory_fd, [], []

        def acquire(path, **options):
            descriptor = real(path, **options)
            if not swapped:
                swapped.append(True)
                self.replace_root()
            return descriptor

        self.patch("directory_fd", acquire)
        with self.assertRaises(STAGER.RuntimeRefused) as caught, STAGER.owned_root(self.root):
            ran.append(True)
        self.assertEqual((str(caught.exception), ran), (CHANGED, []))

    def test_any_real_directory_name_is_accepted_with_exact_mode(self):
        previous = os.umask(0)
        self.addCleanup(os.umask, previous)
        made = self.tmp / "mutated" / "below"
        STAGER.destination_directory(made)
        self.assertEqual(stat.S_IMODE(made.stat().st_mode), 0o755)
        self.assertEqual(stat.S_IMODE(made.parent.stat().st_mode), 0o755)

    def test_a_source_spelled_through_a_missing_directory_is_not_accepted(self):
        source = self.file("s")
        with self.assertRaises(FileNotFoundError):
            STAGER.regular_source(f"{source.parent}/absent/../{source.name}")


class Retirement(Base):
    """A descriptor whose close is not acknowledged."""

    def failing_close(self, chosen=lambda target: True):
        real = os.close

        def close(descriptor):
            target = os.readlink(f"/proc/self/fd/{descriptor}")
            real(descriptor)
            if chosen(target):
                raise OSError("unacknowledged")

        return mock.patch.object(STAGER.os, "close", close)

    def stderr_of(self, operation):
        with contextlib.redirect_stderr(io.StringIO()) as written:
            operation()
        return written.getvalue()

    def test_directory_acquisition_keeps_its_own_refusal(self):
        written = self.stderr_of(
            lambda: self.refused_under_close(ACQUISITION, self.tmp / "absent/deeper")
        )
        self.assertEqual(
            written, "Native directory descriptor retirement refused; owned inputs retained.\n"
        )

    def refused_under_close(self, reason, path):
        # Only the descriptor held at the failure is left to retire.
        with self.failing_close(lambda target: target == str(self.tmp)):
            self.refused(reason, STAGER.directory_fd, path, create=False)

    def owned(self):
        root = self.tmp / "app"
        root.mkdir(exist_ok=True)
        return STAGER.owned_root(root)

    def unacknowledged_observation(self):
        """Refuse the close of every descriptor a fresh root observation opens."""
        real_acquire, real_close, observed = STAGER.directory_fd, os.close, []

        def acquire(path, **options):
            descriptor = real_acquire(path, **options)
            observed.append(descriptor)
            return descriptor

        def close(descriptor):
            real_close(descriptor)
            if descriptor in observed:
                observed.remove(descriptor)
                raise OSError("unacknowledged")

        return (
            mock.patch.object(STAGER, "directory_fd", acquire),
            mock.patch.object(STAGER.os, "close", close),
        )

    def test_a_root_observation_that_cannot_be_retired_refuses(self):
        def observe():
            with self.assertRaises(STAGER.RuntimeRefused), self.owned():
                acquiring, closing = self.unacknowledged_observation()
                with acquiring, closing:
                    self.refused("Native root observation retirement refused.", STAGER.root_current)
                    (self.tmp / "app").rename(self.tmp / "old")
                    (self.tmp / "app").mkdir()
                    self.refused(CHANGED, STAGER.root_current)

        self.assertEqual(
            self.stderr_of(observe),
            "Native root observation retirement refused; owned inputs retained.\n" * 2,
        )

    def leave_with_unacknowledged_root(self, body=None):
        """Own the root, then refuse the acknowledgment of its capability's close."""
        real = os.close
        retained = []

        def close(descriptor):
            real(descriptor)
            if retained and descriptor == retained[0]:
                retained.clear()
                raise OSError("unacknowledged")

        with mock.patch.object(STAGER.os, "close", close), self.owned():
            retained.append(STAGER._DESTINATION_ROOT["fd"])
            if body:
                raise body

    def test_the_owned_root_capability_that_cannot_be_retired_refuses(self):
        line = "Native package root retirement refused; owned inputs retained.\n"
        reason = "Native package root retirement refused."
        self.assertEqual(
            self.stderr_of(lambda: self.refused(reason, self.leave_with_unacknowledged_root)), line
        )

        def leave_with_error():
            with self.assertRaisesRegex(ValueError, "^body$"):
                self.leave_with_unacknowledged_root(ValueError("body"))

        self.assertEqual(self.stderr_of(leave_with_error), line)


class Copy(Base):
    def test_text_spellings_and_links_are_resolved_before_copying(self):
        source = self.file("s", b"abc")
        link = self.tmp / "l"
        link.symlink_to(source)
        owners = {}
        STAGER.copy_unique(str(link), str(self.tmp / "o/x"), owners)
        ((destination, entry),) = owners.items()
        self.assertEqual((destination, entry["source"]), (self.tmp / "o/x", source))
        self.assertEqual(destination.read_bytes(), b"abc")

    def test_the_mode_survives_a_restrictive_umask(self):
        source = self.file("s", mode=0o755)
        previous = os.umask(0o077)
        self.addCleanup(os.umask, previous)
        STAGER.copy_unique(source, self.tmp / "o/x", {})
        self.assertEqual(stat.S_IMODE((self.tmp / "o/x").stat().st_mode), 0o755)

    def replaced_during_copy(self, change):
        source = self.file("s", b"abc")
        destination = self.tmp / "d/x"
        real = os.fsync

        def fsync(descriptor):
            real(descriptor)
            change(destination)

        with mock.patch.object(STAGER.os, "fsync", fsync):
            self.refused(MOVED, STAGER.copy_unique, source, destination, {})

    def test_a_parent_turned_into_a_link_to_itself_is_refused(self):
        def change(destination):
            destination.parent.rename(self.tmp / "moved")
            destination.parent.symlink_to(self.tmp / "moved")

        self.replaced_during_copy(change)

    def test_an_output_turned_into_a_link_to_itself_is_refused(self):
        def change(destination):
            destination.rename(self.tmp / "moved-file")
            destination.symlink_to(self.tmp / "moved-file")

        self.replaced_during_copy(change)

    def test_a_recorded_output_reached_through_a_link_is_refused(self):
        """Stands for a file system that keeps the change time across a rename."""
        source = self.file("s", b"abc")
        destination = self.tmp / "o/x"
        owners = {}
        STAGER.copy_unique(source, destination, owners)
        destination.rename(self.tmp / "moved")
        destination.symlink_to(self.tmp / "moved")
        owners[destination]["output_signature"] = STAGER.copy_signature(destination.stat())
        self.refused(
            "Conflicting native packaging identity.",
            STAGER.copy_unique,
            source,
            destination,
            owners,
        )

    def test_a_source_turned_into_a_link_after_resolution_is_refused(self):
        source = self.file("s", b"abc")
        destination = self.tmp / "o/x"
        owners = {}
        STAGER.copy_unique(source, destination, owners)
        real = STAGER.regular_source

        def resolve_then_swap(path):
            resolved = real(path)
            resolved.rename(self.tmp / "moved")
            resolved.symlink_to(self.tmp / "moved")
            owners[destination]["source_signature"] = STAGER.copy_signature(resolved.stat())
            return resolved

        self.patch("regular_source", resolve_then_swap)
        self.refused(
            "Conflicting native packaging identity.",
            STAGER.copy_unique,
            source,
            destination,
            owners,
        )

    def test_a_failed_close_does_not_replace_the_copy_refusal(self):
        source = self.file("s", b"abc")
        destination = self.tmp / "o/x"
        real = os.close

        def close(descriptor):
            target = os.readlink(f"/proc/self/fd/{descriptor}")
            real(descriptor)
            if target == str(destination):
                raise OSError("unacknowledged")

        with (
            mock.patch.object(STAGER.os, "write", lambda descriptor, data: 0),
            mock.patch.object(STAGER.os, "close", close),
            contextlib.redirect_stderr(io.StringIO()),
        ):
            self.refused(
                "Native packaging write refused.", STAGER.copy_unique, source, destination, {}
            )

    def test_a_refusal_before_the_output_exists_reports_no_retirement_debt(self):
        source = self.file("s", mode=0o4755)
        with contextlib.redirect_stderr(io.StringIO()) as written:
            self.refused(
                "Native packaging source admission refused.",
                STAGER.copy_unique,
                source,
                self.tmp / "o/x",
                {},
            )
        self.assertEqual(written.getvalue(), "")


if __name__ == "__main__":
    unittest.main()
