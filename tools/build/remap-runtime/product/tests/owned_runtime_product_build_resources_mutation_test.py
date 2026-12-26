# tools/build/remap-runtime/product/tests/owned_runtime_product_build_resources_mutation_test.py
"""Admission, custody and command planning of the owned runtime product build.

Covers: Resources.
"""

import os
import shutil
import stat
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from owned_runtime_product_build_mutation_support import Base, later, mask, product, put


class Resources(Base):
    NAMES = product.VIRTUAL_HID_RESOURCE_NAMES

    def setUp(self):
        super().setUp()
        self.parent = self.root / "Resources"
        self.parent.mkdir()
        self.rows = ((self.NAMES[0], b"package"), (self.NAMES[1], b"plist"))
        self.currents = []

    def current(self):
        self.currents.append(mask())

    def stage(self, rows=None, parent=None, deadline=None, current=None):
        return product._stage_virtual_hid_resources(
            str(parent or self.parent),
            SimpleNamespace(resources=self.rows if rows is None else rows),
            deadline or later(),
            current or self.current,
        )

    def test_copies_exact_members_and_returns_the_snapshot(self):
        before, fds = mask(), self.fds()
        target, snapshot = self.stage()
        self.assertEqual(self.fds(), fds)
        self.assertEqual(mask(), before)
        self.assertEqual(target, self.parent / "VirtualHIDDriverPayload")
        for name, data in self.rows:
            self.assertEqual((target / name).read_bytes(), data)
            self.assertEqual(stat.S_IMODE((target / name).stat().st_mode), 0o644)
        self.assertEqual(snapshot, product._snapshot(target, later()))
        # Currentness runs with the caller's own signal mask.
        self.assertEqual(self.currents, [before] * 8)

    def test_argument_refusals(self):
        self.refused(
            "source payload currentness absent", lambda: self.stage(current="not callable")
        )
        self.refused(
            "resource copy budget expired", lambda: self.stage(deadline=time.monotonic() - 1)
        )
        membership = "fixed source payload membership differs"
        first, second = self.rows
        for rows in (
            list(self.rows),
            (first,),
            (first, second, second),
            (list(first), second),
            ((first[0],), second),
            ((first[0], first[1], 1), second),
            ((first[0], bytearray(b"x")), second),
            (second, first),
            (("other", b"x"), second),
        ):
            self.refused(membership, lambda: self.stage(rows))
        link = self.root / "link"
        link.symlink_to(self.parent)
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.root)
        for parent in (link, "Resources"):
            self.refused("resource parent redirects", lambda: self.stage(parent=parent))
        self.assertEqual(list(self.parent.iterdir()), [])

    def test_parent_and_destination_ownership(self):
        with patch.object(product.os, "getuid", return_value=os.getuid() + 1):
            self.refused("resource parent is not owned", self.stage)
        actual = os.fstat
        count = []

        def fstat(descriptor):
            info = actual(descriptor)
            count.append(None)
            if len(count) == 2:
                fields = list(info)
                fields[4] += 1
                return os.stat_result(fields)
            return info

        with patch.object(product.os, "fstat", fstat):
            self.refused("resource destination is not owned", self.stage)

    def on_current(self, number, change):
        def current():
            self.currents.append(None)
            if len(self.currents) == number:
                change()

        return current

    def target(self):
        return self.parent / "VirtualHIDDriverPayload"

    def test_custody_changes_between_boundaries(self):
        def replace_target():
            self.target().rename(self.root / "moved")
            self.target().mkdir(mode=0o755)

        def chmod_parent():
            self.parent.chmod(0o700)

        def replace_parent():
            self.parent.rename(self.root / "gone")
            self.parent.mkdir()
            (self.root / "gone/VirtualHIDDriverPayload").rename(self.target())

        for change in (replace_target, chmod_parent, replace_parent):
            shutil.rmtree(self.parent)
            self.parent.mkdir()
            self.currents.clear()
            for extra in ("moved", "gone"):
                shutil.rmtree(self.root / extra, ignore_errors=True)
            with self.subTest(change=change.__name__):
                self.refused(
                    "resource directory custody changed",
                    lambda: self.stage(current=self.on_current(3, change)),
                )

    def test_unowned_member_budget_and_bytes(self):
        def extra():
            put(self.target() / "extra", b"x")

        self.refused(
            "unowned resource member appeared",
            lambda: self.stage(current=self.on_current(7, extra)),
        )
        shutil.rmtree(self.target())
        self.currents.clear()
        now = [0.0]

        def expire():
            now[0] = 100.0

        with patch.object(product.time, "monotonic", lambda: now[0]):
            self.refused(
                "resource copy budget expired",
                lambda: self.stage(deadline=50, current=self.on_current(3, expire)),
            )

    def test_copied_bytes_and_tree_are_checked(self):
        actual = product._write_exclusive

        def altered(path, data, *args, **kwargs):
            return actual(path, data + b"!", *args, **kwargs)

        with patch.object(product, "_write_exclusive", altered):
            self.refused("copied source payload bytes differ", self.stage)
        shutil.rmtree(self.target())
        snapshot = product._snapshot

        def extra_directory(root, deadline, **kwargs):
            directories, files = snapshot(root, deadline, **kwargs)
            return dict(directories, sub=()), files

        with patch.object(product, "_snapshot", extra_directory):
            self.refused("resource tree membership differs", self.stage)
        shutil.rmtree(self.target())

        def extra_file(root, deadline, **kwargs):
            directories, files = snapshot(root, deadline, **kwargs)
            return directories, dict(files, other=())

        with patch.object(product, "_snapshot", extra_file):
            self.refused("resource tree membership differs", self.stage)

    def test_final_boundary_and_syncs(self):
        synced = []
        with patch.object(product.os, "fsync", synced.append):
            self.stage()
        self.assertEqual(len(synced), 4)

        def chmod():
            self.parent.chmod(0o700)

        shutil.rmtree(self.target())
        self.currents.clear()
        self.refused(
            "resource directory custody changed",
            lambda: self.stage(current=self.on_current(8, chmod)),
        )


if __name__ == "__main__":
    unittest.main()
