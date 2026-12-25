# packages/services/ai/tests/macos/unit/python/owners/test_ollama_daemon_authority_mutation.py

"""Behavioural controls for publishing the sealed daemon authority."""

import os
import unittest
from unittest.mock import patch

from daemon_authority_support import AUTH, Fixture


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


if __name__ == "__main__":
    unittest.main()
