# packages/services/ai/tests/common/integration/python/test_managed_operation_receipt_mutation.py

"""Pin admission and bounded publication of a caller-reserved receipt file."""

import fcntl
import importlib.util
import json
import os
from pathlib import Path
import stat
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"
SPEC = importlib.util.spec_from_file_location(
    "receipt_mutation_subject", SOURCE / "managed_operation_receipt.py"
)
RECEIPT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(RECEIPT)

OPEN, FSTAT, WRITE, FSYNC, CLOSE = os.open, os.fstat, os.write, os.fsync, os.close


def altered(value, **changes):
    names = ("st_dev", "st_ino", "st_uid", "st_nlink", "st_mode", "st_size")
    return SimpleNamespace(**{**{name: getattr(value, name) for name in names}, **changes})


class Fixture(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.path = self.reserve("receipt")

    def reserve(self, name, data=b"", mode=0o600):
        path = self.root / name
        path.write_bytes(data)
        path.chmod(mode)
        return path

    def reserved(self):
        receipt = RECEIPT.ReservedReceipt(str(self.path))
        self.addCleanup(receipt.close)
        return receipt

    def assertClosed(self, descriptor):
        with self.assertRaises(OSError):
            FSTAT(descriptor)

    def swap(self):
        """Put another private empty file at the reserved path."""
        os.rename(self.path, self.root / "moved")
        self.reserve("receipt")

    def redirect(self):
        """Leave a symlink to the reserved file itself at its path."""
        os.rename(self.path, self.root / "moved")
        self.path.symlink_to(self.root / "moved")


# =========================
# ===== 1) Admission ======
# =========================


class AdmissionTests(Fixture):
    def refused(self, expected=None):
        opened = []

        def record(*arguments):
            opened.append(OPEN(*arguments))
            return opened[-1]

        with patch.object(RECEIPT.os, "open", side_effect=record):
            with self.assertRaises(expected or RECEIPT.ReceiptRefusal):
                RECEIPT.ReservedReceipt(self.path)
        self.assertEqual(len(opened), 1)
        self.assertClosed(opened[0])

    def test_identity_names_the_owned_object(self):
        value = SimpleNamespace(
            st_dev=1, st_ino=2, st_uid=3, st_nlink=4, st_mode=stat.S_IFREG | 0o600
        )
        self.assertEqual(RECEIPT.identity(value), (1, 2, 3, 4, stat.S_IFREG))

    def test_admits_a_write_only_descriptor_on_the_reserved_file(self):
        receipt = self.reserved()
        self.assertEqual(receipt.path, self.path)
        self.assertFalse(receipt.published)
        self.assertEqual(FSTAT(receipt.descriptor).st_ino, self.path.stat().st_ino)
        flags = fcntl.fcntl(receipt.descriptor, fcntl.F_GETFL)
        self.assertEqual(flags & os.O_ACCMODE, os.O_WRONLY)

    def test_refuses_content_mode_and_links(self):
        for mode in (0o640, 0o700, 0o200):
            with self.subTest(mode=mode):
                self.path.chmod(mode)
                self.refused()
        self.path.chmod(0o600)
        self.path.write_bytes(b"x")
        self.refused()
        self.path.write_bytes(b"")
        os.link(self.path, self.root / "second")
        self.refused()

    def test_refuses_a_foreign_owner(self):
        with patch.object(RECEIPT.os, "geteuid", return_value=os.geteuid() + 1):
            self.refused()

    def test_refuses_a_fifo_that_matches_every_other_rule(self):
        self.path.unlink()
        os.mkfifo(self.path, 0o600)
        self.path.chmod(0o600)
        reader = OPEN(self.path, os.O_RDONLY | os.O_NONBLOCK)
        self.addCleanup(CLOSE, reader)
        self.refused()

    def test_refuses_a_path_replaced_after_open(self):
        def fstat(descriptor):
            value = FSTAT(descriptor)
            self.swap()
            return value

        with patch.object(RECEIPT.os, "fstat", side_effect=fstat):
            self.refused()

    def test_refuses_a_symlink_to_the_opened_file_put_at_the_path(self):
        def fstat(descriptor):
            value = FSTAT(descriptor)
            self.redirect()
            return value

        with patch.object(RECEIPT.os, "fstat", side_effect=fstat):
            self.refused()

    def test_interrupt_during_admission_releases_the_descriptor(self):
        with patch.object(RECEIPT.os, "fstat", side_effect=KeyboardInterrupt):
            self.refused(KeyboardInterrupt)

    def test_symlinks_and_missing_paths_are_not_followed_or_created(self):
        link = self.root / "link"
        link.symlink_to(self.path)
        with self.assertRaises(OSError):
            RECEIPT.ReservedReceipt(link)
        with self.assertRaises(FileNotFoundError):
            RECEIPT.ReservedReceipt(self.root / "absent")
        self.assertFalse((self.root / "absent").exists())


# ===========================
# ===== 2) Publication ======
# ===========================


class PublicationTests(Fixture):
    def assertRefused(self, receipt, value=None):
        with self.assertRaises(RECEIPT.ReceiptRefusal):
            receipt.publish(value or {"a": 1})

    def test_writes_canonical_ascii_line_and_syncs_it(self):
        receipt = self.reserved()
        synced = []

        def fsync(descriptor):
            synced.append((descriptor, self.path.read_bytes()))
            FSYNC(descriptor)

        with patch.object(RECEIPT.os, "fsync", side_effect=fsync):
            receipt.publish({"b": "é", "a": [1, 2]})
        expected = b'{"a":[1,2],"b":"\\u00e9"}\n'
        self.assertEqual(self.path.read_bytes(), expected)
        self.assertEqual(synced, [(receipt.descriptor, expected)])
        self.assertTrue(receipt.published)

    def test_publishes_only_once_even_if_emptied(self):
        receipt = self.reserved()
        receipt.publish({"a": 1})
        os.truncate(self.path, 0)
        os.lseek(receipt.descriptor, 0, os.SEEK_SET)
        self.assertRefused(receipt)
        self.assertEqual(self.path.read_bytes(), b"")

    def test_closed_receipt_refuses(self):
        receipt = self.reserved()
        receipt.close()
        self.assertRefused(receipt)

    def test_size_bound_is_inclusive(self):
        self.assertEqual(RECEIPT.MAXIMUM_BYTES, 4096)
        receipt = self.reserved()
        self.assertRefused(receipt, "x" * 4094)
        self.assertEqual(self.path.read_bytes(), b"")
        receipt.publish("x" * 4093)
        self.assertEqual(self.path.stat().st_size, 4096)

    def test_non_finite_numbers_are_never_written(self):
        receipt = self.reserved()
        with self.assertRaises(ValueError):
            receipt.publish({"a": float("nan")})
        self.assertEqual(self.path.read_bytes(), b"")

    def test_changes_before_publication_write_nothing(self):
        for name, change in (
            ("content", lambda: self.path.write_bytes(b"x")),
            ("mode", lambda: self.path.chmod(0o640)),
            ("path", self.swap),
            ("link", self.redirect),
        ):
            with self.subTest(name=name):
                self.path.unlink()
                self.reserve("receipt")
                receipt = self.reserved()
                change()
                before = self.path.read_bytes()
                self.assertRefused(receipt)
                self.assertEqual(self.path.read_bytes(), before)
                self.assertEqual(FSTAT(receipt.descriptor).st_size, len(before))

    def test_descriptor_identity_is_checked_before_writing(self):
        receipt = self.reserved()
        with patch.object(
            RECEIPT.os, "fstat", side_effect=lambda fd: altered(FSTAT(fd), st_nlink=2)
        ):
            self.assertRefused(receipt)
        self.assertEqual(self.path.read_bytes(), b"")

    def test_descriptor_identity_is_checked_after_writing(self):
        receipt = self.reserved()
        calls = []

        def fstat(descriptor):
            calls.append(descriptor)
            value = FSTAT(descriptor)
            return altered(value, st_nlink=2) if len(calls) == 2 else value

        with patch.object(RECEIPT.os, "fstat", side_effect=fstat):
            self.assertRefused(receipt)
        self.assertFalse(receipt.published)

    def test_changes_during_publication_are_not_reported_as_published(self):
        def append():
            with self.path.open("ab") as stream:
                stream.write(b"x")

        for name, change in (("size", append), ("path", self.swap), ("link", self.redirect)):
            with self.subTest(name=name):
                self.path.unlink()
                self.reserve("receipt")
                receipt = self.reserved()
                with patch.object(RECEIPT.os, "fsync", side_effect=lambda fd: change()):
                    self.assertRefused(receipt)
                self.assertFalse(receipt.published)

    def test_short_writes_are_completed(self):
        receipt = self.reserved()
        with patch.object(RECEIPT.os, "write", side_effect=lambda fd, data: WRITE(fd, data[:1])):
            receipt.publish({"a": 12345})
        self.assertEqual(json.loads(self.path.read_bytes()), {"a": 12345})
        self.assertTrue(self.path.read_bytes().endswith(b"}\n"))

    def test_a_write_without_progress_is_refused(self):
        receipt = self.reserved()
        with patch.object(RECEIPT.os, "write", side_effect=[0, AssertionError("retried")]):
            self.assertRefused(receipt)
        self.assertFalse(receipt.published)

    def test_close_releases_once_and_context_manager_closes(self):
        with RECEIPT.ReservedReceipt(self.path) as receipt:
            descriptor = receipt.descriptor
            self.assertIsInstance(receipt, RECEIPT.ReservedReceipt)
        self.assertClosed(descriptor)
        self.assertIsNone(receipt.descriptor)
        with patch.object(RECEIPT.os, "close") as close:
            receipt.close()
        close.assert_not_called()

    def test_context_manager_lets_errors_through(self):
        with self.assertRaises(KeyError):
            with RECEIPT.ReservedReceipt(self.path):
                raise KeyError("body")


if __name__ == "__main__":
    unittest.main()
