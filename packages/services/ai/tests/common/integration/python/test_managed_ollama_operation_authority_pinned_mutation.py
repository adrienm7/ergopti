# packages/services/ai/tests/common/integration/python/test_managed_ollama_operation_authority_pinned_mutation.py

"""Pin the pinned reads, writes and parent of the operation authority."""

import hashlib
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from operation_authority_values_support import AUTHORITY, LIMIT, Refusal, after, open_descriptors


class PinnedFileCase(unittest.TestCase):
    """A private directory, one 0600 file, and a leak check on every test."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.path = self.root / "anchor.json"
        self.before = open_descriptors()
        self.addCleanup(lambda: self.assertEqual(open_descriptors(), self.before))

    def write(self, data=b"", path=None):
        path = path or self.path
        path.write_bytes(data)
        path.chmod(0o600)
        return path

    def ref(self, data=None, **changes):
        value = self.path.stat()
        result = {
            "path": str(self.path),
            "device": str(value.st_dev),
            "inode": str(value.st_ino),
        }
        if data is not None:
            result["sha256"] = hashlib.sha256(data).hexdigest()
        result.update(changes)
        return result

    def pin(self, ref, **options):
        pinned = AUTHORITY.PinnedFile(ref, **options)
        self.addCleanup(pinned.close)
        return pinned

    def refuse(self, ref, error=Refusal, **options):
        with self.assertRaises(error):
            AUTHORITY.PinnedFile(ref, **options)
        self.assertEqual(open_descriptors(), self.before, "a refused pin keeps no descriptor")

    def replace_name(self):
        """Another private file takes the name; the pinned inode keeps its own data."""
        self.path.rename(self.root / "moved.json")
        self.write()

    def append(self):
        with self.path.open("ab") as stream:
            stream.write(b"x")


class PinnedReadTests(PinnedFileCase):
    """An exact read of one published file."""

    def test_a_read_pin_holds_the_exact_bytes_and_repeats_its_reference(self):
        self.write(b"payload")
        ref = self.ref(b"payload")
        pinned = self.pin(ref)
        self.assertEqual(pinned.data, b"payload")
        self.assertTrue(pinned.published)
        self.assertEqual(pinned.ref(), ref)
        with self.assertRaises(Refusal):
            pinned.publish({})
        self.assertEqual(self.path.read_bytes(), b"payload")

    def test_the_read_descriptor_cannot_write(self):
        self.write(b"payload")
        with self.assertRaises(OSError):
            os.write(self.pin(self.ref(b"payload")).descriptor, b"x")

    def test_the_size_limit_is_inclusive(self):
        data = b"x" * LIMIT
        self.write(data)
        self.assertEqual(self.pin(self.ref(data)).data, data)

    def test_one_byte_over_the_limit_is_refused(self):
        data = b"x" * (LIMIT + 1)
        self.write(data)
        self.refuse(self.ref(data))

    def test_a_malformed_reference_is_refused(self):
        self.write(b"payload")
        good = self.ref(b"payload")
        for changes in (
            {"sha256": hashlib.sha256(b"other").hexdigest()},
            {"sha256": good["sha256"].upper()},
            {"path": self.path},
            {"path": "anchor.json"},
            {"path": str(self.path) + "\0"},
            {"device": str(int(good["device"]) + 1)},
            {"inode": str(int(good["inode"]) + 1)},
            {"device": int(good["device"])},
            {"inode": int(good["inode"])},
            {"extra": "1"},
        ):
            with self.subTest(changes=changes):
                self.refuse({**good, **changes})
        self.refuse(self.ref())

    def test_a_file_that_is_not_private_is_refused(self):
        self.write(b"payload")
        ref = self.ref(b"payload")
        self.path.chmod(0o644)
        self.refuse(ref)
        self.path.chmod(0o600)
        os.link(self.path, self.root / "second-name")
        self.refuse(ref)

    def test_a_symbolic_link_is_never_followed(self):
        target = self.write(b"payload", self.root / "target.json")
        ref = {**self.ref_of(target, b"payload"), "path": str(self.path)}
        self.path.symlink_to(target)
        self.refuse(ref, OSError)

    def ref_of(self, path, data):
        value = path.stat()
        return {
            "path": str(path),
            "device": str(value.st_dev),
            "inode": str(value.st_ino),
            "sha256": hashlib.sha256(data).hexdigest(),
        }

    def test_a_short_read_is_refused_even_when_its_digest_matches(self):
        self.write(b"payload")
        with patch.object(os, "read", return_value=b"pay"):
            self.refuse(self.ref(b"pay"))

    def test_a_change_during_the_read_is_refused(self):
        for change in (self.append, self.replace_name):
            with self.subTest(change=change.__name__):
                self.write(b"payload")
                ref = self.ref(b"payload")
                with after("read", change):
                    self.refuse(ref)


class PinnedWriteTests(PinnedFileCase):
    """One write into the inode the caller reserved."""

    def test_a_reserved_file_is_published_once_and_durably(self):
        self.write()
        reserved = self.ref()
        pinned = self.pin(reserved, writable=True)
        self.assertEqual(pinned.ref(), reserved)
        self.assertFalse(pinned.published)
        self.assertEqual(pinned.data, b"")
        synced = []
        real = os.fsync
        with patch.object(
            os,
            "fsync",
            lambda descriptor: (synced.append(os.fstat(descriptor).st_size), real(descriptor)),
        ):
            result = pinned.publish({"b": 1, "a": 2})
        expected = b'{"a":2,"b":1}\n'
        self.assertEqual(self.path.read_bytes(), expected)
        self.assertEqual(synced, [len(expected)], "the complete file is flushed once")
        self.assertEqual(result, self.ref(expected))
        self.assertEqual(pinned.ref(), result)
        with self.assertRaises(Refusal):
            pinned.publish({"c": 3})
        self.assertEqual(self.path.read_bytes(), expected)

    def test_partial_writes_continue_where_they_stopped(self):
        self.write()
        pinned = self.pin(self.ref(), writable=True)
        real = os.write
        with patch.object(os, "write", lambda descriptor, data: real(descriptor, data[:1])):
            pinned.publish({"name": "value"})
        self.assertEqual(self.path.read_bytes(), b'{"name":"value"}\n')

    def test_a_write_that_makes_no_progress_is_refused(self):
        self.write()
        pinned = self.pin(self.ref(), writable=True)
        # The second call would end an implementation that retried forever.
        with patch.object(os, "write", side_effect=[0, OSError("retried")]):
            with self.assertRaises(Refusal):
                pinned.publish({})
        self.assertFalse(pinned.published)

    def test_a_reserved_file_must_be_empty_and_carry_no_digest(self):
        self.write(b"x")
        self.refuse(self.ref(), writable=True)
        self.write()
        self.refuse(self.ref(b""), writable=True)

    def test_a_name_replaced_just_after_the_open_is_refused(self):
        self.write()
        ref = self.ref()
        with after("open", self.replace_name):
            self.refuse(ref, writable=True)

    def test_a_change_before_the_publication_is_refused_unwritten(self):
        self.write()
        pinned = self.pin(self.ref(), writable=True)
        self.append()
        with self.assertRaises(Refusal):
            pinned.publish({})
        self.assertEqual(self.path.read_bytes(), b"x")

    def test_a_change_during_the_flush_is_refused(self):
        changes = {
            "permissions": lambda: self.path.chmod(0o644),
            "second link": lambda: os.link(self.path, self.root / "second-name"),
            "extra byte": self.append,
            "name": self.replace_name,
        }
        for name, change in changes.items():
            with self.subTest(change=name):
                (self.root / "second-name").unlink(missing_ok=True)
                self.path.unlink(missing_ok=True)
                self.write()
                pinned = self.pin(self.ref(), writable=True)
                with after("fsync", change), self.assertRaises(Refusal):
                    pinned.publish({})
                self.assertFalse(pinned.published)

    def test_a_fence_sees_the_pinned_inode_and_the_name(self):
        self.write()
        pinned = self.pin(self.ref(), writable=True)
        pinned.fence()
        self.replace_name()
        with self.assertRaises(Refusal):
            pinned.fence()
        with self.assertRaises(Refusal):
            pinned.ref()

    def test_a_closed_pin_refuses_and_closes_only_once(self):
        self.write()
        pinned = self.pin(self.ref(), writable=True)
        pinned.close()
        self.assertEqual(open_descriptors(), self.before)
        reused = os.open(self.path, os.O_RDONLY)
        try:
            pinned.close()
            os.fstat(reused)
        finally:
            os.close(reused)
        with self.assertRaises(Refusal):
            pinned.fence()


class PinnedParentTests(PinnedFileCase):
    """With a directory descriptor only the file name is resolved."""

    def setUp(self):
        super().setUp()
        self.write(b"payload")
        self.parent = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
        self.before = open_descriptors()
        # Cleanups run last in, first out: the pin closes before its parent.
        self.addCleanup(lambda: self.before.discard(self.parent))
        self.addCleanup(os.close, self.parent)

    def test_the_name_is_resolved_in_the_open_directory(self):
        ref = self.ref(b"payload", path="/ergopti-missing-directory/anchor.json")
        pinned = self.pin(ref, parent_fd=self.parent)
        self.assertEqual(pinned.data, b"payload")
        self.assertEqual(pinned.ref(), ref)

    def test_a_replacement_in_the_open_directory_is_seen(self):
        pinned = self.pin(self.ref(b"payload"), parent_fd=self.parent)
        self.replace_name()
        with self.assertRaises(Refusal):
            pinned.fence()

    def test_the_entry_itself_is_compared_when_a_link_takes_its_name(self):
        pinned = self.pin(self.ref(b"payload"), parent_fd=self.parent)
        moved = self.root / "moved.json"
        self.path.rename(moved)
        self.path.symlink_to(moved)
        # The rename alone changes ctime: compare against the inode as it is now.
        pinned.expected = AUTHORITY.observation(moved.stat())
        with self.assertRaises(Refusal):
            pinned.fence()


if __name__ == "__main__":
    unittest.main()
