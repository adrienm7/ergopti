#!/usr/bin/env python3
# tools/diagnostics/macos/xctest/tests/vhd_daemon_report_xctest_receiver_source_mutation_test.py
"""The source frame and supervisor loading of vhd_daemon_report_xctest_receiver.py.

Git is real, inside a temporary repository.
"""

import hashlib
import os
import subprocess
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import vhd_daemon_report_xctest_receiver as subject
from vhd_daemon_report_mutation_support import (
    REQUIRED,
    TESTS,
    temporary,
)


class Repository(unittest.TestCase):
    """The source frame read from a real temporary Git repository."""

    def setUp(self):
        self.root = temporary(self)
        for name in REQUIRED:
            self.write(name, f"// {name}\n".encode())
        self.write(TESTS + "OwnedVirtualHIDDaemonReportTests.swift", b"// test\n", mode=0o755)
        self.run_git("init", "-q")
        self.commit()
        patch = mock.patch.object(subject, "ROOT", self.root)
        patch.start()
        self.addCleanup(patch.stop)

    def write(self, name, data, mode=0o644):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        path.chmod(mode)
        return path

    def run_git(self, *arguments):
        environment = {
            **os.environ,
            "GIT_AUTHOR_NAME": "t",
            "GIT_AUTHOR_EMAIL": "t@example.invalid",
            "GIT_COMMITTER_NAME": "t",
            "GIT_COMMITTER_EMAIL": "t@example.invalid",
            "GIT_CONFIG_GLOBAL": "/dev/null",
        }
        return subprocess.run(
            ["git", "-C", str(self.root), *arguments],
            check=True,
            capture_output=True,
            env=environment,
        ).stdout

    def commit(self):
        self.run_git("add", "-Af")
        self.run_git("commit", "-qm", "c", "--allow-empty")
        self.head = self.run_git("rev-parse", "HEAD").decode().strip()

    def refused(self, head=None):
        with self.assertRaises((ValueError, subprocess.CalledProcessError)):
            subject.source_frame(head or self.head)

    def test_the_frame_lists_every_tracked_input_with_both_digests(self):
        extra = self.write(
            subject.PACKAGE + "/Sources/S/a.c", b'#include "' + b"../" * 8 + b'h.h"\n'
        )
        relative = os.path.relpath(self.root / "outside/h.h", extra.parent)
        extra.write_bytes(f'#include "{relative}"\n'.encode())
        self.write("outside/h.h", b"h\n")
        self.commit()
        value = subject.source_frame(self.head)
        self.assertEqual(value["head"], self.head)
        rows = {row["path"]: row for row in value["files"]}
        self.assertEqual(
            list(rows), sorted({*REQUIRED, subject.PACKAGE + "/Sources/S/a.c", "outside/h.h"})
        )
        self.assertEqual(rows["outside/h.h"]["sha256"], hashlib.sha256(b"h\n").hexdigest())
        self.assertEqual(
            rows["outside/h.h"]["blob"],
            self.run_git("rev-parse", "HEAD:outside/h.h").decode().strip(),
        )
        subject.valid_source_frame(value, self.head)

    def test_another_head_is_refused(self):
        previous = self.head
        self.commit()
        self.refused(previous)

    def test_a_changed_byte_mode_link_or_kind_is_refused(self):
        path = self.root / subject.SELF
        original = path.read_bytes()
        path.write_bytes(original + b"x")
        self.refused()
        path.write_bytes(original)
        path.chmod(0o755)
        self.refused()
        path.chmod(0o644)
        subject.source_frame(self.head)
        os.link(path, self.root / "second")
        self.refused()
        (self.root / "second").unlink()
        path.unlink()
        (self.root / "copy").write_bytes(original)
        path.symlink_to(self.root / "copy")
        self.refused()

    def test_an_oversized_input_is_refused(self):
        size = (self.root / subject.SELF).stat().st_size
        with mock.patch.object(subject, "MAX_LOG_BYTES", size - 1):
            self.refused()

    def test_a_tracked_symbolic_link_entry_is_refused(self):
        (self.root / subject.PACKAGE / "link").symlink_to("Package.swift")
        self.commit()
        self.refused()

    def test_each_required_file_must_be_committed(self):
        for name in REQUIRED:
            with self.subTest(name=name):
                data = (self.root / name).read_bytes()
                (self.root / name).unlink()
                self.commit()
                self.refused()
                self.write(name, data)
                self.commit()

    def test_untracked_and_ignored_package_sources_are_refused(self):
        stray = self.write(subject.PACKAGE + "/Other.swift", b"x")
        self.refused()
        stray.unlink()
        self.write(".gitignore", b"*.log\n")
        self.commit()
        for folder in ("Sources", "Tests"):
            ignored = self.write(subject.PACKAGE + f"/{folder}/x.log", b"x")
            self.refused()
            ignored.unlink()
        self.write(subject.PACKAGE + "/x.log", b"x")
        subject.source_frame(self.head)

    def test_an_absent_header_is_refused_but_an_untracked_one_is_never_bypassed(self):
        source = self.write(subject.PACKAGE + "/Sources/S/a.c", b'#include "gone.h"\n')
        public = subject.PACKAGE + "/Sources/CPOSIXCompatibility/include/gone.h"
        self.refused_after_commit()
        self.write(public, b"")
        self.commit()
        subject.source_frame(self.head)
        outside = self.write("shared/o.h", b"")
        source.write_bytes(b'#include "' + b"../" * 8 + b'shared/o.h"\n')
        relative = os.path.relpath(outside, source.parent)
        source.write_bytes(f'#include "{relative}"\n'.encode())
        self.run_git("add", "-f", str(source))
        self.run_git("commit", "-qm", "d")
        self.head = self.run_git("rev-parse", "HEAD").decode().strip()
        with self.assertRaises(ValueError):
            subject.source_frame(self.head)

    def refused_after_commit(self):
        self.commit()
        self.refused()

    def test_git_reads_without_optional_locks_and_within_a_bound(self):
        done = SimpleNamespace(stdout=b"o")
        with mock.patch.object(subject.subprocess, "run", return_value=done) as run:
            self.assertEqual(subject.git(["status"]), b"o")
        self.assertEqual(run.call_args.args[0], ["/usr/bin/git", "-C", str(self.root), "status"])
        options = run.call_args.kwargs
        self.assertEqual(options["env"]["GIT_OPTIONAL_LOCKS"], "0")
        self.assertEqual((options["check"], options["timeout"]), (True, 20))


class Loading(unittest.TestCase):
    def setUp(self):
        self.root = temporary(self)
        self.path = self.root / subject.SUPERVISOR
        self.path.parent.mkdir(parents=True)
        self.data = b"VALUE = __name__\n"
        self.path.write_bytes(self.data)
        patch = mock.patch.object(subject, "ROOT", self.root)
        patch.start()
        self.addCleanup(patch.stop)

    def frame(self, **changes):
        row = {
            "path": subject.SUPERVISOR,
            "sha256": hashlib.sha256(self.data).hexdigest(),
            "blob": hashlib.sha1(b"blob %d\0" % len(self.data) + self.data).hexdigest(),
            **changes,
        }
        return {"files": [{"path": "other"}, row]}

    def refused(self, value):
        with self.assertRaises(ValueError):
            subject.ownership_module(value)

    def test_the_admitted_bytes_run(self):
        self.assertEqual(
            subject.ownership_module(self.frame()).VALUE, "_daemon_report_authenticated_ownership"
        )

    def test_one_row_with_both_digests_is_required(self):
        row = self.frame()["files"][1]
        self.refused({"files": [row, row]})
        self.refused({"files": []})
        self.refused(self.frame(sha256="0" * 64))
        self.refused(self.frame(blob="0" * 40))

    def test_a_linked_redirected_oversized_or_changing_file_is_refused(self):
        os.link(self.path, self.root / "second")
        self.refused(self.frame())
        (self.root / "second").unlink()
        with mock.patch.object(subject, "MAX_LOG_BYTES", len(self.data) - 1):
            self.refused(self.frame())
        with mock.patch.object(subject, "MAX_LOG_BYTES", len(self.data)):
            subject.ownership_module(self.frame())
        real = Path.read_bytes

        def touch(path):
            value = real(path)
            os.utime(path, ns=(1, 1))
            return value

        with mock.patch.object(Path, "read_bytes", touch):
            self.refused(self.frame())
        self.path.rename(self.root / "real")
        self.path.symlink_to(self.root / "real")
        self.refused(self.frame())


if __name__ == "__main__":
    unittest.main()
