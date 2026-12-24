# tests/macos/unit/python/test_ollama_daemon_authority_mutation.py
"""Behavioural controls for publishing and reading the sealed daemon authority."""

import contextlib
import importlib.util
import json
import os
from pathlib import Path
import signal
import stat
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE_ROOT = Path(
    os.environ.get("ERGOPTI_AI_SOURCE_ROOT") or Path(__file__).resolve().parents[4] / "src"
)


@contextlib.contextmanager
def shared_tree():
    """The adapter names its shared policies by the mounted driver layout."""
    actual = importlib.util.spec_from_file_location
    subject = (SOURCE_ROOT / "macos/adapters/ollama_daemon_authority.py").resolve()
    mounted = subject.parents[3] / "_shared/ai/adapters/python"

    def locate(name, location, *arguments, **options):
        location = Path(location)
        if location.parent == mounted:
            location = SOURCE_ROOT / "common/adapters/python" / location.name
        return actual(name, location, *arguments, **options)

    previous = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        with patch.object(importlib.util, "spec_from_file_location", locate):
            yield
    finally:
        sys.dont_write_bytecode = previous


def load(name, path):
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(module)
    return module


with shared_tree():
    AUTH = load(
        "ollama_daemon_authority_mutation_subject",
        SOURCE_ROOT / "macos/adapters/ollama_daemon_authority.py",
    )
    BOOTSTRAP = load(
        "ollama_daemon_authority_mutation_bootstrap",
        SOURCE_ROOT / "common/adapters/python/managed_ollama_bootstrap.py",
    )

STAT_FIELDS = (
    "st_dev",
    "st_ino",
    "st_uid",
    "st_mode",
    "st_nlink",
    "st_size",
    "st_mtime_ns",
    "st_ctime_ns",
)
DEFERRED = {signal.SIGINT, signal.SIGTERM, signal.SIGHUP}


def altered(value, **changes):
    fields = {name: getattr(value, name) for name in STAT_FIELDS}
    fields.update(changes)
    return SimpleNamespace(**fields)


def mask():
    return signal.pthread_sigmask(signal.SIG_BLOCK, set())


class Fixture(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.checks = []
        self.policy = self.make_policy()
        self.data = {
            "version": 1,
            "token": "12" * 32,
            "source_commit": "ab" * 20,
            "asset_sha256": "cd" * 32,
            "binary_sha256": "ef" * 32,
            "device": "5",
            "inode": "6",
            "port": "11434",
        }
        self.proof = {"version": 1, "nonce": "a0" * 16, "binary_sha256": "ef" * 32}
        for stem in ("directory", "ancestor", "lease"):
            self.proof[stem + "_device"] = "1"
            self.proof[stem + "_inode"] = "2"
        self.operation = self.make_operation()
        self.session = AUTH.OWNER.EmptySession.acquire(
            self.root / "sessions", self.data, register=self.keep
        )
        self.session.bind_operation(self.operation)
        self.session.release_key(self.operation)
        self.authority = AUTH.DaemonAuthority.acquire(self.session, register=self.keep)
        self.authority.bind_operation(self.operation)
        self.checks.clear()
        self.alias = SimpleNamespace(
            _operation=self.operation, proof=self.proof, context=self.context
        )

    def make_policy(self, maximum=1000000):
        path = self.root / f"contract-{maximum}.json"
        path.write_text(
            json.dumps(
                {
                    "schema_version": 1,
                    "maximum_metadata_bytes": maximum,
                    "hmac_domain": "test-domain\n",
                    "trust_environment": ["SSL_CERT_FILE"],
                    "maximum_certificate_bytes": 1024,
                    "maximum_certificate_files": 4,
                }
            )
        )
        proxy = SimpleNamespace(
            maximum_bytes=256, system_lookup_environment_exclusions=(), bypass_order=()
        )
        return BOOTSTRAP.BootstrapPolicy(path, proxy)

    def make_operation(self):
        return SimpleNamespace(
            image_ready=True,
            active=True,
            physically_retired=False,
            progress=lambda: None,
            recheck_source=lambda: self.checks.append("source"),
            listener={
                "pid": 7,
                "uid": os.geteuid(),
                "start_seconds": "8",
                "start_microseconds": "9",
                "device": "5",
                "inode": "6",
            },
        )

    @contextlib.contextmanager
    def context(self):
        self.checks.append("enter")
        yield
        self.checks.append("exit")

    def keep(self, value):
        self.addCleanup(self.discard, value)

    def discard(self, value):
        for descriptor in (value._file_fd, value._directory_fd):
            if descriptor is not None:
                os.close(descriptor)

    def publish(self, operation=None):
        self.authority.publish(operation or self.operation, self.alias, self.policy)

    def assert_refusal(self, reason, operation, *arguments, **options):
        with self.assertRaises(AUTH.ImageRefusal) as caught:
            operation(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception


class Publication(Fixture):
    def assert_unwritten(self, reason, operation=None):
        self.assert_refusal(reason, self.publish, operation)
        self.assertEqual(self.authority.path.read_bytes(), b"")

    def test_acquired_file_is_the_same_nonce_source_sibling(self):
        name = "source-" + self.session.name[len("daemon-") :]
        self.assertEqual(self.authority.path, self.session.directory / name)
        self.assertIsInstance(self.authority, AUTH.DaemonAuthority)

    def test_published_bytes_authenticate_to_the_alias_and_listener(self):
        synced = []
        actual = os.fsync

        def fsync(descriptor):
            synced.append(os.fstat(descriptor).st_ino)
            actual(descriptor)

        with patch.object(os, "fsync", fsync):
            self.publish()
        received = AUTH.POLICY.authenticate(
            self.authority.path.read_bytes(),
            self.session.path.read_bytes(),
            self.policy,
            os.geteuid(),
        )
        self.assertEqual(
            received, {"source_alias": self.proof, "listener": self.operation.listener}
        )
        self.assertEqual(synced, [self.authority.path.stat().st_ino])
        self.assertEqual(self.checks, ["source", "enter", "exit", "source"])

    def test_partial_writes_complete(self):
        progress = []
        self.operation.progress = lambda: progress.append(1)
        actual = os.write
        with patch.object(os, "write", lambda fd, data: actual(fd, data[:1])):
            self.publish()
        wire = self.authority.path.read_bytes()
        self.assertEqual(self.authority._written, wire)
        self.assertEqual(len(progress), len(wire))
        self.authority.validate()

    def test_stalled_write_refuses(self):
        for result in (0, -1):
            with self.subTest(result=result), patch.object(os, "write", return_value=result):
                self.assert_unwritten("session")

    def test_publication_happens_once(self):
        self.publish()
        wire = self.authority.path.read_bytes()
        self.assert_refusal("state", self.publish)
        self.assertEqual(self.authority.path.read_bytes(), wire)

    def test_every_state_precondition_is_required(self):
        for name, value in (
            ("image_ready", False),
            ("image_ready", 1),
            ("active", False),
            ("active", 1),
            ("physically_retired", True),
            ("_retirement_started", True),
        ):
            previous = getattr(self.operation, name, False)
            setattr(self.operation, name, value)
            with self.subTest(name=name, value=value):
                self.assert_unwritten("state")
            setattr(self.operation, name, previous)
        written = self.session._written
        self.session._written = b""
        self.assert_unwritten("state")
        self.session._written = written
        self.alias._operation = self.make_operation()
        self.assert_unwritten("state")

    def test_operation_must_own_session_and_authority(self):
        other = self.make_operation()
        self.session._operation = other
        self.assert_unwritten("state")
        self.alias._operation = other
        self.assert_unwritten("state", other)

    def test_source_and_both_files_are_checked_before_the_alias(self):
        for path in (self.session.path, self.authority.path):
            path.chmod(0o640)
            self.checks.clear()
            with self.subTest(path=path.name):
                self.assert_unwritten("session")
                self.assertEqual(self.checks, ["source"])
            path.chmod(0o600)

    def test_both_files_are_rechecked_after_writing(self):
        actual = os.fsync
        for path in (self.authority.path, self.session.path):

            def tamper(descriptor, path=path):
                actual(descriptor)
                path.chmod(0o640)

            self.checks.clear()
            with self.subTest(path=path.name), patch.object(os, "fsync", tamper):
                self.assert_refusal("session", self.publish)
                self.assertEqual(self.checks, ["source", "enter", "exit"])
            path.chmod(0o600)
            self.authority._written = b""
            os.truncate(self.authority.path, 0)
            os.lseek(self.authority._file_fd, 0, os.SEEK_SET)

    def test_source_is_rechecked_after_writing(self):
        def changed():
            self.checks.append("source")
            if self.checks.count("source") == 2:
                raise AUTH.ImageRefusal("source")

        self.operation.recheck_source = changed
        self.assert_refusal("source", self.publish)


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
