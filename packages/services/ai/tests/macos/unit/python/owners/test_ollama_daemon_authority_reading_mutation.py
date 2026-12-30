# packages/services/ai/tests/macos/unit/python/owners/test_ollama_daemon_authority_reading_mutation.py

"""Behavioural controls for reading the sealed daemon authority."""

import contextlib
import os
import signal
import stat
import unittest
from unittest.mock import patch

from mounted_tree import STAT_FIELDS, altered, shared_tree
from daemon_authority_support import AUTH, BOOTSTRAP, DEFERRED, Fixture, mask


class Reading(Fixture):
    def setUp(self):
        super().setUp()
        self.publish()
        # A leaked mask from one case must not become the next case's baseline.
        previous = signal.pthread_sigmask(signal.SIG_UNBLOCK, DEFERRED)
        self.addCleanup(signal.pthread_sigmask, signal.SIG_SETMASK, previous)
        self.directory = self.session.directory
        self.name = self.session.name
        self.files = (self.session.path, self.authority.path)
        self.opened = []
        actual = os.open

        def observed(path, *arguments, **options):
            descriptor = actual(path, *arguments, **options)
            self.opened.append((path, descriptor))
            return descriptor

        control = patch.object(os, "open", observed)
        control.start()
        self.addCleanup(control.stop)

    def read(self, **options):
        with shared_tree():
            return AUTH.read_pair(
                options.get("directory", self.directory),
                options.get("name", self.name),
                options.get("policy", self.policy),
                options.get("uid", os.geteuid()),
                progress=options.get("progress", lambda: None),
            )

    def refused(self, reason="session", **options):
        self.opened.clear()
        error = self.assert_refusal(reason, self.read, **options)
        self.assert_closed()
        return error

    def assert_closed(self):
        for _, descriptor in self.opened:
            with self.assertRaises(OSError):
                os.fstat(descriptor)

    def assert_read(self, result):
        session, authority = result
        self.assertEqual(session, self.data)
        self.assertEqual(
            authority, {"source_alias": self.proof, "listener": self.operation.listener}
        )

    def test_original_pair_is_read_and_every_descriptor_closed(self):
        self.assert_read(self.read(directory=str(self.directory)))
        self.assertEqual(
            [path for path, _ in self.opened],
            [self.directory, self.name, self.authority.name],
        )
        self.assert_closed()

    def test_invalid_arguments_open_nothing(self):
        for options in (
            {"name": None},
            {"name": self.name.encode()},
            {"name": self.authority.name},
            {"name": "daemon-" + "a" * 31 + ".json"},
            {"name": "daemon-" + "a" * 33 + ".json"},
            {"name": "daemon-" + "A" * 32 + ".json"},
            {"name": self.name + "x"},
            {"uid": float(os.geteuid())},
            {"uid": os.geteuid() + 1},
            {"progress": None},
        ):
            with self.subTest(options=options):
                self.refused(**options)
                self.assertEqual(self.opened, [])

    def test_directory_must_be_private_owned_and_genuine(self):
        self.directory.chmod(0o750)
        self.refused()
        self.assertEqual(len(self.opened), 1)
        self.directory.chmod(0o700)
        inode = self.directory.stat().st_ino
        actual = os.fstat
        for changes in ({"st_uid": os.geteuid() + 1}, {"st_mode": stat.S_IFREG | 0o700}):

            def fstat(descriptor, changes=changes):
                value = actual(descriptor)
                return altered(value, **changes) if value.st_ino == inode else value

            with self.subTest(changes=changes), patch.object(os, "fstat", fstat):
                self.refused()
                self.assertEqual(len(self.opened), 1)

    def test_symlinked_directory_and_files_are_not_followed(self):
        link = self.root / "link"
        link.symlink_to(self.directory)
        with self.assertRaises(OSError):
            self.read(directory=link)
        for path in self.files:
            moved = self.root / "moved"
            path.rename(moved)
            path.symlink_to(moved)
            with self.subTest(path=path.name), self.assertRaises(OSError):
                self.read()
            path.unlink()
            moved.rename(path)

    def test_directory_replaced_during_the_read_refuses(self):
        calls = []
        self.read(progress=lambda: calls.append(1))
        total, seen = len(calls), []

        def progress():
            seen.append(1)
            if len(seen) == total:
                self.directory.rename(self.root / "moved")
                self.directory.mkdir(mode=0o700)

        try:
            self.refused(progress=progress)
        finally:
            self.directory.rmdir()
            (self.root / "moved").rename(self.directory)

    def test_named_directory_must_be_the_held_one(self):
        actual = os.stat

        def named(path, *arguments, **options):
            value = actual(path, *arguments, **options)
            if path == self.directory:
                return altered(value, st_ino=value.st_ino + 1)
            return value

        with patch.object(os, "stat", named):
            self.refused()

    def test_both_files_must_be_private_single_linked_regular_files(self):
        actual, actual_named = os.fstat, os.stat
        for path in self.files:
            for mode in (0o400, 0o640, 0o700):
                path.chmod(mode)
                with self.subTest(path=path.name, mode=oct(mode)):
                    self.refused()
                path.chmod(0o600)
            os.link(path, self.root / "second")
            with self.subTest(path=path.name, links=2):
                self.refused()
            (self.root / "second").unlink()
            inode = path.stat().st_ino
            for changes in ({"st_uid": os.geteuid() + 1}, {"st_mode": stat.S_IFIFO | 0o600}):

                def shift(value, changes=changes, inode=inode):
                    return altered(value, **changes) if value.st_ino == inode else value

                with self.subTest(path=path.name, changes=changes):
                    with (
                        patch.object(os, "fstat", lambda fd: shift(actual(fd))),
                        patch.object(os, "stat", lambda p, **o: shift(actual_named(p, **o))),
                    ):
                        self.refused()
        self.assert_read(self.read())

    def test_empty_files_refuse_as_session_errors(self):
        for path in self.files:
            original = path.read_bytes()
            path.write_bytes(b"")
            with self.subTest(path=path.name):
                self.refused()
            path.write_bytes(original)

    def test_session_size_is_bounded_at_4096_bytes(self):
        body = self.session.path.read_bytes().rstrip()
        for size in (4096, 4097):
            wire = body + b" " * (size - len(body))
            self.session.path.write_bytes(wire)
            sealed = AUTH.POLICY.seal(
                {"source_alias": self.proof, "listener": self.operation.listener},
                wire,
                self.policy,
                os.geteuid(),
            )
            self.authority.path.write_bytes(sealed)
            with self.subTest(size=size):
                if size == 4096:
                    self.assert_read(self.read())
                else:
                    self.refused()

    def test_authority_size_is_bounded_by_the_policy(self):
        size = self.authority.path.stat().st_size
        self.assert_read(self.read(policy=self.make_policy(size)))
        self.refused(policy=self.make_policy(size - 1))

    def test_large_authority_is_read_in_bounded_ordered_chunks(self):
        wire = self.authority.path.read_bytes()
        self.authority.path.write_bytes(wire + b" " * 200000)
        sizes = []
        actual = os.pread

        def observed(descriptor, size, offset):
            sizes.append(size)
            return actual(descriptor, size, offset)

        with patch.object(os, "pread", observed):
            self.assert_read(self.read())
        size = self.authority.path.stat().st_size
        session = self.session.path.stat().st_size
        tail = [65536] * (size // 65536) + [size % 65536, 1]
        self.assertEqual(sizes[-len(tail) - 2 :], [session, 1] + tail)

    def test_progress_precedes_every_native_step(self):
        events = []
        opening, reading, naming = os.open, os.pread, os.stat

        def opened(*arguments, **options):
            events.append("open")
            return opening(*arguments, **options)

        def read(*arguments):
            events.append("read")
            return reading(*arguments)

        def named(*arguments, **options):
            # Before Python 3.13, the paths of the standard library call it as well.
            if options.get("follow_symlinks") is False:
                events.append("stat")
            return naming(*arguments, **options)

        with (
            patch.object(os, "open", opened),
            patch.object(os, "pread", read),
            patch.object(os, "stat", named),
        ):
            self.read(progress=lambda: events.append("progress"))
        one_file = ["progress", "open", "progress", "read", "progress", "read"]
        expected = ["progress", "open", "progress", "stat"] + one_file * 2
        expected += ["progress", "stat"] * 2 + ["progress", "stat"]
        self.assertEqual(events, expected)

    def test_one_byte_files_reach_authentication(self):
        for path in self.files:
            original = path.read_bytes()
            path.write_bytes(b"x")
            with self.subTest(path=path.name):
                # The envelope reader and the session parser each own a refusal type.
                with self.assertRaises((AUTH.POLICY.AuthorityRefusal, BOOTSTRAP.BootstrapRefusal)):
                    self.read()
            path.write_bytes(original)

    def test_file_as_the_directory_is_refused_by_the_open(self):
        with self.assertRaises(NotADirectoryError):
            self.read(directory=self.session.path)

    def test_fifo_in_place_of_a_file_refuses_without_blocking(self):
        def expired(number, frame):
            raise AssertionError("the read blocked on a FIFO")

        previous = signal.signal(signal.SIGALRM, expired)
        self.addCleanup(signal.signal, signal.SIGALRM, previous)
        self.addCleanup(signal.alarm, 0)
        for path in self.files:
            moved = self.root / "moved"
            path.rename(moved)
            os.mkfifo(path, 0o600)
            signal.alarm(5)
            with self.subTest(path=path.name):
                self.refused()
            path.unlink()
            moved.rename(path)

    def test_directory_swapped_for_a_link_to_itself_refuses(self):
        moved = self.root / "moved"

        def swap():
            self.directory.rename(moved)
            self.directory.symlink_to(moved)

        with self.after_authentication(swap):
            self.refused()

    def test_short_reads_are_accumulated(self):
        actual = os.pread
        with patch.object(os, "pread", lambda fd, size, at: actual(fd, min(size, 7), at)):
            self.assert_read(self.read())

    def test_truncation_and_growth_during_the_read_refuse(self):
        with patch.object(os, "pread", return_value=b""):
            self.refused()
        actual = os.pread

        def grown(descriptor, size, offset):
            return actual(descriptor, size, offset) or b"x"

        with patch.object(os, "pread", grown):
            self.refused()

    @contextlib.contextmanager
    def after_authentication(self, action):
        actual = AUTH.POLICY.authenticate

        def authenticate(*arguments):
            value = actual(*arguments)
            action()
            return value

        with patch.object(AUTH.POLICY, "authenticate", authenticate):
            yield

    def test_change_after_authentication_refuses(self):
        for path in self.files:
            with self.subTest(path=path.name):
                with self.after_authentication(lambda path=path: os.utime(path, ns=(1, 1))):
                    self.refused()

    def test_every_retained_identity_field_is_compared(self):
        actual_fstat, actual_stat = os.fstat, os.stat
        for path in self.files:
            inode = path.stat().st_ino
            for name in STAT_FIELDS:
                changed = []

                def shift(value, name=name, inode=inode, changed=changed):
                    if not changed or value.st_ino != inode:
                        return value
                    return altered(value, **{name: getattr(value, name) + 1})

                with self.subTest(path=path.name, field=name):
                    with (
                        patch.object(os, "fstat", lambda fd: shift(actual_fstat(fd))),
                        patch.object(os, "stat", lambda p, **o: shift(actual_stat(p, **o))),
                        self.after_authentication(lambda: changed.append(1)),
                    ):
                        self.refused()

    def test_replaced_name_is_compared_with_the_held_file(self):
        actual = os.stat
        for wanted in (self.name, self.authority.name):

            def named(path, wanted=wanted, **options):
                value = actual(path, **options)
                if path == wanted:
                    return altered(value, st_ino=value.st_ino + 1)
                return value

            with self.subTest(name=wanted), patch.object(os, "stat", named):
                self.refused()

    def test_cancellation_keeps_its_type_and_closes(self):
        def progress():
            if len(self.opened) == 3:
                raise KeyboardInterrupt

        with self.assertRaises(KeyboardInterrupt):
            self.read(progress=progress)
        self.assert_closed()

    def test_termination_signals_are_deferred_across_each_open(self):
        before = mask()
        observed = []
        opening = os.open

        def during(*arguments, **options):
            observed.append(mask())
            return opening(*arguments, **options)

        with patch.object(os, "open", during):
            self.read()
        self.assertEqual(len(observed), 3)
        for value in observed:
            self.assertTrue(DEFERRED <= value)
        self.assertEqual(mask(), before)

    def test_close_failures_attempt_every_descriptor_and_keep_the_first(self):
        actual = os.close
        errors = []

        def uncertain(descriptor):
            actual(descriptor)
            errors.append(OSError("uncertain"))
            raise errors[-1]

        with patch.object(os, "close", uncertain):
            with self.assertRaises(AUTH.ImageRefusal) as caught:
                self.read()
        error = caught.exception
        self.assertEqual(str(error), "operation")
        self.assertIsNone(error.primary)
        self.assertIs(error.cleanup, errors[0])
        self.assertEqual(len(errors), len(self.opened))

    def test_close_failure_keeps_the_primary_refusal(self):
        self.authority.path.chmod(0o640)
        actual = os.close

        def uncertain(descriptor):
            actual(descriptor)
            raise OSError("uncertain")

        with patch.object(os, "close", uncertain):
            with self.assertRaises(AUTH.ImageRefusal) as caught:
                self.read()
        self.assertEqual(str(caught.exception), "operation")
        self.assertEqual(str(caught.exception.primary), "session")
        self.assertIs(caught.exception.__cause__, caught.exception.primary)


if __name__ == "__main__":
    unittest.main()
