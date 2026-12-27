"""Finer custody of the CLI source generator: modes, short writes and refused inputs."""

import hashlib
import os
import shutil
import stat
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_installed_cli_source_mutation_test as base

GEN = base.GEN


class Owners(base.Base):
    def test_a_failed_open_holds_no_descriptor(self):
        with self.assertRaises(FileNotFoundError):
            GEN.fd_owner(self.root / "absent", os.O_RDONLY)
        self.assertIsNone(GEN.OWNERS[0]["fd"])


class Source(base.Base):
    def test_bytes_that_are_not_utf8_are_reported_as_such(self):
        body = b"\xff"
        with (
            mock.patch.multiple(
                GEN, SOURCE_BYTES=len(body), SOURCE_SHA=hashlib.sha256(body).hexdigest()
            ),
            self.assertRaises(UnicodeDecodeError),
        ):
            GEN.outputs(body)


class Writing(base.Base):
    """generate() reads the input beside itself: point it at a private 0644 copy."""

    def setUp(self):
        super().setUp()
        source = self.root / "inputs" / base.INPUT.name
        source.parent.mkdir()
        shutil.copyfile(base.INPUT, source)
        os.chmod(source, 0o644)
        located = mock.patch.object(GEN, "__file__", str(self.root / base.TOOL.name))
        located.start()
        self.addCleanup(located.stop)
        (self.root / base.TOOL.name).touch()

    def test_a_leaf_is_private_until_its_bytes_are_complete(self):
        real_open, real_chmod = os.open, os.fchmod
        modes, before = [], []

        def record(path, flags, *mode):
            modes.extend(mode)
            return real_open(path, flags, *mode)

        def chmod(descriptor, mode):
            before.append(stat.S_IMODE(os.fstat(descriptor).st_mode))
            real_chmod(descriptor, mode)

        self.addCleanup(os.umask, os.umask(0))
        with (
            mock.patch.object(GEN.os, "open", record),
            mock.patch.object(GEN.os, "fchmod", chmod),
        ):
            GEN.generate(self.output)
        self.assertEqual(modes, [0o600] * 3)
        self.assertEqual(before, [0o600] * 3)

    def test_writes_of_a_single_byte_still_complete(self):
        real = os.write
        with (
            mock.patch.object(GEN, "outputs", lambda data: {"deep/leaf": b"abc"}),
            mock.patch.object(GEN.os, "write", lambda fd, data: real(fd, data[:1])),
        ):
            GEN.generate(self.output)
        self.assertEqual((self.output / "deep/leaf").read_bytes(), b"abc")


if __name__ == "__main__":
    unittest.main()
