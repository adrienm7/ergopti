# tools/ci/ubuntu_apt_mutation_test.py

"""
==============================================================================
MODULE: Ubuntu Acquisition Mutation Tests
DESCRIPTION:
Complements ubuntu_apt_test.py with the boundaries, exact refusals and argv
that mutation testing found unguarded. No APT runs and no system file is
written: execution is a recording port and every file lives in a temp folder.
==============================================================================
"""

from contextlib import contextmanager
import contextlib
import errno
import hashlib
import io
import json
import os
from pathlib import Path
import signal
import stat
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ubuntu_apt as owner  # noqa: E402
import ubuntu_apt_test as ports  # noqa: E402  (module only: its cases do not rerun)

VALID = ports.VALID
CANONICAL = ports.CANONICAL
MIRRORS = ports.MIRRORS
MIRRORED = VALID.replace(
    b"http://azure.archive.ubuntu.com/ubuntu/", b"mirror+file:/etc/apt/apt-mirrors.txt"
)
NAME = "xdotool_1%3a3.2_amd64.deb"


def meta(mode=stat.S_IFREG | 0o644, uid=0):
    return SimpleNamespace(st_mode=mode, st_uid=uid)


@contextmanager
def temporary_directory():
    with tempfile.TemporaryDirectory(prefix="ubuntu-apt-mutation-") as folder:
        yield Path(folder)


class Exact(unittest.TestCase):
    @contextmanager
    def raisesExactly(self, kind, message):
        with self.assertRaises(kind) as caught:
            yield caught
        self.assertIs(type(caught.exception), kind)
        self.assertEqual(str(caught.exception), message)


class Constants(unittest.TestCase):
    def test_the_system_locations_are_the_ubuntu_ones(self):
        for actual, expected in (
            (owner.SOURCE, "/etc/apt/sources.list.d/ubuntu.sources"),
            (owner.SOURCES_DIR, "/etc/apt/sources.list.d"),
            (owner.SOURCES_LIST, "/etc/apt/sources.list"),
            (owner.MIRRORS, "/etc/apt/apt-mirrors.txt"),
            (owner.DEB_CACHE, "/var/cache/ergopti-ubuntu-apt-debs"),
        ):
            self.assertEqual(actual, Path(expected))
        self.assertEqual(owner.MIRROR_URI, "mirror+file:/etc/apt/apt-mirrors.txt")
        self.assertEqual(owner.KEYRING_NAME, "/usr/share/keyrings/ubuntu-archive-keyring.gpg")

    def test_the_deadlines_and_retries_are_the_documented_ones(self):
        self.assertEqual(owner.APT_COMMAND_TIMEOUT_SECONDS, 20 * 60)
        self.assertEqual(owner.APT_DOWNLOAD_ATTEMPT_TIMEOUT_SECONDS, 10 * 60)
        self.assertEqual(owner.APT_DOWNLOAD_ATTEMPTS, 3)
        self.assertEqual(owner.APT_DOWNLOAD_BACKOFF_SECONDS, (15, 30))

    def test_the_apt_command_line_isolates_and_hardens_every_option(self):
        root = Path("/p")
        expected = ["/usr/bin/apt-get"]
        for option in (
            "Dir::Etc::SourceList=/p/ubuntu.sources",
            "Dir::Etc::SourceParts=-",
            "Dir::State::lists=/p/lists",
            "Dir::Cache=/p/cache",
            "APT::Update::Error-Mode=any",
            "APT::Get::AllowUnauthenticated=false",
            "Acquire::AllowInsecureRepositories=false",
            "Acquire::AllowDowngradeToInsecureRepositories=false",
            "Acquire::http::Timeout=30",
            "Acquire::Retries=5",
        ):
            expected += ["-o", option]
        self.assertEqual(owner.command_prefix(root), expected)


class Authority(Exact):
    def refusal(self, role, metadata):
        with self.assertRaises(RuntimeError) as caught:
            owner.authority_refused(role, metadata)
        return str(caught.exception)

    def facts(self, role, metadata):
        head, body = self.refusal(role, metadata).split(": ", 1)
        self.assertEqual(head, "Ubuntu archive authority ownership refused")
        return json.loads(body)

    def test_every_role_and_kind_is_reported(self):
        for role in (
            "source",
            "mirrors",
            "private-keyring",
            "private-mirrors",
            "private-source",
            "private-namespace",
        ):
            with self.subTest(role=role):
                self.assertEqual(self.facts(role, meta())["role"], role)
        for mode, kind in (
            (stat.S_IFREG, "regular"),
            (stat.S_IFDIR, "directory"),
            (stat.S_IFLNK, "symlink"),
            (stat.S_IFIFO, "other"),
        ):
            with self.subTest(kind=kind):
                self.assertEqual(
                    self.facts("source", meta(mode | 0o7, 5)),
                    {"role": "source", "kind": kind, "uid": 5, "mode": "0007"},
                )
        for uid in (0, 4294967295):
            self.assertEqual(self.facts("source", meta(uid=uid))["uid"], uid)

    def test_unusable_metadata_is_never_echoed(self):
        for role, metadata in (
            ("other", meta()),
            ("source", meta(mode=1.5)),
            ("source", meta(uid=True)),
            ("source", meta(uid=-1)),
            ("source", meta(uid=4294967296)),
        ):
            with self.subTest(role=role, metadata=metadata):
                self.assertEqual(
                    self.refusal(role, metadata), "Ubuntu archive authority metadata unavailable"
                )

    def test_descriptor_identity_requires_integer_facts(self):
        fields = dict.fromkeys(
            ("st_dev", "st_ino", "st_size", "st_mode", "st_uid", "st_mtime_ns", "st_ctime_ns"), 1
        )
        with self.raisesExactly(
            RuntimeError, "Ubuntu archive origin descriptor metadata unavailable"
        ):
            owner.origin_identity(SimpleNamespace(**dict(fields, st_ino=1.0)))


class Origin(Exact):
    def read(self, model, role="source"):
        with ports.origin_ports(model):
            return owner.read_owned_origin(owner.SOURCE, role)

    def test_an_unknown_role_is_refused_before_open(self):
        with patch.object(owner.os, "open", side_effect=AssertionError("opened")):
            with self.raisesExactly(ValueError, "Ubuntu archive origin role refused"):
                owner.read_owned_origin(owner.SOURCE, "private-source")

    def test_one_byte_and_the_maximum_are_admitted(self):
        for size in (1, 65536):
            with self.subTest(size=size):
                model = ports.OriginDescriptorModel(source=b"x" * size)
                self.assertEqual(self.read(model), b"x" * size)

    def test_growth_past_a_maximum_sized_first_read_is_refused(self):
        model = ports.OriginDescriptorModel(source=b"x" * 65537)
        model.metadata["source"]["st_size"] = 65536
        model.chunk_bytes = 65536
        with self.raisesExactly(ValueError, "Ubuntu archive origin size refused: source"):
            self.read(model)

    def test_a_foreign_read_shape_is_refused(self):
        for block in (bytearray(b"x"), b"x" * 65538, "x"):
            with self.subTest(kind=type(block).__name__, size=len(block)):
                model = ports.OriginDescriptorModel()
                model.read = lambda descriptor, requested, block=block: block
                with self.raisesExactly(
                    RuntimeError, "Ubuntu archive origin read shape refused: source"
                ):
                    self.read(model)

    def test_drift_is_named_and_new_owner_facts_are_refused_as_ownership(self):
        model = ports.OriginDescriptorModel()
        model.after["source"] = {"st_ctime_ns": 1}
        with self.raisesExactly(
            RuntimeError, "Ubuntu archive origin changed during capture: source"
        ):
            self.read(model)
        model = ports.OriginDescriptorModel()
        model.after["source"] = {"st_uid": 7}
        with self.assertRaisesRegex(RuntimeError, "ownership refused"):
            self.read(model)

    def test_a_close_cancellation_never_replaces_the_primary_cancellation(self):
        model = ports.OriginDescriptorModel()
        primary = KeyboardInterrupt()
        model.read_error, model.close_error = primary, SystemExit(3)
        with self.assertRaises(KeyboardInterrupt) as caught:
            self.read(model)
        self.assertIs(caught.exception, primary)


class Keyring(Exact):
    PIN = {
        "schema": 1,
        "package": "p",
        "keyring": {"file": "ubuntu-archive-keyring.gpg", "bytes": 4, "sha256": "a" * 64},
    }

    def policy(self, value):
        with temporary_directory() as folder:
            path = folder / "pin.json"
            path.write_text(json.dumps(value), encoding="utf-8")
            with patch.object(owner, "PIN_POLICY", path):
                return owner.keyring_policy()

    def changed(self, **keyring):
        return dict(self.PIN, keyring=dict(self.PIN["keyring"], **keyring))

    def test_the_policy_admits_its_bounds(self):
        for size in (1, 65536):
            self.assertEqual(self.policy(self.changed(bytes=size))["bytes"], size)

    def test_every_malformed_policy_is_the_same_refusal(self):
        for value in (
            ["schema", "package", "keyring"],
            dict(self.PIN, extra=1),
            dict(self.PIN, schema=True),
            dict(self.PIN, schema=2),
            dict(self.PIN, keyring=["file", "bytes", "sha256"]),
            self.changed(extra=1),
            self.changed(file="other.gpg"),
            self.changed(bytes="4"),
            self.changed(bytes=0),
            self.changed(bytes=65537),
            self.changed(sha256=5),
            self.changed(sha256="A" * 64),
            self.changed(sha256="a" * 63),
        ):
            with self.subTest(value=value):
                with self.raisesExactly(ValueError, "Pinned Ubuntu keyring policy refused"):
                    self.policy(value)

    def test_bytes_must_match_type_length_and_digest(self):
        raw = b"abcd"
        good = {"bytes": 4, "sha256": hashlib.sha256(raw).hexdigest()}
        with patch.object(owner, "keyring_policy", return_value=good):
            self.assertIs(owner.authentic_keyring(raw), raw)
            for bad in (bytearray(raw), b"abce"):
                with self.raisesExactly(ValueError, "Pinned Ubuntu keyring bytes refused"):
                    owner.authentic_keyring(bad)
        with patch.object(owner, "keyring_policy", return_value=dict(good, bytes=5)):
            with self.assertRaises(ValueError):
                owner.authentic_keyring(raw)


class PinnedAsset(Exact):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="ubuntu-apt-mutation-")
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.asset = self.folder / "ubuntu-archive-keyring.gpg"
        self.asset.write_bytes(b"abcd")
        pin = {"bytes": 4, "sha256": hashlib.sha256(b"abcd").hexdigest()}
        for patcher in (
            patch.object(owner, "PINNED_KEYRING", self.asset),
            patch.object(owner, "keyring_policy", return_value=pin),
        ):
            patcher.start()
            self.addCleanup(patcher.stop)

    @contextmanager
    def closes(self, error=None):
        closed = []
        native = os.close

        def close(descriptor):
            closed.append(descriptor)
            native(descriptor)
            if error is not None:
                raise error

        with patch.object(owner.os, "close", close):
            yield closed

    def test_the_asset_is_read_once_past_its_size_and_closed(self):
        requests = []
        native = os.read

        def read(descriptor, size):
            requests.append(size)
            return native(descriptor, size)

        with self.closes() as closed, patch.object(owner.os, "read", read):
            self.assertEqual(owner.read_pinned_keyring(), b"abcd")
        self.assertEqual(requests, [5])
        self.assertEqual(len(closed), 1)

    def test_a_link_or_a_wrong_shape_is_refused_and_closed(self):
        real = self.folder / "real"
        self.asset.rename(real)
        self.asset.symlink_to(real)
        with self.assertRaises(OSError) as caught:
            owner.read_pinned_keyring()
        self.assertEqual(caught.exception.errno, errno.ELOOP)
        self.asset.unlink()
        self.asset.write_bytes(b"abcde")
        with self.closes() as closed:
            with self.raisesExactly(ValueError, "Pinned Ubuntu keyring image shape refused"):
                owner.read_pinned_keyring()
        self.assertEqual(len(closed), 1)

    def test_a_nonregular_descriptor_of_the_right_size_is_refused(self):
        facts = SimpleNamespace(st_mode=stat.S_IFIFO, st_size=4)
        with patch.object(owner.os, "fstat", return_value=facts):
            with self.raisesExactly(ValueError, "Pinned Ubuntu keyring image shape refused"):
                owner.read_pinned_keyring()

    def test_a_close_refusal_fails_a_good_read_but_never_hides_a_refusal(self):
        error = OSError("close refused")
        with self.closes(error):
            with self.assertRaises(OSError) as caught:
                owner.read_pinned_keyring()
        self.assertIs(caught.exception, error)
        self.asset.write_bytes(b"abc")
        with self.closes(error):
            with self.assertRaisesRegex(ValueError, "image shape refused"):
                owner.read_pinned_keyring()


if __name__ == "__main__":
    unittest.main()
