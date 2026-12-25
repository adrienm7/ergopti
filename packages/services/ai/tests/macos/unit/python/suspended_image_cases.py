# ai/tests/macos/unit/python/suspended_image_cases.py
"""Shared cases of the suspended-image tests: one owner, or one session directory."""

import os
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from suspended_image_host import (
        Collaborator,
        Host,
        OsBoundary,
        altered,
        load_module,
        owner_path,
        private_root,
    )
finally:
    sys.path.pop(0)

RELAY = {"relay_upstream": "http://proxy.example:8080"}
ROUTE = "RELAY 40123 " + "0123456789abcdef" * 4
CLOSED = "OUTGOING_CLOSED 0"
RETIRED = "RETIRED 143 1 1 0 0 0 0"
FILE_FLAGS = os.O_RDWR | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC
DIRECTORY_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC


class OwnerCase(unittest.TestCase):
    def setUp(self):
        self.host = Host(self)

    def refuses(self, reason, call, *arguments, **keywords):
        with self.assertRaises(self.host.module.ImageRefusal) as caught:
            call(*arguments, **keywords)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception

    def bootstrap(self, **fields):
        return Collaborator(self.host, "bootstrap", fields)


# ================================


class SessionCase(unittest.TestCase):
    def setUp(self):
        previous = os.umask(0)
        self.addCleanup(os.umask, previous)
        self.module = load_module("suspended_image_session_under_test", owner_path())
        self.refusal = self.module.ImageRefusal
        self.os = self.module.os = OsBoundary()
        self.root = private_root(self.addCleanup)
        self.directory = self.root / "sessions"
        self.registered = []
        self.addCleanup(self.close_descriptors)

    def close_descriptors(self):
        for value in self.registered:
            for descriptor in (value._file_fd, value._directory_fd):
                if descriptor is not None:
                    os.close(descriptor)

    def acquire(self, data=None):
        with patch.object(self.module.secrets, "token_hex", lambda size: "0123456789abcdef" * 2):
            return self.module.EmptySession.acquire(
                self.directory, data or {"token": "secret"}, register=self.registered.append
            )

    def acquire_fresh(self):
        return self.module.EmptySession.acquire(self.directory, {}, register=self.registered.append)

    def sibling(self, session, purpose="network", register=None):
        return self.module.EmptySession.acquire_sibling(
            session, purpose, register=register or self.registered.append
        )

    def refuses(self, reason, call, *arguments, **keywords):
        with self.assertRaises(self.refusal) as caught:
            call(*arguments, **keywords)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception

    def override_fstat(self, position, **changes):
        """Replace fields of the position-th fstat call, or of all when None."""
        calls = []

        def fstat(descriptor):
            calls.append(descriptor)
            status = os.fstat(descriptor)
            return altered(status, **changes) if position in (None, len(calls)) else status

        self.os.fstat = fstat

    def spy_open(self):
        calls = []

        def spied(path, flags, mode=0o777, *, dir_fd=None):
            calls.append((path, flags, mode, dir_fd))
            return os.open(path, flags, mode, dir_fd=dir_fd)

        self.os.open = spied
        return calls


# ===============================
