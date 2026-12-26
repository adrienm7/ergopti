# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_mutation_test.py
"""Pin the Brew acceptance file facts, sandbox profiles and capture bounds."""

import unittest
import hashlib
import os
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import Temporary


class FileFactTests(Temporary):
    def test_modes_and_digests_are_independent_of_links(self):
        path = self.root / "f"
        path.write_bytes(b"abc")
        path.chmod(0o751)
        (self.root / "l").symlink_to("f")
        self.assertEqual(probe.file_mode(path), 0o751)
        self.assertEqual(probe.file_mode(self.root / "l"), 0o777)
        self.assertEqual(probe.digest(path), hashlib.sha256(b"abc").hexdigest())

    def test_owned_paths_include_the_root_and_refuse_outside(self):
        inner = self.root / "a"
        inner.mkdir()
        self.assertEqual(probe.owned_path(self.root, self.root), self.root)
        self.assertEqual(probe.owned_path(self.root, inner), inner)
        self.refuses("escapes", probe.owned_path, inner, self.root)

    def test_tree_receipt_records_every_entry_kind(self):
        self.assertIsNone(probe.tree_receipt(self.root / "absent"))
        (self.root / "d").mkdir()
        (self.root / "d/f").write_bytes(b"1")
        (self.root / "d/f").chmod(0o640)
        (self.root / "l").symlink_to("d")
        self.assertEqual(
            probe.tree_receipt(str(self.root)),
            {
                "d": {"directory": True},
                "d/f": {"sha256": hashlib.sha256(b"1").hexdigest(), "mode": 0o640},
                "l": {"link": "d"},
            },
        )
        os.mkfifo(self.root / "pipe")
        self.refuses("special file", probe.tree_receipt, self.root)

    def test_private_environment_is_exactly_the_admitted_one(self):
        with mock.patch.dict(os.environ, {"PATH": "/p", "USER": "u", "LOGNAME": "n"}, clear=True):
            environment = probe.private_environment(Path("/r x"))
        self.assertEqual(
            environment,
            {
                "PATH": "/p",
                "HOME": "/r x/home",
                "USER": "u",
                "LOGNAME": "n",
                "TMPDIR": "/r x/temp",
                "LANG": "en_US.UTF-8",
                "LC_ALL": "en_US.UTF-8",
                "SWIFT_BACKTRACE": "enable=no",
                "HOMEBREW_CACHE": "/r x/cache",
                "HOMEBREW_TEMP": "/r x/temp",
                "HOMEBREW_LOGS": "/r x/logs",
                "HOMEBREW_NO_AUTO_UPDATE": "1",
                "HOMEBREW_NO_ANALYTICS": "1",
                "HOMEBREW_NO_INSTALL_FROM_API": "1",
                "HOMEBREW_NO_ENV_HINTS": "1",
                "HOMEBREW_NO_INSTALL_CLEANUP": "1",
                "HOMEBREW_NO_BOOTSNAP": "1",
                "HOMEBREW_CURLRC": "/r x/curlrc",
                "HOMEBREW_CASK_OPTS": "\x27--appdir=/r x/apps\x27",
                "HOMEBREW_DOWNLOAD_CONCURRENCY": "2",
                "HOMEBREW_CURL_RETRIES": "0",
                "HOMEBREW_CURL_MAX_TIME": "60",
                "GIT_CONFIG_NOSYSTEM": "1",
                "GIT_CONFIG_GLOBAL": "/dev/null",
            },
        )
        with mock.patch.dict(os.environ, {}, clear=True):
            environment = probe.private_environment(Path("/r"))
        self.assertEqual(environment["PATH"], "/usr/bin:/bin:/usr/sbin:/sbin")
        self.assertEqual(environment["USER"], str(os.getuid()))
        self.assertEqual(environment["LOGNAME"], str(os.getuid()))

    def test_sandbox_profiles_are_exact(self):
        base = (
            "(version 1)\n(allow default)\n(deny file-write*)\n"
            '(allow file-write* (subpath "/o") (literal "/dev/null"))\n'
            "(deny network-outbound)\n(deny appleevent-send)\n"
            '(allow network-outbound (remote ip "localhost:*"))\n'
        )
        self.assertEqual(probe.sandbox_profile(Path("/o")), base)
        self.assertEqual(
            probe.brew_sandbox_profile(Path("/o")),
            base + '(allow process-exec (literal "/usr/bin/sandbox-exec") (with no-sandbox))\n'
            '(allow file-write* (literal "/dev/ptmx") (literal "/dev/tty") (regex #"^/dev/ttys[0-9]+$"))\n',
        )


class CaptureTests(Temporary):
    def children(self, stdout=b"o", stderr=b"e"):
        paths = (self.root / "child-1.stdout", self.root / "child-1.stderr")
        for path, data in zip(paths, (stdout, stderr)):
            path.write_bytes(data)
        identities = tuple((p.stat().st_dev, p.stat().st_ino) for p in paths)
        return SimpleNamespace(
            root=self.root, captures={1: paths}, capture_identities={1: identities}
        )

    def test_both_captures_are_read_to_the_bound(self):
        children = self.children(b"a" * 4096, b"")
        self.assertEqual(probe._appleevent_capture(children, 1), (b"a" * 4096, b""))

    def test_oversized_foreign_or_missing_captures_are_refused(self):
        self.refuses("identity or bound", probe._appleevent_capture, self.children(b"a" * 4097), 1)
        children = self.children()
        self.refuses("acquisition is absent", probe._appleevent_capture, children, 2)
        children.capture_identities = {}
        self.refuses("acquisition is absent", probe._appleevent_capture, children, 1)
        children = self.children()
        children.capture_identities[1] = ((0, 0), children.capture_identities[1][1])
        self.refuses("identity or bound", probe._appleevent_capture, children, 1)
        children = self.children()
        children.root = self.root.parent
        self.refuses("escaped", probe._appleevent_capture, children, 1)
        children = self.children()
        children.captures[1] = children.captures[1][:1]
        children.capture_identities[1] = children.capture_identities[1][:1]
        self.refuses("pair is incomplete", probe._appleevent_capture, children, 1)
        with mock.patch.object(probe.os, "getuid", return_value=os.getuid() + 1):
            self.refuses("identity or bound", probe._appleevent_capture, self.children(), 1)

    def test_a_growing_capture_is_refused(self):
        children = self.children()
        read = os.read

        def grow(descriptor, size):
            data = read(descriptor, size)
            if data == b"o":
                with (self.root / "child-1.stdout").open("ab") as stream:
                    stream.write(b"x")
                return data
            return data

        with mock.patch.object(probe.os, "read", grow):
            self.refuses("changed during observation", probe._appleevent_capture, children, 1)

    def test_close_failure_is_reported_when_nothing_else_failed(self):
        children = self.children()
        with mock.patch.object(probe.os, "close", side_effect=OSError("close")):
            with self.assertRaisesRegex(OSError, "close"):
                probe._appleevent_capture(children, 1)


if __name__ == "__main__":
    unittest.main()
