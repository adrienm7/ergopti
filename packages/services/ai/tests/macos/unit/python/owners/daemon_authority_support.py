# packages/services/ai/tests/macos/unit/python/owners/daemon_authority_support.py

"""Load the daemon authority and hold the fixture of its tests."""

import contextlib
import json
import os
from pathlib import Path
import signal
import tempfile
from types import SimpleNamespace
import unittest

from mounted_tree import SOURCE_ROOT, load, shared_tree


with shared_tree():
    AUTH = load(
        "ollama_daemon_authority_mutation_subject",
        SOURCE_ROOT / "macos/adapters/ollama_daemon_authority.py",
    )
    BOOTSTRAP = load(
        "ollama_daemon_authority_mutation_bootstrap",
        SOURCE_ROOT / "common/adapters/python/managed_ollama_bootstrap.py",
    )


DEFERRED = {signal.SIGINT, signal.SIGTERM, signal.SIGHUP}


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
