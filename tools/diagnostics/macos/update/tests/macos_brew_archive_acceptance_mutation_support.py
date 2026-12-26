# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_mutation_support.py
"""Shared fixtures of the mutation tests of macos_brew_archive_acceptance.py."""

import os
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import macos_brew_archive_acceptance as probe

done = subprocess.CompletedProcess


Refused = probe.AdmissionError


INT32 = 2**31


class Temporary(unittest.TestCase):
    """Give each test its own private folder and the Linux child codes macOS shares."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()

    def refuses(self, reason, function, *arguments, **options):
        with self.assertRaisesRegex(Refused, reason):
            function(*arguments, **options)


class Scripted:
    """Children whose run() answers from a callable and records every command."""

    def __init__(self, root, answer=None):
        self.root = root
        self.calls = []
        self.debt = []
        self.external_owned = []
        self.environment = {"PATH": "/base"}
        self.answer = answer or (lambda arguments, options: (0, "", ""))

    def run(self, arguments, **options):
        self.calls.append((list(arguments), options))
        code, stdout, stderr = self.answer(list(arguments), options)
        return done(arguments, code, stdout, stderr)


def terminal(**changes):
    """An unreaped child that exited 65 with no output."""
    packet = {
        "schema": 1,
        "si_pid": 5,
        "si_code": os.CLD_EXITED,
        "si_status": 65,
        "stdout_bytes": 0,
        "stderr_bytes": 0,
        "stdout_sha256": "a" * 64,
        "stderr_sha256": "b" * 64,
        "stderr_phase": "none",
        "stderr_osstatus": None,
        "capture_status": "available",
    }
    packet.update(changes)
    return packet


def sender(**changes):
    """A successful mode 1 send whose reply carried a readable error number."""
    packet = {
        "schema": 1,
        "mode": 1,
        "send_status": 0,
        "nonce_read_available": True,
        "nonce_read_status": 0,
        "nonce_size": 36,
        "nonce_match": True,
        "reply_type": 7,
        "error_read_available": True,
        "error_read_status": 0,
        "error_type": 0x6C6F6E67,
        "error_size": 4,
        "error_available": True,
        "error_number": -1708,
    }
    packet.update(changes)
    return packet


def unread_error(**changes):
    """A sender packet with no error parameter at all."""
    return sender(
        error_read_available=False,
        error_read_status=None,
        error_type=None,
        error_size=None,
        error_available=False,
        error_number=None,
        **changes,
    )


def group(pid=5, reaped=False):
    return SimpleNamespace(process=SimpleNamespace(pid=pid), reaped=reaped)


if __name__ == "__main__":
    unittest.main()
