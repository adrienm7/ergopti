# packages/services/ai/tests/common/integration/python/test_managed_ollama_shared_boundaries_mutation.py

"""Pin refusal reasons, refusal order and identities of the shared Ollama policies."""

import importlib.util
import json
import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from operation_authority_files_support import (
    AUTHORITY,
    BOOT as BOOT_SESSION,
    NONCE,
    OPERATION,
    SECOND,
    FilesCase,
    Refusal,
    clock,
)
from runtime_catalogue_support import CONTRACT as RUNTIME_CONTRACT
from runtime_catalogue_support import HOST, IDENTITY, RUNTIME, asset, digest

SOURCE = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"


def load(name):
    specification = importlib.util.spec_from_file_location(
        "shared_boundaries_" + name, SOURCE / (name + ".py")
    )
    module = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(module)
    return module


BOOT = load("managed_ollama_bootstrap")
DAEMON = load("managed_ollama_daemon_authority")
PULL = load("managed_ollama_pull")
SESSIONS = load("managed_ollama_sessions")
ALIASES = load("managed_source_alias")

TOKEN = "0f" * 32
SESSION = b'{"session":1}'


class DependencyIdentity(unittest.TestCase):
    def test_every_loaded_dependency_keeps_a_name_for_its_tracebacks(self):
        for module in (DAEMON.RUNTIME, DAEMON.ALIASES, PULL.POLICY, SESSIONS.POLICY):
            with self.subTest(source=Path(module.__file__).name):
                self.assertTrue(module.__name__)

    def test_a_refusal_built_by_keyword_still_states_its_reason(self):
        self.assertEqual(str(ALIASES.AliasRefusal(reason="cleanup")), "cleanup")


class Envelope(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.path = Path(temporary.name) / "contract.json"
        self.path.write_text(
            json.dumps(
                {
                    "schema_version": 1,
                    "maximum_metadata_bytes": 100000,
                    "hmac_domain": "TEST_DOMAIN\n",
                    "trust_environment": ["SSL_CERT_FILE"],
                    "maximum_certificate_bytes": 7,
                    "maximum_certificate_files": 9,
                }
            )
        )
        self.proxy = SimpleNamespace(
            maximum_bytes=64, system_lookup_environment_exclusions=(), bypass_order=()
        )

    def refused(self, reason, function, *arguments, **options):
        with self.assertRaises(BOOT.BootstrapRefusal) as caught:
            function(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)

    def test_a_contract_pin_must_be_genuine_text_even_when_it_matches(self):
        class Text(str):
            pass

        pin = BOOT.hashlib.sha256(self.path.read_bytes()).hexdigest()
        BOOT.BootstrapPolicy(self.path, self.proxy, expected_contract_sha256=pin)
        self.refused(
            "policy",
            BOOT.BootstrapPolicy,
            self.path,
            self.proxy,
            expected_contract_sha256=Text(pin),
        )

    def test_a_malformed_digest_is_a_session_refusal_before_any_resealing(self):
        policy = BOOT.BootstrapPolicy(self.path, self.proxy)
        sealed = json.loads(policy.seal(b"payload", SESSION, TOKEN))
        for field in ("session_sha256", "mac"):
            with self.subTest(field=field):
                wire = BOOT.encode(sealed | {field: ""}) + b"\n"
                # Resealing this payload would not fit, which reads as a policy fault.
                policy.maximum_bytes = len(wire)
                self.refused("session", policy.authenticate, wire, SESSION, TOKEN)


class OperationFences(FilesCase):
    def private(self, data):
        path = self.root / "pinned"
        path.write_bytes(data)
        path.chmod(0o600)
        return path

    def pin(self, ref, **options):
        pinned = AUTHORITY.PinnedFile(ref, **options)
        self.addCleanup(pinned.close)
        return pinned

    def foreign(self, inode, field, active):
        """Report another ``field`` for one inode through both fstat and stat."""
        real_fstat, real_stat = os.fstat, os.stat

        def change(value):
            if value.st_ino != inode or not active():
                return value
            fields = {name: getattr(value, name) for name in dir(value) if name.startswith("st_")}
            fields[field] += 1
            return SimpleNamespace(**fields)

        return real_fstat, real_stat, change

    def test_a_malformed_digest_is_refused_before_the_file_is_read(self):
        ref = self.ref(self.private(b"{}"), b"{}")
        ref["sha256"] = "not a digest"
        with patch.object(os, "read", wraps=os.read) as read, self.assertRaises(Refusal):
            AUTHORITY.PinnedFile(ref)
        read.assert_not_called()

    def test_a_held_descriptor_that_differs_from_its_name_is_refused(self):
        path = self.private(b"{}")
        pinned = self.pin(self.ref(path, b"{}"))
        real, _, change = self.foreign(path.stat().st_ino, "st_mtime_ns", lambda: True)
        with patch.object(os, "fstat", lambda fd: change(real(fd))), self.assertRaises(Refusal):
            pinned.fence()

    def test_a_publication_onto_another_inode_is_refused(self):
        path = self.private(b"")
        pinned = self.pin(self.ref(path), writable=True)
        flushed = []
        real_fsync = os.fsync

        def fsync(descriptor):
            real_fsync(descriptor)
            flushed.append(descriptor)

        real_fstat, real_stat, change = self.foreign(
            path.stat().st_ino, "st_ino", lambda: bool(flushed)
        )
        with (
            patch.object(os, "fsync", fsync),
            patch.object(os, "fstat", lambda fd: change(real_fstat(fd))),
            patch.object(os, "stat", lambda *a, **k: change(real_stat(*a, **k))),
            self.assertRaises(Refusal),
        ):
            pinned.publish({"a": 1})
        self.assertFalse(pinned.published)

    def test_a_held_directory_that_differs_from_its_name_is_refused(self):
        files = self.bound()
        with clock(SECOND, SECOND):
            files.seal_window(2.5, lambda remaining: BOOT_SESSION)
        anchor = self.ref(self.anchor, self.anchor.read_bytes())
        reader = AUTHORITY.ReadOperation(anchor, NONCE, OPERATION, dict, dict)
        self.addCleanup(reader.close)
        reader.fence()
        real, _, change = self.foreign(self.directory.stat().st_ino, "st_ino", lambda: True)
        with patch.object(os, "fstat", lambda fd: change(real(fd))), self.assertRaises(Refusal):
            reader.fence()

    def test_removing_a_foreign_directory_refuses_before_looking_for_its_files(self):
        files = self.create()
        (self.directory / "authority.json").unlink()
        self.intrude()
        with self.assertRaises(Refusal):
            files.remove()


class RuntimeAdmission(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve() / "runtime"
        (self.root / "lib").mkdir(parents=True)
        (self.root / "lib/library").write_bytes(b"library")
        self.asset = {
            "binary_sha256": digest(b"binary"),
            "runtime_libraries_sha256": {"lib/library": digest(b"library")},
        }

    def verify(self):
        return RUNTIME.verify_directory(self.root, RUNTIME_CONTRACT, self.asset)

    def refused(self):
        with self.assertRaises(RUNTIME.RuntimeRefusal) as caught:
            self.verify()
        self.assertEqual(str(caught.exception), "runtime")
        return caught.exception

    def test_an_unlisted_file_ends_the_walk_before_anything_deeper_is_read(self):
        (self.root / "unlisted").write_bytes(b"")
        with patch.object(Path, "read_bytes", autospec=True) as read:
            self.refused()
        read.assert_not_called()

    def test_a_dangling_link_keeps_the_system_reason(self):
        (self.root / "lib/dangling").symlink_to(self.root / "absent")
        (self.root / "lib/library").unlink()
        self.assertIsInstance(self.refused().__cause__, FileNotFoundError)

    def test_a_root_that_vanishes_after_its_check_reports_the_system_error(self):
        self.root = self.root.with_name("vanished")
        with (
            patch.object(Path, "is_dir", return_value=True),
            self.assertRaises(FileNotFoundError),
        ):
            self.verify()

    def test_an_asset_url_without_a_path_is_a_metadata_refusal(self):
        contract = json.dumps(RUNTIME_CONTRACT).encode()
        catalogue = {
            "schema_version": 1,
            **IDENTITY,
            "runtime_contract_sha256": RUNTIME.sha256(contract),
            "repository_commit": "f6" * 20,
            "repository_source_sha256": {"one.go": "a7" * 32, "two.go": "a7" * 32},
            "publication": {"mode": "planned-release"},
            "assets": {HOST: asset()},
        }
        RUNTIME.select_asset(contract, json.dumps(catalogue).encode(), HOST)
        catalogue["assets"][HOST] = asset(url="https://example.test")
        with self.assertRaises(RUNTIME.RuntimeRefusal) as caught:
            RUNTIME.select_asset(contract, json.dumps(catalogue).encode(), HOST)
        self.assertEqual(str(caught.exception), "metadata")


class SessionLease(unittest.TestCase):
    def test_a_one_byte_lease_is_read_and_refused_for_its_content(self):
        with tempfile.TemporaryDirectory() as root:
            os.chmod(root, 0o700)
            path = Path(root) / "daemon-owned.json"
            path.write_bytes(b"1")
            path.chmod(0o600)
            with self.assertRaises(SESSIONS.POLICY.RuntimeRefusal) as caught:
                SESSIONS.read_session(root, path.name)
        self.assertEqual(str(caught.exception), "metadata")


if __name__ == "__main__":
    unittest.main()
