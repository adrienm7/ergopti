# packages/services/ai/tests/macos/unit/python/owners/test_source_alias_owner_retirement_mutation.py

"""Behavioural controls for the exact retirement of a source alias, on POSIX."""

import os
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from mounted_tree import altered
from source_alias_owner_support import Layout


class Retirement(Layout):
    def setUp(self):
        super().setUp()
        self.alias = self.acquire()
        self.image = self.root / self.alias.image_name
        self.lease = self.root / self.alias.lease_name
        self.marker = self.lease / "source.json"
        self.complete = self.names()

    def assert_untouched(self):
        self.assert_refusal("cleanup", self.alias.retire)
        self.assertEqual(self.names(), self.complete)
        self.assertEqual([path.name for path in self.lease.iterdir()], ["source.json"])

    def test_retirement_removes_names_in_order_and_closes_descriptors(self):
        descriptors = tuple(self.alias._fds.values())
        removed = []
        actual_unlink, actual_rmdir = os.unlink, os.rmdir

        def unlink(name, **options):
            removed.append(name)
            actual_unlink(name, **options)

        def rmdir(name, **options):
            removed.append(name)
            actual_rmdir(name, **options)

        with patch.object(os, "unlink", unlink), patch.object(os, "rmdir", rmdir):
            self.alias.retire()
            self.alias.retire()
        self.assertEqual(removed, ["source.json", self.lease.name, self.image.name])
        self.assertEqual(self.names(), ["ollama"])
        for descriptor in descriptors:
            if descriptor != self.source:
                with self.assertRaises(OSError):
                    os.fstat(descriptor)

    def test_only_exact_physical_retirement_permits_deletion(self):
        operation = SimpleNamespace(physically_retired=False)
        self.alias.bind_operation(operation)
        for state in (False, None, 1):
            operation.physically_retired = state
            with self.subTest(state=state):
                self.assert_untouched()
        operation.physically_retired = True
        self.alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_replaced_names_are_preserved(self):
        for path in (self.image, self.lease, self.marker):
            moved = self.anchor / "moved"
            path.rename(moved)
            if path == self.lease:
                path.mkdir(mode=0o700)
            else:
                path.write_bytes(moved.read_bytes())
            with self.subTest(path=path.name):
                self.assert_refusal("cleanup", self.alias.retire)
                self.assertTrue(path.exists())
                self.assertTrue(self.image.exists())
                self.assertTrue(moved.exists())
            path.rmdir() if path == self.lease else path.unlink()
            moved.rename(path)
        self.alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_symlinks_to_the_owned_objects_are_preserved(self):
        for path in (self.image, self.lease, self.marker):
            moved = self.anchor / "moved"
            path.rename(moved)
            path.symlink_to(moved)
            with self.subTest(path=path.name):
                self.assert_refusal("cleanup", self.alias.retire)
                self.assertTrue(path.is_symlink())
            path.unlink()
            moved.rename(path)

    def test_descriptor_whose_vnode_changed_is_preserved(self):
        for key in ("image", "lease", "marker"):
            identity = self.alias._identities[key]
            self.alias._identities[key] = altered(identity, st_ino=identity.st_ino + 1)
            with self.subTest(key=key):
                self.assert_untouched()
            self.alias._identities[key] = identity

    def test_changed_marker_bytes_are_preserved(self):
        original = self.marker.read_bytes()
        for payload in (original + b" ", original[:-1], b"x" + original[1:]):
            self.marker.write_bytes(payload)
            with self.subTest(payload=payload):
                self.assert_untouched()
        self.marker.write_bytes(original)
        self.alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_lease_removal_retries_without_the_marker(self):
        with patch.object(os, "rmdir", side_effect=OSError("busy")):
            with self.assertRaises(OSError):
                self.alias.retire()
        self.assertFalse(self.marker.exists())
        self.assertEqual(self.names(), self.complete)
        self.alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_image_removal_retries_without_the_lease(self):
        actual = os.unlink

        def unlink(name, **options):
            if name == self.image.name:
                raise OSError("busy")
            actual(name, **options)

        with patch.object(os, "unlink", unlink):
            with self.assertRaises(OSError):
                self.alias.retire()
        self.assertEqual(self.names(), [self.image.name, "ollama"])
        self.alias.retire()
        self.assertEqual(self.names(), ["ollama"])

    def test_close_failure_keeps_the_first_debt_after_names_are_removed(self):
        actual = os.close
        errors = []
        count = len(self.alias._fds)

        def uncertain(descriptor):
            actual(descriptor)
            errors.append(OSError("uncertain"))
            raise errors[-1]

        with patch.object(os, "close", uncertain):
            error = self.assert_refusal("cleanup", self.alias.retire)
        self.assertIs(error.cleanup, errors[0])
        self.assertEqual(len(errors), count)
        self.assertEqual(self.names(), ["ollama"])
        self.assertIs(self.assert_refusal("cleanup", self.alias.retire).cleanup, errors[0])


if __name__ == "__main__":
    unittest.main()
