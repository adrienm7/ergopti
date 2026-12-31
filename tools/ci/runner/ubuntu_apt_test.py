# tools/ci/runner/ubuntu_apt_test.py
"""Constructed archive and argv controls; native APT remains a CI obligation."""

from pathlib import Path
from contextlib import contextmanager
import errno
import io
import tempfile
import signal
import subprocess
import time
import stat
import hashlib
import json
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import ubuntu_apt as owner


VALID = b"Types: deb\nURIs: http://azure.archive.ubuntu.com/ubuntu/\nSuites: noble noble-updates\nComponents: main universe\nSigned-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\n"

CANONICAL = owner.PINNED_KEYRING.read_bytes()
MIRRORS = b"http://azure.archive.ubuntu.com/ubuntu/\tpriority:1\nhttps://archive.ubuntu.com/ubuntu/\tpriority:2\nhttps://security.ubuntu.com/ubuntu/\tpriority:3\n"


def setUpModule():
    """The host's own archive cache never decides: a CI job that restores it has the folder."""
    absent = patch.object(owner, "DEB_CACHE", Path(__file__) / "absent")
    absent.start()
    unittest.addModuleCleanup(absent.stop)


class OriginDescriptorModel:
    """Closed descriptor recording port; POSIX flags here are not native evidence."""

    def __init__(self, source=VALID, mirrors=MIRRORS):
        self.payloads = {"source": source, "mirrors": mirrors}
        self.metadata = {
            role: dict(
                st_mode=stat.S_IFREG | 0o644,
                st_uid=0,
                st_dev=71,
                st_ino=120 + index,
                st_size=len(raw),
                st_mtime_ns=900,
                st_ctime_ns=1000,
            )
            for index, (role, raw) in enumerate(self.payloads.items())
        }
        self.after = {}
        self.fd_rows = {}
        self.opens, self.reads, self.stats, self.closes = [], [], [], []
        self.open_error = None
        self.read_error = None
        self.close_error = None
        self.chunk_bytes = None

    def open(self, path, flags):
        if path == owner.SOURCE:
            role = "source"
        elif path == owner.MIRRORS:
            role = "mirrors"
        else:
            raise AssertionError("Unknown origin path reached native open")
        if flags != (owner.os.O_RDONLY | owner.os.O_NOFOLLOW | owner.os.O_NONBLOCK):
            raise AssertionError("Origin open omitted exact no-follow policy")
        self.opens.append((role, flags))
        if self.open_error is not None:
            raise self.open_error
        descriptor = 300 + len(self.opens)
        self.fd_rows[descriptor] = {"role": role, "offset": 0, "stat_count": 0}
        return descriptor

    def row(self, descriptor):
        if descriptor not in self.fd_rows:
            raise AssertionError("Unknown or closed descriptor reached origin port")
        return self.fd_rows[descriptor]

    def fstat(self, descriptor):
        row = self.row(descriptor)
        self.stats.append(descriptor)
        row["stat_count"] += 1
        facts = dict(self.metadata[row["role"]])
        if row["stat_count"] > 1:
            facts.update(self.after.get(row["role"], {}))
        return SimpleNamespace(**facts)

    def read(self, descriptor, requested):
        row = self.row(descriptor)
        if type(requested) is not int or not 0 < requested <= 65537:
            raise AssertionError("Origin read exceeded independent literal byte bound")
        self.reads.append((descriptor, requested))
        if self.read_error is not None:
            raise self.read_error
        size = requested if self.chunk_bytes is None else min(requested, self.chunk_bytes)
        block = self.payloads[row["role"]][row["offset"] : row["offset"] + size]
        row["offset"] += len(block)
        return block

    def close(self, descriptor):
        self.row(descriptor)
        self.closes.append(descriptor)
        if self.close_error is not None:
            raise self.close_error
        del self.fd_rows[descriptor]


@contextmanager
def origin_ports(model):
    """Only modeled native descriptor operations; no real APT or POSIX opens."""
    with (
        patch.object(owner.os, "O_NOFOLLOW", 0x20000, create=True),
        patch.object(owner.os, "O_NONBLOCK", 0x800, create=True),
        patch.object(owner.os, "open", model.open),
        patch.object(owner.os, "fstat", model.fstat),
        patch.object(owner.os, "read", model.read),
        patch.object(owner.os, "close", model.close),
    ):
        yield model


class PrivateAuthorityMetadata:
    """Record the privileged owner while retaining actual file type and mode."""

    def __init__(self, native, uid):
        self.native = native
        self.st_uid = uid

    def __getattr__(self, name):
        return getattr(self.native, name)


@contextmanager
def private_owner_ports(uid=0):
    """Model only privileged UID for exact fixture-created private authorities.

    File bytes, native kinds/modes and source/mirror ownership remain real. These
    constructed ports are not proof of privileged creation or native APT.
    """
    native_temporary = owner.tempfile.TemporaryDirectory
    native_open, native_lstat, native_fstat = Path.open, Path.lstat, owner.os.fstat
    roots, files, created = {}, {}, []
    private_names = {"ubuntu-archive-keyring.gpg", "apt-mirrors.txt", "ubuntu.sources"}

    def identity(metadata):
        return metadata.st_dev, metadata.st_ino, metadata.st_uid

    def current_root(path):
        expected = roots.get(path)
        if expected is None:
            return False
        actual = native_lstat(path)
        return stat.S_ISDIR(actual.st_mode) and identity(actual) == expected

    def temporary(*args, **kwargs):
        acquired = native_temporary(*args, **kwargs)
        if kwargs.get("prefix") == "ergopti-ubuntu-apt-":
            path = Path(acquired.name)
            metadata = native_lstat(path)
            native_uid = getattr(owner.os, "getuid", lambda: metadata.st_uid)()
            if stat.S_ISDIR(metadata.st_mode) and metadata.st_uid == native_uid:
                roots[path] = identity(metadata)
                created.append(path)
        return acquired

    def open_private(path, mode="r", *args, **kwargs):
        stream = native_open(path, mode, *args, **kwargs)
        try:
            if mode == "xb" and path.name in private_names and current_root(path.parent):
                metadata = native_fstat(stream.fileno())
                observed = native_lstat(path)
                if (
                    stat.S_ISREG(metadata.st_mode)
                    and identity(metadata) == identity(observed)
                    and metadata.st_uid == roots[path.parent][2]
                ):
                    files[path] = identity(metadata)
        except BaseException:
            stream.close()
            raise
        return stream

    def lstat_private(path):
        metadata = native_lstat(path)
        owned_directory = path in roots and current_root(path)
        owned_file = (
            path in files
            and current_root(path.parent)
            and stat.S_ISREG(metadata.st_mode)
            and identity(metadata) == files[path]
        )
        if owned_directory or owned_file:
            return PrivateAuthorityMetadata(metadata, uid)
        return metadata

    with (
        patch.object(owner.tempfile, "TemporaryDirectory", temporary),
        patch.object(Path, "open", open_private),
        patch.object(Path, "lstat", lstat_private),
    ):
        yield created


def acquire_as_root(*args, **kwargs):
    """Run the real acquisition body with an explicit private root-owner port."""
    # A retried network call waits through this port, never on the wall clock.
    kwargs.setdefault("sleep", lambda seconds: None)
    with private_owner_ports():
        return owner.acquire(*args, **kwargs)


class UbuntuArchiveControls(unittest.TestCase):
    def test_both_archive_and_security_stanzas_keep_their_original_signed_source_bytes(self):
        raw = VALID.replace(b"noble noble-updates", b"noble noble-updates noble-backports")
        raw += b"\n" + VALID.replace(
            b"http://azure.archive.ubuntu.com", b"http://security.ubuntu.com"
        ).replace(b"noble noble-updates", b"noble-security")
        self.assertEqual(owner.admitted_source(raw), raw)
        for source in (
            raw.replace(b"Types: deb", b"Types: deb deb-src"),
            raw + b"Allow-Insecure: yes\n",
            raw + b"Check-Valid-Until: no\n",
        ):
            with self.subTest(source=source), self.assertRaises(ValueError):
                owner.admitted_source(source)

    def test_actual_entry_refuses_unowned_writable_or_nonregular_authorities_before_acquisition(
        self,
    ):
        model = OriginDescriptorModel()
        with (
            origin_ports(model),
            patch.object(owner.sys, "platform", "linux"),
            patch.object(owner.os, "geteuid", return_value=0, create=True),
            patch.object(owner, "read_pinned_keyring", return_value=CANONICAL),
            patch.object(owner, "acquire") as acquire,
        ):
            owner.main(["luajit"])
            acquire.assert_called_once_with(VALID, ["luajit"], keyring=CANONICAL, mirrors=None)
            for metadata in (
                SimpleNamespace(st_mode=stat.S_IFREG | 0o644, st_uid=1000),
                SimpleNamespace(st_mode=stat.S_IFREG | 0o664, st_uid=0),
                SimpleNamespace(st_mode=stat.S_IFREG | 0o646, st_uid=0),
                SimpleNamespace(st_mode=stat.S_IFLNK | 0o777, st_uid=0),
            ):
                with self.subTest(metadata=metadata):
                    model.metadata["source"].update(
                        st_mode=metadata.st_mode, st_uid=metadata.st_uid
                    )
                    acquire.reset_mock()
                    with self.assertRaises(RuntimeError):
                        owner.main(["luajit"])
                    acquire.assert_not_called()
        self.assertEqual(len(model.opens), len(model.closes))
        self.assertEqual(model.fd_rows, {})

    def test_actual_source_bytes_and_package_selection_survive_both_scoped_operations(self):
        calls, roots, timeouts = [], [], []

        def execute(argv, *, check, timeout):
            self.assertTrue(check)
            timeouts.append(timeout)
            source = next(
                value.split("=", 1)[1]
                for value in argv
                if value.startswith("Dir::Etc::SourceList=")
            )
            root = Path(source).parent
            self.assertEqual(
                Path(source).read_bytes(),
                VALID.replace(
                    owner.KEYRING_NAME.encode("ascii"),
                    str(root / "ubuntu-archive-keyring.gpg").encode("utf-8"),
                ),
            )
            self.assertEqual((root / "ubuntu-archive-keyring.gpg").read_bytes(), CANONICAL)
            self.assertEqual((root / "ubuntu-archive-keyring.gpg").stat().st_mode & 0o222, 0)
            self.assertTrue((root / "lists").is_dir())
            self.assertTrue((root / "cache").is_dir())
            roots.append(root)
            calls.append(argv)

        acquire_as_root(
            VALID,
            ["-y", "--no-install-recommends", "luajit", "./owned.deb"],
            execute,
            keyring=CANONICAL,
        )
        self.assertEqual(len(calls), 3)
        self.assertEqual(calls[0][:-1], calls[1][:-6])
        self.assertEqual(calls[0][:-1], calls[2][:-5])
        self.assertEqual(calls[0][-1], "update")
        self.assertEqual(
            calls[1][-6:],
            [
                "install",
                "--download-only",
                "-y",
                "--no-install-recommends",
                "luajit",
                "./owned.deb",
            ],
        )
        self.assertEqual(
            calls[2][-5:], ["install", "-y", "--no-install-recommends", "luajit", "./owned.deb"]
        )
        self.assertEqual(
            timeouts,
            [
                owner.APT_DOWNLOAD_ATTEMPT_TIMEOUTS_SECONDS[0],
                owner.APT_DOWNLOAD_ATTEMPT_TIMEOUTS_SECONDS[0],
                owner.APT_COMMAND_TIMEOUT_SECONDS,
            ],
        )
        self.assertIn("Dir::Etc::SourceParts=-", calls[0])
        self.assertIn("APT::Update::Error-Mode=any", calls[0])
        self.assertIn("APT::Get::AllowUnauthenticated=false", calls[0])
        self.assertIn("Acquire::AllowInsecureRepositories=false", calls[0])
        self.assertIn("Acquire::AllowDowngradeToInsecureRepositories=false", calls[0])
        self.assertIn("Acquire::http::Timeout=30", calls[0])
        self.assertIn("Acquire::Retries=5", calls[1])
        self.assertEqual(roots[0], roots[1])
        self.assertEqual(roots[0], roots[2])
        self.assertFalse(roots[0].exists())

    def test_foreign_repository_and_weakened_signature_sources_refuse_before_execution(self):
        for raw in (
            b"",
            VALID + b"Trusted: yes\n",
            VALID.replace(b"azure.archive.ubuntu.com", b"packages.microsoft.com"),
            VALID.replace(b"azure.archive.ubuntu.com", b"archive.ubuntu.com.foreign.invalid"),
            VALID.replace(
                b"Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg",
                b"Signed-By: /foreign.gpg",
            ),
            VALID.replace(b"Types: deb", b"Types: deb\nTypes: deb"),
        ):
            with self.subTest(raw=raw), self.assertRaises(ValueError):
                acquire_as_root(
                    raw, ["luajit"], lambda *a, **k: self.fail("Refused source executed")
                )

    def test_package_arguments_cannot_override_scoped_archive_or_signature_policy(self):
        for arguments in (
            [],
            ["-y"],
            ["--allow-unauthenticated", "luajit"],
            ["-o", "Dir::Etc::SourceParts=/foreign"],
            ["luajit\x00"],
        ):
            with self.subTest(arguments=arguments), self.assertRaises(ValueError):
                acquire_as_root(
                    VALID, arguments, lambda *a, **k: self.fail("Refused policy executed")
                )

    def test_update_failure_never_reaches_install_and_keeps_its_original_status(self):
        calls, roots = [], []
        failure = subprocess.CalledProcessError(100, ["apt-get", "update"])

        def execute(argv, *, check, timeout):
            calls.append(argv)
            source = next(
                value.split("=", 1)[1]
                for value in argv
                if value.startswith("Dir::Etc::SourceList=")
            )
            roots.append(Path(source).parent)
            raise failure

        waits = []
        with self.assertRaises(subprocess.CalledProcessError) as observed:
            acquire_as_root(VALID, ["luajit"], execute, keyring=CANONICAL, sleep=waits.append)
        self.assertIs(observed.exception, failure)
        self.assertEqual(len(calls), owner.APT_DOWNLOAD_ATTEMPTS)
        self.assertTrue(all(argv[-1] == "update" for argv in calls))
        self.assertEqual(waits, list(owner.APT_DOWNLOAD_BACKOFF_SECONDS))
        self.assertFalse(roots[0].exists())

    def test_install_failure_is_not_promoted_to_success(self):
        calls = []
        failure = subprocess.CalledProcessError(101, ["apt-get", "install"])

        def execute(argv, *, check, timeout):
            calls.append(argv)
            if "install" in argv and "--download-only" not in argv:
                raise failure

        with self.assertRaises(subprocess.CalledProcessError) as observed:
            acquire_as_root(VALID, ["luajit"], execute, keyring=CANONICAL)
        self.assertIs(observed.exception, failure)
        # The offline dpkg install is never retried: a killed one leaves dpkg interrupted.
        self.assertEqual(len(calls), 3)

    def test_a_stalled_download_resumes_in_the_same_private_cache_on_retry(self):
        # apt-download-retry-2026-11-23: the Install and launch browser install
        # (run 45271461283) was still downloading when its step stopped it.
        calls, caches, waits, archives_seen = [], [], [], []

        def execute(argv, *, check, timeout):
            calls.append(argv)
            if "--download-only" not in argv:
                return
            archives = (
                Path(next(v.split("=", 1)[1] for v in argv if v.startswith("Dir::Cache=")))
                / "archives"
            )
            archives.mkdir(exist_ok=True)
            caches.append(archives)
            archives_seen.append(sorted(p.name for p in archives.glob("*.deb")))
            if len(caches) == 1:
                (archives / "first.deb").write_bytes(b"done")
                raise subprocess.TimeoutExpired(argv, timeout)
            (archives / "second.deb").write_bytes(b"done")

        stderr = io.StringIO()
        with patch.object(owner.sys, "stderr", stderr):
            acquire_as_root(VALID, ["luajit"], execute, keyring=CANONICAL, sleep=waits.append)
        self.assertEqual([argv[-2] for argv in calls[1:3]], ["--download-only"] * 2)
        self.assertEqual(calls[3][-2:], ["install", "luajit"])
        self.assertEqual(len(calls), 4)
        self.assertEqual(caches[0], caches[1])
        self.assertEqual(archives_seen, [[], ["first.deb"]])
        self.assertEqual(waits, [owner.APT_DOWNLOAD_BACKOFF_SECONDS[0]])
        self.assertIn(
            "APT download attempt 1 of 3 exceeded 120 s; retrying in 15 s", stderr.getvalue()
        )

    def test_a_download_failing_every_attempt_never_installs_and_keeps_its_status(self):
        calls, waits = [], []
        failures = []

        def execute(argv, *, check, timeout):
            calls.append(argv)
            if "--download-only" in argv:
                failures.append(subprocess.CalledProcessError(100, argv))
                raise failures[-1]
            self.assertEqual(argv[-1], "update", "the dpkg install must not run")

        with self.assertRaises(subprocess.CalledProcessError) as observed:
            acquire_as_root(VALID, ["luajit"], execute, keyring=CANONICAL, sleep=waits.append)
        self.assertIs(observed.exception, failures[-1])
        self.assertEqual(len(failures), owner.APT_DOWNLOAD_ATTEMPTS)
        self.assertEqual(len(calls), 1 + owner.APT_DOWNLOAD_ATTEMPTS)
        self.assertIn("APT download failed on each of its 3 attempts", observed.exception.__notes__)
        self.assertEqual(waits, list(owner.APT_DOWNLOAD_BACKOFF_SECONDS))


class PinnedUbuntuAuthorityControls(unittest.TestCase):
    def test_canonical_package_key_bytes_are_independent_of_writable_image_material(self):
        self.assertEqual(len(CANONICAL), 3607)
        self.assertEqual(
            hashlib.sha256(CANONICAL).hexdigest(),
            "80a36b0a6de2f69f49d2df75ef473ccde121e9e190b9ea01d20a4f63778d5c31",
        )
        model = OriginDescriptorModel()
        image = SimpleNamespace(
            lstat=lambda: SimpleNamespace(st_mode=stat.S_IFREG | 0o777, st_uid=0),
            read_bytes=lambda: self.fail("Writable image is not a trust anchor"),
        )
        with (
            origin_ports(model),
            patch.object(owner.sys, "platform", "linux"),
            patch.object(owner.os, "geteuid", return_value=0, create=True),
            patch.object(owner, "KEYRING", image),
            patch.object(owner, "read_pinned_keyring", return_value=CANONICAL),
            patch.object(owner, "acquire") as acquire,
        ):
            owner.main(["./owned.deb"])
        acquire.assert_called_once_with(VALID, ["./owned.deb"], keyring=CANONICAL, mirrors=None)
        self.assertEqual(model.fd_rows, {})

    def test_tampered_same_size_key_refuses_before_any_namespace_or_apt(self):
        corrupted = bytes([CANONICAL[0] ^ 1]) + CANONICAL[1:]
        with (
            patch.object(
                owner.tempfile,
                "TemporaryDirectory",
                side_effect=AssertionError("Tampered key reached namespace creation"),
            ) as namespace,
            patch.object(owner.subprocess, "run") as execute,
        ):
            with self.assertRaisesRegex(ValueError, "Pinned Ubuntu keyring bytes refused"):
                acquire_as_root(VALID, ["luajit"], execute, keyring=corrupted)
        namespace.assert_not_called()
        execute.assert_not_called()

    def test_original_exact_mirror_bytes_and_priority_are_copied_into_private_source(self):
        raw = VALID.replace(
            b"http://azure.archive.ubuntu.com/ubuntu/", owner.MIRROR_URI.encode("ascii")
        )
        calls, roots = [], []

        def execute(argv, *, check, timeout):
            self.assertTrue(check)
            source = next(
                value.split("=", 1)[1]
                for value in argv
                if value.startswith("Dir::Etc::SourceList=")
            )
            root = Path(source).parent
            roots.append(root)
            expected = raw.replace(
                owner.KEYRING_NAME.encode("ascii"),
                str(root / "ubuntu-archive-keyring.gpg").encode("utf-8"),
            )
            expected = expected.replace(
                owner.MIRROR_URI.encode("ascii"),
                ("mirror+file:" + str(root / "apt-mirrors.txt")).encode("utf-8"),
            )
            self.assertEqual(Path(source).read_bytes(), expected)
            self.assertEqual((root / "apt-mirrors.txt").read_bytes(), MIRRORS)
            self.assertEqual((root / "ubuntu-archive-keyring.gpg").read_bytes(), CANONICAL)
            self.assertIn("Dir::Etc::SourceParts=-", argv)
            calls.append(argv)

        acquire_as_root(raw, ["-y", "luajit"], execute, keyring=CANONICAL, mirrors=MIRRORS)
        self.assertEqual(len(calls), 3)
        self.assertEqual(calls[0][:-1], calls[2][:-3])
        self.assertFalse(roots[0].exists())
        self.assertFalse(roots[2].exists())

    def test_unknown_mirrors_paths_or_options_refuse_before_namespace(self):
        raw = VALID.replace(
            b"http://azure.archive.ubuntu.com/ubuntu/", owner.MIRROR_URI.encode("ascii")
        )
        for mirrors in (
            None,
            b"",
            MIRRORS.replace(b"archive.ubuntu.com", b"packages.microsoft.com"),
            MIRRORS + b"file:/foreign\n",
            MIRRORS + b"https://archive.ubuntu.com/ubuntu/\ttrusted:yes\n",
        ):
            with (
                self.subTest(mirrors=mirrors),
                patch.object(
                    owner.tempfile,
                    "TemporaryDirectory",
                    side_effect=AssertionError("Untrusted mirror reached namespace creation"),
                ) as namespace,
            ):
                with self.assertRaises(ValueError):
                    acquire_as_root(
                        raw,
                        ["luajit"],
                        lambda *a, **k: self.fail("Refused mirror executed"),
                        keyring=CANONICAL,
                        mirrors=mirrors,
                    )
                namespace.assert_not_called()
        with self.assertRaises(ValueError):
            owner.admitted_source(raw.replace(b"/etc/apt/apt-mirrors.txt", b"/foreign"), MIRRORS)

    def test_private_authority_refusal_precedes_apt_and_retires_owned_namespace(self):
        for mode in ("after-write", "private-writable"):
            with self.subTest(mode=mode):
                acquired = []
                original = owner.write_private
                original_chmod = Path.chmod

                def refuse(path, raw, role):
                    acquired.append(path.parent)
                    original(path, raw, role)
                    if role == "private-keyring":
                        raise OSError("Constructed private authority refusal")

                def writable(path, permissions):
                    if path.name == "ubuntu-archive-keyring.gpg":
                        acquired.append(path.parent)
                        return original_chmod(path, 0o666)
                    return original_chmod(path, permissions)

                fault = (
                    patch.object(owner, "write_private", side_effect=refuse)
                    if mode == "after-write"
                    else patch.object(Path, "chmod", writable)
                )
                with fault, patch.object(owner.subprocess, "run") as execute:
                    with self.assertRaises(OSError if mode == "after-write" else RuntimeError):
                        acquire_as_root(VALID, ["luajit"], execute, keyring=CANONICAL)
                execute.assert_not_called()
                self.assertEqual(len(acquired), 1)
                self.assertFalse(acquired[0].exists())

    def test_origin_refusal_diagnostic_is_typed_and_never_exports_path_or_source(self):
        for role, metadata, expected in (
            (
                "source",
                SimpleNamespace(st_mode=stat.S_IFREG | 0o664, st_uid=0),
                {"role": "source", "kind": "regular", "uid": 0, "mode": "0664"},
            ),
            (
                "mirrors",
                SimpleNamespace(st_mode=stat.S_IFLNK | 0o777, st_uid=1001),
                {"role": "mirrors", "kind": "symlink", "uid": 1001, "mode": "0777"},
            ),
        ):
            with self.subTest(role=role), self.assertRaises(RuntimeError) as caught:
                owner.require_owned(metadata, role)
            text = str(caught.exception)
            self.assertEqual(json.loads(text.split(": ", 1)[1]), expected)
            self.assertNotIn("/etc/", text)
            self.assertNotIn("Signed-By", text)


class OriginDescriptorControls(unittest.TestCase):
    def test_actual_short_reads_use_one_native_identity_and_bounded_requests_then_close(self):
        for role in ("source", "mirrors"):
            with self.subTest(role=role):
                model = OriginDescriptorModel()
                model.chunk_bytes = 7
                origin = owner.SOURCE if role == "source" else owner.MIRRORS
                with origin_ports(model):
                    actual = owner.read_owned_origin(origin, role)
                self.assertEqual(actual, model.payloads[role])
                self.assertEqual(len(model.opens), 1)
                self.assertEqual(len(model.stats), 2)
                self.assertEqual(len(set(model.stats)), 1)
                self.assertTrue(len(model.reads) > 2)
                self.assertTrue(all(fd == model.stats[0] for fd, _ in model.reads))
                self.assertTrue(all(0 < count <= 65537 for _, count in model.reads))
                self.assertEqual(model.closes, [model.stats[0]])
                self.assertEqual(model.fd_rows, {})

    def test_symlink_open_refusal_never_reads_stats_or_closes_an_unacquired_descriptor(self):
        for role in ("source", "mirrors"):
            with self.subTest(role=role):
                model = OriginDescriptorModel()
                refusal = OSError(errno.ELOOP, "Controlled no-follow origin refusal")
                model.open_error = refusal
                origin = owner.SOURCE if role == "source" else owner.MIRRORS
                with origin_ports(model), self.assertRaises(OSError) as caught:
                    owner.read_owned_origin(origin, role)
                self.assertIs(caught.exception, refusal)
                self.assertEqual(len(model.opens), 1)
                self.assertEqual(model.stats, [])
                self.assertEqual(model.reads, [])
                self.assertEqual(model.closes, [])

    def test_descriptor_ownership_and_regular_type_refuse_before_any_origin_bytes(self):
        for role in ("source", "mirrors"):
            for mode, uid in (
                (stat.S_IFREG | 0o644, 1000),
                (stat.S_IFREG | 0o664, 0),
                (stat.S_IFREG | 0o646, 0),
                (stat.S_IFDIR | 0o755, 0),
                (stat.S_IFLNK | 0o777, 0),
                (stat.S_IFIFO | 0o644, 0),
            ):
                with self.subTest(role=role, mode=mode, uid=uid):
                    model = OriginDescriptorModel()
                    model.metadata[role].update(st_mode=mode, st_uid=uid)
                    origin = owner.SOURCE if role == "source" else owner.MIRRORS
                    with origin_ports(model), self.assertRaises(RuntimeError):
                        owner.read_owned_origin(origin, role)
                    self.assertEqual(model.reads, [])
                    self.assertEqual(model.closes, model.stats)
                    self.assertEqual(model.fd_rows, {})

    def test_declared_origin_size_is_bounded_before_read_for_both_roles(self):
        for role in ("source", "mirrors"):
            for size in (0, 65537):
                with self.subTest(role=role, size=size):
                    model = OriginDescriptorModel()
                    model.metadata[role]["st_size"] = size
                    origin = owner.SOURCE if role == "source" else owner.MIRRORS
                    with (
                        origin_ports(model),
                        self.assertRaisesRegex(ValueError, "origin size refused"),
                    ):
                        owner.read_owned_origin(origin, role)
                    self.assertEqual(model.reads, [])
                    self.assertEqual(model.closes, model.stats)
                    self.assertEqual(model.fd_rows, {})

    def test_size_refusal_names_the_declared_size_and_the_admitted_range(self):
        # An AWS-hosted runner refused its source without saying it was empty
        # or oversized (CI run 43687747663).
        for size in (0, 65537):
            with self.subTest(size=size):
                model = OriginDescriptorModel()
                model.metadata["source"]["st_size"] = size
                with (
                    origin_ports(model),
                    self.assertRaisesRegex(
                        ValueError, rf"source \({size} bytes, admitted 1\.\.65536\)$"
                    ),
                ):
                    owner.read_owned_origin(owner.SOURCE, "source")

    def test_source_layout_names_files_and_sizes_without_bodies(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            directory = root / "sources.list.d"
            directory.mkdir()
            (directory / "ubuntu.sources").write_bytes(b"")
            (directory / "aws.sources").write_bytes(b"Types: deb secret-body\n")
            note = owner.apt_source_layout(directory, root / "sources.list")
        self.assertIn("sources.list: absent", note)
        self.assertIn("aws.sources: regular, 23 bytes", note)
        self.assertIn("ubuntu.sources: regular, 0 bytes", note)
        self.assertNotIn("secret-body", note)

    def test_growing_stream_is_cut_at_independent_maximum_plus_one_before_admission(self):
        for role in ("source", "mirrors"):
            with self.subTest(role=role):
                model = OriginDescriptorModel()
                model.metadata[role]["st_size"] = 65536
                model.payloads[role] = b"x" * 65537
                origin = owner.SOURCE if role == "source" else owner.MIRRORS
                with origin_ports(model), self.assertRaisesRegex(ValueError, "origin size refused"):
                    owner.read_owned_origin(origin, role)
                self.assertEqual([count for _, count in model.reads], [65537])
                self.assertEqual(len(model.closes), 1)
                self.assertEqual(model.fd_rows, {})

    def test_same_descriptor_identity_mode_and_mutation_drift_refuse_after_capture(self):
        for role in ("source", "mirrors"):
            for field in (
                "st_dev",
                "st_ino",
                "st_size",
                "st_mode",
                "st_uid",
                "st_mtime_ns",
                "st_ctime_ns",
            ):
                with self.subTest(role=role, field=field):
                    model = OriginDescriptorModel()
                    model.after[role] = {field: model.metadata[role][field] + 1}
                    origin = owner.SOURCE if role == "source" else owner.MIRRORS
                    with origin_ports(model), self.assertRaises(RuntimeError):
                        owner.read_owned_origin(origin, role)
                    self.assertEqual(len(model.stats), 2)
                    self.assertEqual(len(set(model.stats)), 1)
                    self.assertEqual(model.closes, [model.stats[0]])
                    self.assertEqual(model.fd_rows, {})

    def test_truncated_regular_origin_cannot_admit_its_short_capture(self):
        for role in ("source", "mirrors"):
            with self.subTest(role=role):
                model = OriginDescriptorModel()
                model.metadata[role]["st_size"] += 1
                origin = owner.SOURCE if role == "source" else owner.MIRRORS
                with (
                    origin_ports(model),
                    self.assertRaisesRegex(RuntimeError, "changed during capture"),
                ):
                    owner.read_owned_origin(origin, role)
                self.assertEqual(len(model.closes), 1)
                self.assertEqual(model.fd_rows, {})

    def test_close_refusal_without_primary_never_returns_bytes_or_retries_close(self):
        for role in ("source", "mirrors"):
            with self.subTest(role=role):
                model = OriginDescriptorModel()
                failure = OSError("Controlled exact close refusal")
                model.close_error = failure
                origin = owner.SOURCE if role == "source" else owner.MIRRORS
                with origin_ports(model), self.assertRaises(OSError) as caught:
                    owner.read_owned_origin(origin, role)
                self.assertIs(caught.exception, failure)
                self.assertEqual(len(model.closes), 1)
                self.assertEqual(len(model.fd_rows), 1)

    def test_primary_read_error_and_cancellation_survive_secondary_close_refusal(self):
        for role in ("source", "mirrors"):
            for primary in (
                OSError("Controlled read refusal"),
                KeyboardInterrupt(),
                SystemExit(29),
            ):
                with self.subTest(role=role, kind=type(primary).__name__):
                    model = OriginDescriptorModel()
                    model.read_error = primary
                    model.close_error = OSError("Controlled secondary close refusal")
                    origin = owner.SOURCE if role == "source" else owner.MIRRORS
                    with origin_ports(model), self.assertRaises(type(primary)) as caught:
                        owner.read_owned_origin(origin, role)
                    self.assertIs(caught.exception, primary)
                    self.assertEqual(len(model.closes), 1)
                    self.assertIn(
                        "Ubuntu archive origin descriptor close refused: " + role,
                        caught.exception.__notes__,
                    )

    def test_new_close_cancellation_supersedes_ordinary_primary_without_retry(self):
        for role in ("source", "mirrors"):
            for cancellation in (KeyboardInterrupt(), SystemExit(31)):
                with self.subTest(role=role, kind=type(cancellation).__name__):
                    model = OriginDescriptorModel()
                    model.read_error = OSError("Controlled read refusal")
                    model.close_error = cancellation
                    origin = owner.SOURCE if role == "source" else owner.MIRRORS
                    with origin_ports(model), self.assertRaises(type(cancellation)) as caught:
                        owner.read_owned_origin(origin, role)
                    self.assertIs(caught.exception, cancellation)
                    self.assertEqual(len(model.closes), 1)

    def test_actual_entry_rejects_oversized_mirror_before_key_namespace_or_apt(self):
        raw = VALID.replace(
            b"http://azure.archive.ubuntu.com/ubuntu/", owner.MIRROR_URI.encode("ascii")
        )
        model = OriginDescriptorModel(source=raw)
        model.metadata["mirrors"]["st_size"] = 65537
        with (
            origin_ports(model),
            patch.object(owner.sys, "platform", "linux"),
            patch.object(owner.os, "geteuid", return_value=0, create=True),
            patch.object(
                owner,
                "read_pinned_keyring",
                side_effect=AssertionError("Origin refusal reached key capture"),
            ) as key,
            patch.object(
                owner, "acquire", side_effect=AssertionError("Origin refusal reached namespace")
            ) as acquire,
        ):
            with self.assertRaisesRegex(ValueError, "origin size refused: mirrors"):
                owner.main(["luajit"])
        self.assertEqual([role for role, _ in model.opens], ["source", "mirrors"])
        self.assertEqual(len(model.closes), 2)
        self.assertEqual(model.fd_rows, {})
        key.assert_not_called()
        acquire.assert_not_called()


class ActiveOriginAndCleanupControls(unittest.TestCase):
    def test_comment_only_mirror_uri_keeps_actual_direct_entry_and_private_source(self):
        raw = VALID + b"# diagnostic " + owner.MIRROR_URI.encode("ascii") + b"\n"
        model = OriginDescriptorModel(source=raw)
        with (
            origin_ports(model),
            patch.object(owner.sys, "platform", "linux"),
            patch.object(owner.os, "geteuid", return_value=0, create=True),
            patch.object(owner, "read_pinned_keyring", return_value=CANONICAL),
            patch.object(owner, "acquire") as acquire,
        ):
            owner.main(["luajit"])
        acquire.assert_called_once_with(raw, ["luajit"], keyring=CANONICAL, mirrors=None)
        self.assertEqual([role for role, _ in model.opens], ["source"])
        calls, roots = [], []

        def execute(argv, *, check, timeout):
            self.assertTrue(check)
            source = next(
                value.split("=", 1)[1]
                for value in argv
                if value.startswith("Dir::Etc::SourceList=")
            )
            directory = Path(source).parent
            self.assertFalse((directory / "apt-mirrors.txt").exists())
            self.assertEqual(
                Path(source).read_bytes(),
                raw.replace(
                    owner.KEYRING_NAME.encode("ascii"),
                    str(directory / "ubuntu-archive-keyring.gpg").encode("utf-8"),
                ),
            )
            roots.append(directory)
            calls.append(argv)

        acquire_as_root(raw, ["luajit"], execute, keyring=CANONICAL)
        self.assertEqual(len(calls), 3)
        self.assertFalse(roots[0].exists())

    def test_mixed_stanzas_select_only_the_active_mirror_and_preserve_full_source(self):
        raw = (
            VALID
            + b"\n"
            + VALID.replace(
                b"http://azure.archive.ubuntu.com/ubuntu/", owner.MIRROR_URI.encode("ascii")
            )
        )
        model = OriginDescriptorModel(source=raw)
        with (
            origin_ports(model),
            patch.object(owner.sys, "platform", "linux"),
            patch.object(owner.os, "geteuid", return_value=0, create=True),
            patch.object(owner, "read_pinned_keyring", return_value=CANONICAL),
            patch.object(owner, "acquire") as acquire,
        ):
            owner.main(["./owned.deb"])
        acquire.assert_called_once_with(raw, ["./owned.deb"], keyring=CANONICAL, mirrors=MIRRORS)
        self.assertEqual([role for role, _ in model.opens], ["source", "mirrors"])
        self.assertEqual(model.fd_rows, {})
        self.assertEqual(owner.admitted_source(raw, MIRRORS), raw)

    def cleanup_report_case(self, report_error):
        roots = []
        original_temporary = owner.tempfile.TemporaryDirectory
        primary = subprocess.CalledProcessError(100, ["apt-get", "update"])

        class RefusedCleanup:
            def __init__(self, *args, **kwargs):
                self.native = original_temporary(*args, **kwargs)
                self.name = self.native.name
                roots.append(Path(self.name))

            def cleanup(self):
                self.native.cleanup()
                raise OSError("Controlled cleanup refusal after exact namespace retirement")

        class RefusedReporter:
            def write(self, text):
                raise report_error

        def execute(argv, *, check, timeout):
            self.assertTrue(check)
            raise primary

        with (
            patch.object(owner.tempfile, "TemporaryDirectory", RefusedCleanup),
            patch.object(owner.sys, "stderr", RefusedReporter()),
        ):
            expected = (
                type(report_error)
                if isinstance(report_error, (KeyboardInterrupt, SystemExit))
                else type(primary)
            )
            with self.assertRaises(expected) as caught:
                acquire_as_root(VALID, ["luajit"], execute, keyring=CANONICAL)
        self.assertEqual(len(roots), 1)
        self.assertFalse(roots[0].exists())
        return primary, caught.exception

    def test_closed_stderr_cannot_replace_actual_apt_status_or_cleanup_refusal(self):
        primary, observed = self.cleanup_report_case(ValueError("Controlled closed stderr"))
        self.assertIs(observed, primary)
        self.assertEqual(observed.returncode, 100)
        self.assertIn("Ubuntu private authority cleanup refused", observed.__notes__)
        self.assertIn("Ubuntu private authority cleanup reporting unavailable", observed.__notes__)

    def test_new_optional_reporting_cancellation_is_not_swallowed(self):
        for cancellation in (KeyboardInterrupt(), SystemExit(37)):
            with self.subTest(kind=type(cancellation).__name__):
                _, observed = self.cleanup_report_case(cancellation)
                self.assertIs(observed, cancellation)


class PrivateOwnerPortControls(unittest.TestCase):
    def test_nonroot_runner_ownership_is_modeled_only_inside_the_exact_fixture(self):
        native_lstat, native_fstat = Path.lstat, owner.os.fstat

        def runner_fstat(descriptor):
            return PrivateAuthorityMetadata(native_fstat(descriptor), 1001)

        def runner_metadata(path, *args, **kwargs):
            return PrivateAuthorityMetadata(native_lstat(path, *args, **kwargs), 1001)

        with owner.tempfile.TemporaryDirectory(prefix="unowned-archive-control-") as sibling:
            foreign = Path(sibling) / "foreign-keyring.gpg"
            foreign.write_bytes(CANONICAL)
            foreign.chmod(0o444)
            with (
                patch.object(Path, "lstat", runner_metadata),
                patch.object(owner.os, "fstat", runner_fstat),
                patch.object(owner.os, "getuid", return_value=1001, create=True),
                private_owner_ports() as roots,
            ):
                with owner.tempfile.TemporaryDirectory(prefix="ergopti-ubuntu-apt-") as admitted:
                    directory = Path(admitted)
                    keyring = directory / "ubuntu-archive-keyring.gpg"
                    with keyring.open("xb") as stream:
                        if stream.write(CANONICAL) != len(CANONICAL):
                            raise AssertionError("Constructed private keyring write refused")
                    keyring.chmod(0o444)
                    directory.chmod(0o555)
                    self.assertEqual(roots, [directory])
                    self.assertEqual(keyring.lstat().st_uid, 0)
                    self.assertEqual(keyring.lstat().st_mode, native_lstat(keyring).st_mode)
                    owner.require_owned(keyring.lstat(), "private-keyring")
                    owner.require_owned(directory.lstat(), "private-namespace", directory=True)
                    self.assertEqual(foreign.lstat().st_uid, 1001)
                    with self.assertRaisesRegex(RuntimeError, '"uid": 1001'):
                        owner.require_owned(foreign.lstat(), "private-keyring")
                    keyring.chmod(0o666)
                    with self.assertRaisesRegex(RuntimeError, "ownership refused"):
                        owner.require_owned(keyring.lstat(), "private-keyring")
                    with self.assertRaisesRegex(RuntimeError, "ownership refused"):
                        owner.require_owned(directory.lstat(), "private-keyring")

    def test_unowned_private_authority_still_refuses_before_dispatch_and_is_retired(self):
        with private_owner_ports(uid=1001) as roots:
            with self.assertRaisesRegex(RuntimeError, '"uid": 1001'):
                owner.acquire(
                    VALID,
                    ["luajit"],
                    lambda *a, **k: self.fail("Unowned private authority reached APT"),
                    keyring=CANONICAL,
                )
        self.assertEqual(len(roots), 1)
        self.assertFalse(roots[0].exists())

    def test_private_owner_identity_does_not_promote_foreign_or_replaced_authorities(self):
        native_temporary = owner.tempfile.TemporaryDirectory
        native_lstat, native_fstat = Path.lstat, owner.os.fstat
        observations = {}

        def facts(metadata, **changes):
            result = {
                name: getattr(metadata, name) for name in dir(metadata) if name.startswith("st_")
            }
            result.update(changes)
            return SimpleNamespace(**result)

        def observed_lstat(path):
            return facts(native_lstat(path), **{"st_uid": 1001, **observations.get(path, {})})

        def observed_fstat(descriptor):
            return facts(native_fstat(descriptor), st_uid=1001)

        with native_temporary(prefix="foreign-archive-control-") as sibling:
            sibling = Path(sibling)
            foreign = sibling / "ubuntu-archive-keyring.gpg"
            foreign.write_bytes(b"foreign original")
            foreign.chmod(0o444)
            with (
                patch.object(Path, "lstat", observed_lstat),
                patch.object(owner.os, "fstat", observed_fstat),
                patch.object(owner.os, "getuid", return_value=1001, create=True),
                private_owner_ports() as roots,
            ):
                with owner.tempfile.TemporaryDirectory(prefix="ergopti-ubuntu-apt-") as name:
                    root = Path(name)
                    root.chmod(0o755)
                    self.assertEqual(roots, [root])
                    self.assertEqual(root.lstat().st_uid, 0)
                    self.assertEqual(foreign.lstat().st_uid, 1001)
                    with self.assertRaises(RuntimeError):
                        owner.require_owned(foreign.lstat(), "private-keyring")
                    # Neither a source-shaped child nor a private-named non-exclusive write is owned.
                    for leaf in ("source-control", "ubuntu.sources", "apt-mirrors.txt"):
                        with self.subTest(kind="foreign-child", leaf=leaf):
                            path = root / leaf
                            path.write_bytes(b"foreign child")
                            path.chmod(0o444)
                            self.assertEqual(path.lstat().st_uid, 1001)
                            with self.assertRaises(RuntimeError):
                                owner.require_owned(path.lstat(), "private-source")
                    keyring = root / "ubuntu-archive-keyring.gpg"
                    with keyring.open("xb") as stream:
                        stream.write(b"owned exclusive bytes")
                    keyring.chmod(0o444)
                    self.assertEqual(keyring.lstat().st_uid, 0)
                    owner.require_owned(keyring.lstat(), "private-keyring")
                    # Type and UID observations change without changing dev/ino.
                    for changes in (
                        {"st_mode": stat.S_IFLNK | 0o777},
                        {"st_mode": stat.S_IFDIR | 0o555},
                        {"st_uid": 1002},
                    ):
                        with self.subTest(kind="file-observation", changes=changes):
                            observations[keyring] = changes
                            self.assertEqual(keyring.lstat().st_uid, changes.get("st_uid", 1001))
                            with self.assertRaises(RuntimeError):
                                owner.require_owned(keyring.lstat(), "private-keyring")
                    observations.clear()
                    keyring.chmod(0o644)
                    keyring.rename(root / "retained-keyring")
                    keyring.write_bytes(b"foreign replacement")
                    keyring.chmod(0o444)
                    with self.subTest(kind="replaced-file"):
                        self.assertEqual(keyring.lstat().st_uid, 1001)
                        with self.assertRaises(RuntimeError):
                            owner.require_owned(keyring.lstat(), "private-keyring")
                    for changes in (
                        {"st_mode": stat.S_IFREG | 0o444},
                        {"st_mode": stat.S_IFLNK | 0o777},
                        {"st_uid": 1002},
                    ):
                        with self.subTest(kind="root-observation", changes=changes):
                            observations[root] = changes
                            self.assertEqual(root.lstat().st_uid, changes.get("st_uid", 1001))
                            with self.assertRaises(RuntimeError):
                                owner.require_owned(
                                    root.lstat(), "private-namespace", directory=True
                                )
                    observations.clear()
                    root.rename(sibling / "retained-namespace")
                    root.mkdir(mode=0o755)
                    replacement = root / "ubuntu-archive-keyring.gpg"
                    with replacement.open("xb") as stream:
                        stream.write(b"foreign namespace replacement")
                    replacement.chmod(0o444)
                    with self.subTest(kind="replaced-root"):
                        self.assertEqual(root.lstat().st_uid, 1001)
                        self.assertEqual(replacement.lstat().st_uid, 1001)
                        with self.assertRaises(RuntimeError):
                            owner.require_owned(root.lstat(), "private-namespace", directory=True)
                        with self.assertRaises(RuntimeError):
                            owner.require_owned(replacement.lstat(), "private-keyring")


class ArchiveCacheControls(unittest.TestCase):
    """The cross-run archive cache admits only bytes the signed index names."""

    GOOD = b"signed archive bytes"
    STALE = b"same-size poisoned!!"

    def plan_line(self, name, raw):
        return "'http://azure.archive.ubuntu.com/ubuntu/pool/%s' %s %d MD5Sum:%s" % (
            name,
            name,
            len(raw),
            hashlib.md5(raw).hexdigest(),
        )

    def index(self, names):
        """The signed-index stanzas apt-cache shows: the genuine bytes' SHA256."""
        return "\n\n".join(
            "Package: %s\nFilename: pool/main/%s\nSize: %d\nSHA256: %s"
            % (name.split("_")[0], name, len(self.GOOD), hashlib.sha256(self.GOOD).hexdigest())
            for name in names
        )

    def run_cached(self, restored_files, listing, downloaded):
        """Drive one acquisition; the fake install writes what APT would download."""
        import tempfile

        with tempfile.TemporaryDirectory() as folder:
            cache = Path(folder)
            for half in ("restored", "used"):
                (cache / half).mkdir()
            for name, raw in restored_files.items():
                target = cache / "restored" / name
                if isinstance(raw, Path):
                    target.symlink_to(raw)
                else:
                    target.write_bytes(raw)
            seen = {}

            def execute(argv, *, check, timeout):
                if "--download-only" in argv:
                    archives = (
                        Path(next(v.split("=", 1)[1] for v in argv if v.startswith("Dir::Cache=")))
                        / "archives"
                    )
                    seen["before"] = sorted(p.name for p in archives.glob("*.deb"))
                    for name in downloaded:
                        if not (archives / name).exists():
                            (archives / name).write_bytes(self.GOOD)

            def capture(argv, **kwargs):
                self.assertEqual(kwargs["timeout"], owner.APT_COMMAND_TIMEOUT_SECONDS)
                if argv[0] == "/usr/bin/apt-cache":
                    selectors = argv[argv.index("show") + 1 :]
                    seen["selectors"] = selectors
                    return SimpleNamespace(stdout=self.index(downloaded))
                self.assertIn("--print-uris", argv)
                return SimpleNamespace(stdout=listing)

            acquire_as_root(
                VALID,
                ["-y", "xdotool"],
                execute,
                keyring=CANONICAL,
                deb_cache=str(cache),
                capture=capture,
            )
            seen["used"] = {p.name: p.read_bytes() for p in (cache / "used").glob("*.deb")}
            return seen

    def test_a_stopped_install_keeps_the_archives_it_completed(self):
        # 2026-11-05: a slow mirror stopped the same install three runs in a row,
        # each from zero; the completed archives now seed the next run.
        import tempfile

        listing = "\n".join(
            [
                self.plan_line("xdotool_1%3a3.2_amd64.deb", self.GOOD),
                self.plan_line("libxdo3_1%3a3.2_amd64.deb", self.GOOD),
            ]
        )
        with tempfile.TemporaryDirectory() as folder:
            cache = Path(folder)
            for half in ("restored", "used"):
                (cache / half).mkdir()

            def execute(argv, *, check, timeout):
                if "--download-only" in argv:
                    archives = (
                        Path(next(v.split("=", 1)[1] for v in argv if v.startswith("Dir::Cache=")))
                        / "archives"
                    )
                    (archives / "xdotool_1%3a3.2_amd64.deb").write_bytes(self.GOOD)
                    (archives / "partial" / "libxdo3_1%3a3.2_amd64.deb").write_bytes(b"half")
                    raise subprocess.TimeoutExpired(argv, timeout)

            def capture(argv, **kwargs):
                if argv[0] == "/usr/bin/apt-cache":
                    return SimpleNamespace(
                        stdout=self.index(
                            ["xdotool_1%3a3.2_amd64.deb", "libxdo3_1%3a3.2_amd64.deb"]
                        )
                    )
                return SimpleNamespace(stdout=listing)

            with self.assertRaises(subprocess.TimeoutExpired):
                acquire_as_root(
                    VALID,
                    ["-y", "xdotool"],
                    execute,
                    keyring=CANONICAL,
                    deb_cache=str(cache),
                    capture=capture,
                )
            self.assertEqual(
                sorted(p.name for p in (cache / "used").glob("*.deb")),
                ["xdotool_1%3a3.2_amd64.deb"],
            )

    def test_the_callers_deadline_stops_the_acquisition_without_a_retry(self):
        # 2026-12-23: Wine at 70 KB/s outlasted its job, which kept nothing.
        calls = []

        def download(_arguments):
            def execute(argv, *, check, timeout):
                calls.append(argv)
                time.sleep(30)

            owner.run_network_call(execute, ["apt-get"], "download", lambda _delay: None)

        with self.assertRaises(owner.DeadlineReached):
            owner.within_deadline(["--deadline-seconds=1", "wine"], download)
        self.assertEqual(calls, [["apt-get"]])
        self.assertEqual(signal.alarm(0), 0, "no alarm outlives the acquisition")

    def test_the_deadline_is_the_callers_alone_and_reaches_no_apt_call(self):
        seen = []
        owner.within_deadline(["--deadline-seconds=60", "-y", "wine"], seen.append)
        owner.within_deadline(["-y", "wine"], seen.append)
        self.assertEqual(seen, [["-y", "wine"], ["-y", "wine"]])
        with self.assertRaises(ValueError):
            owner.package_arguments(["--deadline-seconds=60", "wine"])

    def test_hash_matching_archives_are_reused_and_every_used_one_is_kept(self):
        listing = "\n".join(
            [
                self.plan_line("xdotool_1%3a3.2_amd64.deb", self.GOOD),
                self.plan_line("libxdo3_1%3a3.2_amd64.deb", self.GOOD),
            ]
        )
        seen = self.run_cached(
            {"xdotool_1%3a3.2_amd64.deb": self.GOOD},
            listing,
            ["xdotool_1%3a3.2_amd64.deb", "libxdo3_1%3a3.2_amd64.deb"],
        )
        self.assertEqual(seen["before"], ["xdotool_1%3a3.2_amd64.deb"])
        self.assertEqual(seen["selectors"], ["xdotool=1:3.2", "libxdo3=1:3.2"])
        self.assertEqual(
            seen["used"],
            {"xdotool_1%3a3.2_amd64.deb": self.GOOD, "libxdo3_1%3a3.2_amd64.deb": self.GOOD},
        )

    def test_same_size_foreign_bytes_and_links_are_never_seeded(self):
        name = "xdotool_1%3a3.2_amd64.deb"
        import tempfile

        with tempfile.TemporaryDirectory() as outside:
            real = Path(outside) / "real.deb"
            real.write_bytes(self.GOOD)
            for cached in (self.STALE, real):
                seen = self.run_cached({name: cached}, self.plan_line(name, self.GOOD), [name])
                self.assertEqual(seen["before"], [])
                self.assertEqual(seen["used"], {name: self.GOOD})

    def test_an_unknown_download_plan_line_refuses_before_install(self):
        with self.assertRaises(ValueError):
            self.run_cached({}, "Inst xdotool (1:3.2 Ubuntu:24.04)", [])
        with self.assertRaises(ValueError):
            owner.planned_archives("'http://x/a/../b.deb' ../b.deb 3 MD5Sum:00")


if __name__ == "__main__":
    unittest.main()
