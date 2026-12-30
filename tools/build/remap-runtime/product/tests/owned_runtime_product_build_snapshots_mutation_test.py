# tools/build/remap-runtime/product/tests/owned_runtime_product_build_snapshots_mutation_test.py
"""Admission, custody and command planning of the owned runtime product build.

Covers: Snapshots.
"""

import os
from pathlib import Path
import shutil
import time
import unittest
from unittest.mock import patch
from owned_runtime_product_build_mutation_support import Base, later, product, put, sha


class Snapshots(Base):
    def tree(self):
        tree = self.root / "tree"
        put(tree / "a/b.bin", b"x" * 70000)
        put(tree / "c", b"", 0o755)
        (tree / "empty").mkdir()
        return tree

    def test_snapshot_inventory(self):
        tree = self.tree()
        before = self.fds()
        directories, files = product._snapshot(str(tree), later())
        self.assertEqual(self.fds(), before)
        self.assertEqual(
            directories,
            {name: product.identity((tree / name).lstat()) for name in (".", "a", "empty")},
        )
        self.assertEqual(
            files,
            {
                "a/b.bin": (product.identity((tree / "a/b.bin").lstat()), sha(b"x" * 70000)),
                "c": (product.identity((tree / "c").lstat()), sha(b"")),
            },
        )

    def snapshot(self, root=None, deadline=None, **kwargs):
        return product._snapshot(root or self.root / "tree", deadline or later(), **kwargs)

    def test_snapshot_refusals(self):
        tree = self.tree()
        link = self.root / "link"
        link.symlink_to(tree)
        self.refused("product root changed", lambda: self.snapshot(link))
        self.refused("product root changed", lambda: self.snapshot(tree / "c"))
        self.refused(
            "product snapshot budget expired",
            lambda: self.snapshot(deadline=time.monotonic() - 1),
        )
        directory = "product directory custody changed"
        (tree / "linked").symlink_to(tree / "a")
        self.refused(directory, self.snapshot)
        (tree / "linked").unlink()
        leaf = "product leaf is not one bounded owned regular file"
        os.link(tree / "c", tree / "d")
        self.refused(leaf, self.snapshot)
        (tree / "d").unlink()
        os.mkfifo(tree / "fifo")
        with patch.object(product.os, "open", self.nonblocking_open()):
            self.refused(leaf, self.snapshot)
        (tree / "fifo").unlink()
        with patch.object(product.os, "getuid", return_value=os.getuid() + 1):
            self.refused(directory, self.snapshot)
            shutil.rmtree(tree / "a")
            (tree / "empty").rmdir()
            self.refused(leaf, self.snapshot)

    def nonblocking_open(self):
        actual = os.open

        def open_(path, flags, *rest, **kwargs):
            return actual(path, flags | os.O_NONBLOCK, *rest, **kwargs)

        return open_

    def test_snapshot_read_refusals(self):
        self.tree()
        with patch.object(product.os, "pread", lambda fd, n, o: b""):
            self.refused("product leaf truncated", self.snapshot)
        sizes = []
        actual = os.pread

        def pread(descriptor, size, offset):
            sizes.append((size, offset))
            return actual(descriptor, size, offset)

        with patch.object(product.os, "pread", pread):
            self.snapshot()
        self.assertEqual(sizes, [(65536, 0), (70000 - 65536, 65536)])
        now = [0.0]

        def late(descriptor, size, offset):
            now[0] = 100.0
            return actual(descriptor, size, offset)

        with patch.object(product.time, "monotonic", lambda: now[0]):
            with patch.object(product.os, "pread", late):
                self.refused("product hash budget expired", lambda: self.snapshot(deadline=50))
        actual_lstat = Path.lstat

        def moved(path):
            if path.name == "c":
                return os.stat_result((0,) * 10)
            return actual_lstat(path)

        with patch.object(Path, "lstat", moved):
            self.refused("product changed during read", self.snapshot)

    def huge(self, size):
        actual = os.fstat

        def fstat(descriptor):
            info = actual(descriptor)
            fields = list(info)
            fields[6] = size
            return os.stat_result(fields)

        return patch.object(product.os, "fstat", fstat)

    def test_snapshot_size_limit(self):
        self.tree()
        limit = 512 * 1024 * 1024
        with patch.object(product.os, "pread", lambda fd, n, o: b""):
            with self.huge(limit):
                self.refused("product leaf truncated", self.snapshot)
            with self.huge(limit + 1):
                self.refused("product leaf is not one bounded owned regular file", self.snapshot)

    def test_resource_owner_holds_the_descriptors(self):
        self.tree()
        with product._ResourceDescriptorScope() as scope:
            self.snapshot(resource_owner=scope)
            self.assertEqual(len(scope.owners), 2)
            self.assertTrue(all(row["closed"] for row in scope.owners))

    def leaf(self, data=b"compiled"):
        path = self.root / "leaf"
        put(path, data)
        return path, (product.identity(path.lstat()), sha(data))

    def test_compiled_bytes(self):
        path, expected = self.leaf()
        before = self.fds()
        self.assertEqual(product._compiled_bytes(path, expected, later()), b"compiled")
        self.assertEqual(self.fds(), before)
        with product._ResourceDescriptorScope() as scope:
            product._compiled_bytes(path, expected, later(), resource_owner=scope)
            self.assertEqual([row["closed"] for row in scope.owners], [True])

    def test_compiled_bytes_refusals(self):
        path, expected = self.leaf()
        custody = "compiled leaf custody changed"
        content = "compiled content or identity changed"

        def read(value=None, deadline=None):
            return product._compiled_bytes(path, value or expected, deadline or later())

        self.refused(custody, lambda: read(((), expected[1])))
        self.refused(content, lambda: read((expected[0], "0" * 64)))
        self.refused("compiled copy budget expired", lambda: read(deadline=time.monotonic() - 1))
        with patch.object(product.os, "pread", lambda fd, n, o: b"compile"):
            self.refused(content, read)
        with patch.object(Path, "lstat", lambda p: os.stat_result((0,) * 10)):
            self.refused(content, read)
        os.link(path, self.root / "second")
        self.refused(custody, lambda: read((product.identity(path.lstat()), expected[1])))
        (self.root / "second").unlink()
        path, expected = self.leaf(b"")
        self.refused(custody, read)

    def test_compiled_size_limit(self):
        path, expected = self.leaf()
        limit = 512 * 1024 * 1024
        for size, reason in (
            (limit, "compiled content or identity changed"),
            (limit + 1, "compiled leaf custody changed"),
        ):
            actual = os.fstat(os.open(path, os.O_RDONLY))
            fields = list(actual)
            fields[6] = size
            info = os.stat_result(fields)
            with patch.object(product.os, "fstat", lambda fd: info):
                with patch.object(product.os, "pread", lambda fd, n, o: b""):
                    self.refused(
                        reason,
                        lambda: product._compiled_bytes(
                            path, (product.identity(info), expected[1]), later()
                        ),
                    )

    def test_snapshot_leaf(self):
        path, expected = self.leaf(b"y" * 70000)
        before = self.fds()
        self.assertEqual(product._snapshot_leaf(path, later()), expected)
        self.assertEqual(self.fds(), before)

        def leaf(deadline=None):
            return product._snapshot_leaf(path, deadline or later())

        shape = "compiled output shape changed"
        self.refused("compiled hash budget expired", lambda: leaf(time.monotonic() - 1))
        with patch.object(product.os, "pread", lambda fd, n, o: b""):
            self.refused("compiled output truncated", leaf)
        with patch.object(Path, "lstat", lambda p: os.stat_result((0,) * 10)):
            self.refused("compiled output changed during read", leaf)
        with patch.object(product.os, "getuid", return_value=os.getuid() + 1):
            self.refused(shape, leaf)
        os.link(path, self.root / "second")
        self.refused(shape, leaf)
        (self.root / "second").unlink()
        limit = 512 * 1024 * 1024
        with patch.object(product.os, "pread", lambda fd, n, o: b""):
            with self.huge(limit):
                self.refused("compiled output truncated", leaf)
            with self.huge(limit + 1):
                self.refused(shape, leaf)
        path.write_bytes(b"")
        self.refused(shape, leaf)


if __name__ == "__main__":
    unittest.main()
