# tests/macos/unit/python/test_ollama_bootstrap_owner_mutation.py
"""Behavioural controls for the private network bootstrap file and its error mapping."""

import importlib.util
import json
import os
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE_ROOT = Path(
    os.environ.get("ERGOPTI_AI_SOURCE_ROOT") or Path(__file__).resolve().parents[4] / "src"
)


def load_subject():
    """The adapter names its shared policy by the mounted driver layout."""
    actual = importlib.util.spec_from_file_location
    subject = (SOURCE_ROOT / "macos/adapters/ollama_bootstrap_owner.py").resolve()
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
            specification = importlib.util.spec_from_file_location(
                "ollama_bootstrap_owner_mutation_subject",
                SOURCE_ROOT / "macos/adapters/ollama_bootstrap_owner.py",
            )
            module = importlib.util.module_from_spec(specification)
            specification.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = previous
    return module


BOOT = load_subject()
TOKEN = "12" * 32
CONTRACT = {
    "schema_version": 1,
    "maximum_metadata_bytes": 65536,
    "hmac_domain": "test-domain\n",
    "trust_environment": ["SSL_CERT_FILE"],
    "maximum_certificate_bytes": 1024,
    "maximum_certificate_files": 4,
}
PROXY = SimpleNamespace(
    maximum_bytes=256,
    system_lookup_environment_exclusions=("HTTP_PROXY",),
    bypass_order=("NO_PROXY",),
)
ENVIRONMENT = {"HTTP_PROXY": "http://proxy.invalid:3128", "SSL_CERT_FILE": "/anchor.pem"}


class Fixture(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.contract = self.root / "contract.json"
        self.contract.write_text(json.dumps(CONTRACT))
        environment = patch.dict(os.environ, ENVIRONMENT, clear=True)
        environment.start()
        self.addCleanup(environment.stop)
        self.policy = BOOT.BootstrapPolicy(self.contract, PROXY)

    def assert_refusal(self, reason, operation, *arguments, **options):
        with self.assertRaises(BOOT.ImageRefusal) as caught:
            operation(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception


class Mapping(Fixture):
    def test_policy_exposes_the_shared_attributes(self):
        self.assertEqual(self.policy.maximum_bytes, 65536)
        self.assertEqual(self.policy.names, ("HTTP_PROXY", "NO_PROXY", "SSL_CERT_FILE"))
        with self.assertRaises(AttributeError):
            _ = self.policy.absent

    def test_contract_refusals_use_the_native_type(self):
        for options in (
            {"contract_path": self.root / "absent"},
            {"contract_path": self.contract, "expected_contract_sha256": "0" * 64},
        ):
            error = self.assert_refusal(
                "policy",
                BOOT.BootstrapPolicy,
                options["contract_path"],
                PROXY,
                expected_contract_sha256=options.get("expected_contract_sha256"),
            )
            self.assertIsInstance(error.__cause__, BOOT.POLICY.BootstrapRefusal)

    def test_capture_passes_trust_and_timeout_through(self):
        for trusted, names in ((True, ["HTTP_PROXY", "SSL_CERT_FILE"]), (False, ["HTTP_PROXY"])):
            snapshot = self.policy.capture(5000, inherited_trust=trusted)
            self.assertIsInstance(snapshot, BOOT.NetworkSnapshot)
            self.assertEqual(snapshot.environment(), [[name, ENVIRONMENT[name]] for name in names])
        payload = self.policy.shared.authenticate(
            snapshot.authenticated_bytes(b"session", TOKEN), b"session", TOKEN
        )
        self.assertEqual(json.loads(payload)["idle_timeout_ms"], 5000)
        self.assertEqual(
            snapshot.store_fields(),
            {"store_mode": "default", "store_cwd": os.getcwd(), "models_path": "", "proxy_url": ""},
        )
        error = self.assert_refusal("policy", self.policy.capture, 0, inherited_trust=True)
        self.assertIsInstance(error.__cause__, BOOT.POLICY.BootstrapRefusal)

    def test_changed_environment_is_a_new_wrapped_snapshot(self):
        snapshot = self.policy.capture(5000, inherited_trust=False)
        changed = snapshot.with_environment({"HTTP_PROXY": None, "NO_PROXY": "localhost"})
        self.assertIsInstance(changed, BOOT.NetworkSnapshot)
        self.assertEqual(changed.environment(), [["NO_PROXY", "localhost"]])
        self.assertEqual(snapshot.environment(), [["HTTP_PROXY", ENVIRONMENT["HTTP_PROXY"]]])
        error = self.assert_refusal("policy", snapshot.with_environment, {"PATH": "/"})
        self.assertIsInstance(error.__cause__, BOOT.POLICY.BootstrapRefusal)

    def test_sealing_and_reading_refusals_are_mapped(self):
        snapshot = self.policy.capture(5000, inherited_trust=False)
        error = self.assert_refusal("session", snapshot.authenticated_bytes, b"session", "bad")
        self.assertIsInstance(error.__cause__, BOOT.POLICY.BootstrapRefusal)
        refusal = BOOT.POLICY.BootstrapRefusal("policy")
        with patch.object(snapshot.shared, "environment", side_effect=refusal):
            self.assertIs(self.assert_refusal("policy", snapshot.environment).__cause__, refusal)


class Release(Fixture):
    def setUp(self):
        super().setUp()
        self.checks = []
        self.operation = self.make_operation()
        self.session = BOOT.OWNER.EmptySession.acquire(
            self.root / "sessions", {"token": TOKEN}, register=self.keep
        )
        self.session.bind_operation(self.operation)
        self.session.release_key(self.operation)
        self.session_bytes = self.session.path.read_bytes()
        self.snapshot = self.policy.capture(5000, inherited_trust=False)
        self.bootstrap = BOOT.EmptyNetworkBootstrap.acquire(
            self.session, self.snapshot, register=self.keep
        )
        self.bootstrap.bind_operation(self.operation)
        self.checks.clear()

    def keep(self, value):
        self.addCleanup(self.discard, value)

    def discard(self, value):
        for descriptor in (value._file_fd, value._directory_fd):
            if descriptor is not None:
                os.close(descriptor)

    def make_operation(self):
        return SimpleNamespace(
            image_ready=True,
            physically_retired=False,
            relay=("route", 1),
            progress=lambda: None,
            recheck_source=lambda: self.checks.append("source"),
        )

    def release(self, operation=None):
        self.bootstrap.release_key(operation or self.operation)

    def assert_unwritten(self, reason, operation=None):
        self.assert_refusal(reason, self.release, operation)
        self.assertEqual(self.bootstrap.path.read_bytes(), b"")

    def assert_sealed(self, snapshot):
        self.assertEqual(
            self.bootstrap.path.read_bytes(),
            snapshot.authenticated_bytes(self.session_bytes, TOKEN),
        )

    def test_acquired_file_shares_the_session_nonce_and_describes_itself(self):
        name = "network-" + self.session.name[len("daemon-") :]
        self.assertEqual(self.bootstrap.path, self.session.directory / name)
        self.assertIsInstance(self.bootstrap, BOOT.EmptyNetworkBootstrap)
        self.assertIs(self.bootstrap.snapshot, self.snapshot)
        self.assertIsNone(self.bootstrap.relayed)
        status = self.bootstrap.path.stat()
        self.assertEqual(
            self.bootstrap.fields(),
            {
                "bootstrap_path": str(self.bootstrap.path),
                "bootstrap_device": str(status.st_dev),
                "bootstrap_inode": str(status.st_ino),
                **self.snapshot.store_fields(),
            },
        )

    def test_fields_refuse_a_tampered_file(self):
        self.bootstrap.path.chmod(0o640)
        self.assert_refusal("session", self.bootstrap.fields)

    def test_release_writes_the_authenticated_snapshot_durably(self):
        synced = []
        actual = os.fsync

        def fsync(descriptor):
            synced.append(os.fstat(descriptor).st_ino)
            actual(descriptor)

        with patch.object(os, "fsync", fsync):
            self.release()
        self.assert_sealed(self.snapshot)
        self.assertEqual(synced, [self.bootstrap.path.stat().st_ino])
        self.assertEqual(self.checks, ["source", "source"])

    def test_relay_answer_selects_the_written_snapshot(self):
        relayed = self.snapshot.with_environment({"HTTP_PROXY": "http://127.0.0.1:1"})
        answers = []
        self.bootstrap.relayed = lambda answer: answers.append(answer) or relayed
        self.release()
        self.assertEqual(answers, [("route", 1)])
        self.assert_sealed(relayed)

    def test_partial_writes_complete_with_progress_between_them(self):
        progress = []
        self.operation.progress = lambda: progress.append(1)
        actual = os.write
        with patch.object(os, "write", lambda fd, data: actual(fd, data[:1])):
            self.release()
        self.assert_sealed(self.snapshot)
        size = self.bootstrap.path.stat().st_size
        self.assertEqual(len(progress), size)

    def test_stalled_write_refuses(self):
        for result in (0, -1):
            with self.subTest(result=result), patch.object(os, "write", return_value=result):
                self.assert_unwritten("session")

    def test_release_happens_once(self):
        self.release()
        self.assert_refusal("state", self.release)
        self.assert_sealed(self.snapshot)

    def test_every_state_precondition_is_required(self):
        for name, value in (
            ("image_ready", False),
            ("image_ready", 1),
            ("physically_retired", True),
        ):
            previous = getattr(self.operation, name)
            setattr(self.operation, name, value)
            with self.subTest(name=name, value=value):
                self.assert_unwritten("state")
            setattr(self.operation, name, previous)
        written = self.session._written
        self.session._written = b""
        self.assert_unwritten("state")
        self.session._written = written
        self.release()

    def test_operation_must_own_both_files(self):
        other = self.make_operation()
        self.session._operation = other
        self.assert_unwritten("state")
        self.assert_unwritten("state", other)

    def test_tampered_bootstrap_or_session_refuses_before_writing(self):
        for path in (self.bootstrap.path, self.session.path):
            path.chmod(0o640)
            with self.subTest(path=path.name):
                self.assert_unwritten("session")
                self.assertEqual(self.checks, [])
            path.chmod(0o600)

    def test_source_is_checked_before_writing(self):
        def changed():
            raise BOOT.ImageRefusal("source")

        self.operation.recheck_source = changed
        self.assert_unwritten("source")

    def test_both_files_are_rechecked_after_writing(self):
        actual = os.fsync
        for path in (self.bootstrap.path, self.session.path):

            def tamper(descriptor, path=path):
                actual(descriptor)
                path.chmod(0o640)

            self.checks.clear()
            with self.subTest(path=path.name), patch.object(os, "fsync", tamper):
                self.assert_refusal("session", self.release)
                self.assertEqual(self.checks, ["source"])
            path.chmod(0o600)
            self.bootstrap._written = b""
            os.truncate(self.bootstrap.path, 0)
            os.lseek(self.bootstrap._file_fd, 0, os.SEEK_SET)

    def test_source_is_rechecked_after_writing(self):
        def changed():
            self.checks.append("source")
            if len(self.checks) == 2:
                raise BOOT.ImageRefusal("source")

        self.operation.recheck_source = changed
        self.assert_refusal("source", self.release)


if __name__ == "__main__":
    unittest.main()
