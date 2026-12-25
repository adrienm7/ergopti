# packages/services/ai/tests/macos/unit/python/ollama_runtime/test_managed_ollama_runtime_install_mutation.py
"""Installation, replacement and sessions of the managed Ollama runtime."""

import contextlib
import io
import json
import os
from pathlib import Path
import stat
import subprocess
import tarfile
import unittest
from unittest.mock import patch

from managed_ollama_runtime_sandbox import (
    FILENAME,
    MARGIN,
    RECEIPT_NAME,
    RELEASE_URL,
    SOURCE_COMMIT,
    NativeHTTPError,
    RuntimeCase,
    Sandbox,
    digest,
    tree,
)

LOOPBACK_URL = "http://127.0.0.1:8123/any/" + FILENAME
LIMITS = {"connect_timeout": 6.0, "minimum_bytes_per_second": 1}


class InstallCase(RuntimeCase):
    def use(self, sandbox):
        super().use(sandbox)
        self.target = sandbox.target
        self.stderr = io.StringIO()
        # The transfer keeps its own clock, so its deadline is a real one.
        sandbox.clock[0] = self.runtime.BOOTSTRAP.time.monotonic()
        self.deadline = sandbox.clock[0] + 60.0

    def install(self, *arguments, **options):
        with contextlib.redirect_stderr(self.stderr):
            return self.runtime.install(self.deadline, 5.0, *arguments, **(LIMITS | options))

    def assert_installed(self, binary):
        """The published folder holds the archive and its receipt, and no stage remains."""
        self.assertEqual(binary, self.target / "ollama")
        receipt = json.dumps(self.sandbox.receipt(), sort_keys=True) + "\n"
        expected = self.sandbox.files | {RECEIPT_NAME: receipt.encode(), "lib": None}
        self.assertEqual(tree(self.target), expected)
        self.assertEqual(os.listdir(self.sandbox.support), [self.target.name])


# ===============================
# ======= First install =========
# ===============================


class FirstInstall(InstallCase):
    def test_release_is_downloaded_verified_and_published(self):
        synced = []
        actual = os.fsync

        def fsync(descriptor):
            synced.append(os.fstat(descriptor).st_size)
            actual(descriptor)

        mask = os.umask(0)
        try:
            with patch.object(os, "fsync", fsync):
                self.assert_installed(self.install())
        finally:
            os.umask(mask)
        receipt = self.target / RECEIPT_NAME
        self.assertEqual(synced, [len(self.sandbox.archive), receipt.stat().st_size])
        self.assertEqual(stat.S_IMODE(receipt.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(self.sandbox.support.stat().st_mode), 0o700)
        self.assertEqual(self.stderr.getvalue(), "")

        ((url, options),) = self.sandbox.transport.requests
        self.assertEqual(url, RELEASE_URL)
        self.assertEqual(options["idle_timeout"], 5.0)
        self.assertIs(options["direct"], False)
        self.assertLessEqual(options["timeout"], 60.0)
        self.assertGreater(options["timeout"], 30.0)

        ((stage, destination, flags),) = self.sandbox.library.calls
        self.assertEqual((destination, flags), (self.target, 4))
        self.assertEqual((stage.name, stage.parents[1]), ("runtime", self.sandbox.support))
        self.assertTrue(stage.parent.name.startswith(".ollama-native-http-"))
        checked = [str(stage / "ollama"), str(stage / "ollama"), str(self.target / "ollama")]
        self.assertEqual(self.sandbox.codesign.checked, checked)
        self.assertEqual(self.sandbox.volumes, [self.sandbox.support])

    def test_relay_receives_the_transfer_limits(self):
        started = []

        def curl(arguments, **options):
            started.append(arguments)
            raise PermissionError("no curl")

        with patch.dict(os.environ, {"https_proxy": "http://relay.invalid:1"}):
            with patch.object(subprocess, "Popen", curl):
                with self.assertRaises(PermissionError) as caught:
                    self.install(connect_timeout=6.5, minimum_bytes_per_second=321)
        ((*arguments,),) = started
        for name, value in (
            ("--connect-timeout", "6.5"),
            ("--speed-limit", "321"),
            ("--speed-time", "5"),
        ):
            self.assertEqual(arguments[arguments.index(name) + 1], value)
        self.assertEqual(caught.exception.ergopti_install_phase, "download")

    def test_missing_transfer_limits_are_refused_before_the_transfer(self):
        for options in (
            {"connect_timeout": None},
            {"minimum_bytes_per_second": None},
            {"minimum_bytes_per_second": 0},
            {"minimum_bytes_per_second": -1},
            {"minimum_bytes_per_second": True},
        ):
            with self.subTest(options=options):
                failure = self.refuse("protocol", self.install, **options)
                self.assertFalse(hasattr(failure, "ergopti_install_phase"))
        install, limits = self.runtime.install, {"minimum_bytes_per_second": 1}
        self.refuse("protocol", install, self.deadline, 5.0, **limits)
        self.refuse("protocol", install, self.deadline, 5.0, connect_timeout=6.0)
        self.assertEqual(self.sandbox.transport.requests, [])
        self.assertEqual(os.listdir(self.sandbox.support), [])

    def test_failed_transfer_is_marked_and_leaves_nothing(self):
        for failure in (NativeHTTPError("offline"), KeyboardInterrupt()):
            with self.subTest(failure=failure):
                self.sandbox.transport.failure = failure
                with self.assertRaises(type(failure)) as caught:
                    self.install()
                self.assertIs(caught.exception, failure)
                self.assertEqual(failure.ergopti_install_phase, "download")
                self.assertEqual(os.listdir(self.sandbox.support), [])

    def test_transfer_must_have_the_size_the_catalogue_pins(self):
        for change in (-1, 1):
            with self.subTest(change=change):
                size = len(self.sandbox.archive) + change
                self.sandbox.write_metadata(asset={"bytes": size})
                with self.assertRaises(self.runtime.BOOTSTRAP.BootstrapFailure) as caught:
                    self.install()
                self.assertEqual(caught.exception.reason, "integrity")
                self.assertFalse(self.target.exists())

    def test_volume_must_hold_archive_runtime_and_margin_before_the_transfer(self):
        needed = len(self.sandbox.archive) + self.sandbox.unpacked + MARGIN
        self.sandbox.free = needed - 1
        self.refuse("install_disk_full", self.install)
        self.assertEqual(self.sandbox.transport.requests, [])
        self.assertIn(
            "needs %d free bytes, %d are free" % (needed, needed - 1), self.stderr.getvalue()
        )
        self.sandbox.free = needed
        self.assert_installed(self.install())

    def test_linked_support_folder_is_refused(self):
        elsewhere = self.sandbox.root / "elsewhere"
        elsewhere.mkdir()
        self.sandbox.support.parent.mkdir(parents=True)
        self.sandbox.support.symlink_to(elsewhere)
        self.refuse("runtime", self.install)
        self.assertEqual(self.sandbox.volumes, [])
        self.assertEqual(os.listdir(elsewhere), [])


class ArchiveContent(InstallCase):
    def fail(self, files):
        self.use(Sandbox(self, files=files))
        with self.assertRaises(Exception) as caught:
            self.install()
        self.assertEqual(self.sandbox.library.calls, [])
        self.assertEqual(os.listdir(self.sandbox.support), [])
        return caught.exception

    def test_member_outside_the_stage_is_refused(self):
        # Whatever this Python's own default: some versions extract every member.
        trusting = staticmethod(tarfile.fully_trusted_filter)
        with patch.object(tarfile.TarFile, "extraction_filter", trusting):
            failure = self.fail({"../outside": b"escaped"})
        self.assertEqual(type(failure).__name__, "OutsideDestinationError")

    def test_archive_cannot_bring_its_own_receipt_or_more_files(self):
        for name in (RECEIPT_NAME, "extra"):
            with self.subTest(name=name):
                self.assertEqual(self.fail({name: b"{}"}).args, ("runtime",))

    def test_each_verification_can_refuse_the_publication(self):
        for exits, published in (([1], 0), ([0, 1], 0), ([0, 0, 1], 1)):
            with self.subTest(exits=exits):
                self.use(Sandbox(self))
                self.sandbox.codesign.exits = list(exits)
                failure = self.refuse("signature", self.install)
                self.assertFalse(hasattr(failure, "ergopti_install_phase"))
                self.assertEqual(len(self.sandbox.library.calls), published)


class Publication(InstallCase):
    def test_folder_that_appears_meanwhile_survives(self):
        self.sandbox.transport.before_answer = lambda: self.sandbox.place(
            files={"foreign": b"someone else"}
        )
        self.refuse("publish", self.install)
        self.assertEqual(tree(self.target), {"foreign": b"someone else"})
        self.assertEqual(os.listdir(self.sandbox.support), [self.target.name])


# ====================================
# ======= Unpublished assets =========
# ====================================


class Unpublished(InstallCase):
    def test_archive_of_the_developer_clone_is_installed_without_a_request(self):
        self.sandbox.write_metadata(url="", mode="unpublished-ci")
        self.refuse("unavailable", self.install)
        path = self.sandbox.developer_archive()
        self.assert_installed(self.install())
        self.assertEqual(self.sandbox.transport.requests, [])
        self.assertEqual(path.read_bytes(), self.sandbox.archive)

    def test_changed_archive_of_the_clone_is_a_failed_transfer(self):
        self.sandbox.write_metadata(url="", mode="unpublished-ci")
        path = self.sandbox.developer_archive()
        path.write_bytes(self.sandbox.archive[:-1] + b"?")
        failure = self.refuse("checksum", self.install)
        self.assertEqual(failure.ergopti_install_phase, "download")

    def test_loopback_fixture_serves_an_unpublished_catalogue(self):
        self.sandbox.write_metadata(url="", mode="unpublished-ci")
        self.assert_installed(self.install(LOOPBACK_URL))
        ((url, options),) = self.sandbox.transport.requests
        self.assertEqual((url, options["direct"]), (LOOPBACK_URL, True))

    def test_any_other_fixture_is_refused(self):
        self.sandbox.write_metadata(url="", mode="unpublished-ci")
        for url in (
            "https://127.0.0.1:8123/" + FILENAME,
            "http://127.0.0.2:8123/" + FILENAME,
            "http://127.0.0.1/" + FILENAME,
            "http://127.0.0.1:0/" + FILENAME,
            "http://user@127.0.0.1:8123/" + FILENAME,
            "http://:secret@127.0.0.1:8123/" + FILENAME,
            LOOPBACK_URL + "#part",
            "http://127.0.0.1:8123/%s/other" % FILENAME,
            "",
        ):
            with self.subTest(url=url):
                self.refuse("unavailable", self.install, url)
        self.assertEqual(self.sandbox.transport.requests, [])
        self.assertFalse(self.sandbox.support.exists())

    def test_fixture_cannot_replace_a_published_or_planned_asset(self):
        for url, mode in ((RELEASE_URL, "unpublished-ci"), ("", "planned-release")):
            with self.subTest(url=url, mode=mode):
                self.sandbox.write_metadata(url=url, mode=mode)
                self.refuse("unavailable", self.install, LOOPBACK_URL)
        self.assertEqual(self.sandbox.transport.requests, [])


# ====================================
# ======= An existing folder =========
# ====================================


class ExistingFolder(InstallCase):
    def assert_kept(self, before):
        self.assertEqual(tree(self.sandbox.support), before)
        self.assertEqual(self.sandbox.transport.requests, [])
        self.assertEqual(self.sandbox.library.calls, [])

    def test_current_install_is_verified_in_place(self):
        self.sandbox.place(receipt=self.sandbox.receipt())
        before = tree(self.sandbox.support)
        self.assertEqual(self.install(), self.target / "ollama")
        self.assertEqual(self.sandbox.codesign.checked, [str(self.target / "ollama")])
        self.assert_kept(before)

    def test_changed_current_install_is_refused_and_kept(self):
        self.sandbox.place(receipt=self.sandbox.receipt())
        (self.target / "lib/runner.dylib").write_bytes(b"changed")
        before = tree(self.sandbox.support)
        self.refuse("runtime", self.install)
        self.assert_kept(before)

    def test_foreign_entries_are_refused_and_kept(self):
        earlier = self.sandbox.place_earlier()
        moved = earlier.rename(self.sandbox.root / "moved")

        def dangling():
            self.target.symlink_to(self.sandbox.root / "absent")

        def linked():
            self.target.symlink_to(moved)

        def plain_file():
            self.target.write_bytes(b"a file")

        def without_receipt():
            self.sandbox.place(files={"foreign": b"kept"})

        def linked_receipt():
            self.sandbox.place(files={"foreign": b"kept"})
            (self.target / RECEIPT_NAME).symlink_to(moved / RECEIPT_NAME)

        for lay in (dangling, linked, plain_file, without_receipt, linked_receipt):
            with self.subTest(entry=lay.__name__):
                lay()
                before = tree(self.sandbox.support)
                self.refuse("runtime", self.install)
                self.assert_kept(before)
                if self.target.is_dir() and not self.target.is_symlink():
                    for path in self.target.iterdir():
                        path.unlink()
                    self.target.rmdir()
                else:
                    self.target.unlink()

    def test_current_receipt_reached_through_a_link_is_refused_and_kept(self):
        # The license is the one file no digest pins, so it can carry a receipt.
        text = json.dumps(self.sandbox.receipt()).encode()
        self.sandbox.place(receipt=self.sandbox.receipt())
        (self.target / "LICENSE.ollama").write_bytes(text)
        (self.target / RECEIPT_NAME).unlink()
        (self.target / RECEIPT_NAME).symlink_to("LICENSE.ollama")
        before = tree(self.sandbox.support)
        self.refuse("runtime", self.install)
        self.assert_kept(before)

    def test_fixture_url_without_a_path_is_refused(self):
        self.sandbox.write_metadata(url="", mode="unpublished-ci")
        self.refuse("unavailable", self.install, "http://127.0.0.1:8123")

    def test_unreadable_receipt_is_refused_and_kept(self):
        self.sandbox.place(files={RECEIPT_NAME: b"not json"})
        before = tree(self.sandbox.support)
        self.refuse("metadata", self.install)
        self.assert_kept(before)


class Replacement(InstallCase):
    def setUp(self):
        super().setUp()
        self.sandbox.place_earlier()
        self.before = tree(self.target)

    def assert_restored(self):
        self.assertEqual(tree(self.target), self.before)
        self.assertEqual(os.listdir(self.sandbox.support), [self.target.name])

    def test_earlier_install_is_exchanged_then_removed(self):
        self.assert_installed(self.install())
        ((stage, destination, flags),) = self.sandbox.library.calls
        self.assertEqual((stage.name, destination, flags), ("runtime", self.target, 2))
        self.assertEqual(
            self.stderr.getvalue(), "Managed Ollama runtime replaced an earlier owned install.\n"
        )

    def test_folder_changed_since_its_admission_is_kept(self):
        def replace():
            self.target.rename(self.sandbox.root / "earlier")
            self.sandbox.place(files={"foreign": b"someone else"})

        self.sandbox.transport.before_answer = replace
        self.refuse("publish", self.install)
        self.assertEqual(tree(self.target), {"foreign": b"someone else"})
        self.assertEqual(self.sandbox.library.calls, [])

    def test_refused_exchange_keeps_the_earlier_install(self):
        self.sandbox.library.refused = {1}
        self.refuse("publish", self.install)
        self.assertEqual(len(self.sandbox.library.calls), 1)
        self.assert_restored()

    def test_unverified_replacement_is_rolled_back(self):
        for planned, expected in ((1, self.refusal), (KeyboardInterrupt(), KeyboardInterrupt)):
            with self.subTest(planned=planned):
                self.sandbox.library.calls.clear()
                self.sandbox.codesign.exits = [0, 0, planned]
                with self.assertRaises(expected) as caught:
                    self.install()
                if expected is self.refusal:
                    self.assertEqual(caught.exception.args, ("signature",))
                self.assertEqual([flags for _, _, flags in self.sandbox.library.calls], [2, 2])
                self.assert_restored()
                self.assertEqual(self.stderr.getvalue(), "")

    def test_failed_roll_back_is_a_publication_refusal(self):
        self.sandbox.codesign.exits = [0, 0, 1]
        self.sandbox.library.refused = {2}
        failure = self.refuse("publish", self.install)
        self.assertEqual(failure.__context__.args, ("signature",))


# =============================
# ======= Sessions ============
# =============================


class Session(InstallCase):
    def setUp(self):
        super().setUp()
        self.sandbox.place(receipt=self.sandbox.receipt())
        self.sessions = self.sandbox.support / "ollama-native-sessions"

    def create(self, port=11434):
        return self.runtime.create_session(self.deadline, port)

    def test_private_lease_binds_the_verified_binary(self):
        synced = []
        mask = os.umask(0)
        try:
            with patch.object(os, "fsync", lambda fd: synced.append(os.fstat(fd).st_size)):
                path = self.create()
        finally:
            os.umask(mask)
        self.assertIs(type(path), str)
        lease = Path(path)
        self.assertEqual(lease.parent, self.sessions)
        self.assertRegex(lease.name, r"\Adaemon-.+\.json\Z")
        self.assertEqual(stat.S_IMODE(lease.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(self.sessions.stat().st_mode), 0o700)
        text = lease.read_text(encoding="utf-8")
        data = json.loads(text)
        self.assertEqual(text, json.dumps(data, sort_keys=True) + "\n")
        self.assertEqual(synced, [len(text)])
        token = data.pop("token")
        self.assertRegex(token, r"\A[a-f0-9]{64}\Z")
        binary = (self.target / "ollama").stat()
        self.assertEqual(
            data,
            {
                "version": 1,
                "source_commit": SOURCE_COMMIT,
                "binary_sha256": digest(self.sandbox.binary),
                "asset_sha256": digest(self.sandbox.archive),
                "device": str(binary.st_dev),
                "inode": str(binary.st_ino),
                "port": "11434",
            },
        )
        self.assertEqual(self.sandbox.codesign.checked, [str(self.target / "ollama")])
        second = self.create()
        self.assertNotEqual(second, path)
        self.assertNotEqual(json.loads(Path(second).read_text())["token"], token)

    def test_only_an_unprivileged_port_is_accepted(self):
        for port in (1023, 65536, "11434", 11434.0, True, None):
            with self.subTest(port=port):
                self.refuse("session", self.create, port)
        self.assertFalse(self.sessions.exists())
        for port in (1024, 65535):
            self.assertEqual(json.loads(Path(self.create(port)).read_text())["port"], str(port))

    def test_unverified_runtime_has_no_session(self):
        (self.target / RECEIPT_NAME).write_text("{}")
        self.refuse("runtime", self.create)
        self.assertFalse(self.sessions.exists())

    def test_folder_others_can_enter_is_refused(self):
        self.sessions.mkdir()
        for bit in (0o040, 0o020, 0o010, 0o004, 0o002, 0o001):
            with self.subTest(bit=bit):
                self.sessions.chmod(0o700 | bit)
                self.refuse("session", self.create)
        self.assertEqual(os.listdir(self.sessions), [])

    def test_linked_folder_or_folder_of_another_user_is_refused(self):
        elsewhere = self.sandbox.root / "elsewhere"
        elsewhere.mkdir(mode=0o700)
        self.sessions.symlink_to(elsewhere)
        self.refuse("session", self.create)
        self.assertEqual(os.listdir(elsewhere), [])
        self.sessions.unlink()
        with patch.object(os, "geteuid", lambda: self.target.stat().st_uid + 1):
            self.refuse("session", self.create)
        self.assertEqual(os.listdir(self.sessions), [])


if __name__ == "__main__":
    unittest.main()
