# tools/build/remap-runtime/product/tests/owned_runtime_product_build_admission_mutation_test.py
"""Admission of the native compilation and of its captured inputs.

Covers: Inputs, Compile.
"""

import os
import shutil
import sys
import tarfile
import unittest
from unittest.mock import patch
from owned_runtime_product_build_mutation_support import (
    Base,
    Native,
    git,
    later,
    product,
    put,
)


class Inputs(Base):
    NAME = product.MODULE_SOURCE

    def setUp(self):
        super().setUp()
        self.path = self.root / self.NAME
        put(self.path, b"module source\n")
        git(self.root, "init", "-q")
        git(self.root, "add", "--", self.NAME)

    def capture(self):
        held = product.capture_source(self.root, self.NAME)
        self.addCleanup(held.close)
        return held

    def test_a_folder_git_cannot_read_is_refused(self):
        (self.root / ".git").rename(self.root / "not-git")
        self.refused("Git source admission failed", self.capture)

    def test_a_lost_blob_is_refused(self):
        shutil.rmtree(self.root / ".git/objects")
        (self.root / ".git/objects").mkdir()
        self.refused("Git blob admission failed", self.capture)

    def test_a_leaf_touched_while_captured_is_refused(self):
        actual = os.pread

        def pread(descriptor, size, offset):
            data = actual(descriptor, size, offset)
            os.utime(self.path, ns=(1, 1))
            return data

        with patch.object(product.os, "pread", pread):
            self.refused("held source metadata changed", self.capture)


class Compile(Native):
    def compile(self, deadline=None, **changes):
        arguments = dict(repository=self.repository, owner=self.owner, lua=self.lua)
        arguments.update(changes)
        return product.compile_native_parts(
            arguments["repository"],
            arguments["owner"],
            arguments["lua"],
            later() if deadline is None else deadline,
        )

    def parts(self):
        return self.owner / "native_production_parts"

    def test_the_default_profile_has_no_report_module(self):
        work, receipts = self.compile()
        self.assertFalse((work / "report.modulemap").exists())
        self.assertEqual(len(receipts), len(product.SOURCE_PATHS) + 1)

    def test_a_missing_owner_is_reported_as_missing(self):
        with self.assertRaises(FileNotFoundError):
            self.compile(owner=self.root / "absent")

    def test_the_backend_runs_as_its_own_module(self):
        sys.modules.pop("fixed_owned_product_native_backend", None)
        self.compile()
        backend = sys.modules["fixed_owned_product_native_backend"]
        self.assertEqual(backend.__file__, str(self.repository / product.NATIVE_BACKEND))

    def test_a_backend_that_cannot_be_imported_is_refused(self):
        put(
            self.repository / "backend.txt", (self.repository / product.NATIVE_BACKEND).read_bytes()
        )
        git(self.repository, "add", "--", "backend.txt")
        with patch.object(product, "NATIVE_BACKEND", "backend.txt"):
            self.refused("native backend import refused", self.compile)

    def test_the_sdk_line_must_be_terminated(self):
        self.tools.sdk_output = (str(self.sdk) + "\nx").encode()
        self.refused("native SDK discovery did not return one closed path", self.compile)

    def test_the_sdk_path_must_be_text(self):
        self.tools.sdk_output = b"\xff\n"
        with self.assertRaises(UnicodeDecodeError):
            self.compile()

    def test_a_missing_sdk_is_refused_before_any_work_folder(self):
        self.tools.sdk_output = (str(self.root / "Absent.sdk") + "\n").encode()
        with self.assertRaises(FileNotFoundError):
            self.compile()
        self.assertFalse(self.parts().exists())

    def test_a_module_map_changed_at_creation_is_refused_at_once(self):
        actual, stats = os.fstat, []

        def fstat(descriptor):
            info = actual(descriptor)
            if os.readlink("/proc/self/fd/%d" % descriptor).endswith("report.modulemap"):
                stats.append(None)
                if len(stats) == 2:
                    os.utime(self.parts() / "report.modulemap", ns=(1, 1))
                    # A second drift, which the first child's check would report otherwise.
                    header = self.lua / "lua-5.4.7/src/lua.h"
                    os.utime(header, ns=(1, 1))
            return info

        with patch.object(product.os, "fstat", fstat):
            self.refused(
                "held source metadata changed",
                lambda: product.compile_native_parts(
                    self.repository, self.owner, self.lua, later(), daemon_report=True
                ),
            )

    def test_descriptor_zero_is_released_when_the_map_is_refused(self):
        saved = os.dup(0)
        self.addCleanup(os.close, saved)
        self.addCleanup(os.dup2, saved, 0)
        actual_open, actual_fstat = os.open, os.fstat

        def acquire(path, flags, *rest, **kwargs):
            descriptor = actual_open(path, flags, *rest, **kwargs)
            if str(path).endswith("report.modulemap") and not flags & os.O_CREAT:
                os.dup2(descriptor, 0)
                os.close(descriptor)
                return 0
            return descriptor

        def fstat(descriptor):
            if descriptor == 0:
                raise OSError("refused")
            return actual_fstat(descriptor)

        with patch.object(product.os, "open", acquire), patch.object(product.os, "fstat", fstat):
            with self.assertRaisesRegex(OSError, "refused"):
                product.compile_native_parts(
                    self.repository, self.owner, self.lua, later(), daemon_report=True
                )
        with self.assertRaises(OSError):
            actual_fstat(0)

    def test_no_child_starts_at_the_deadline_instant(self):
        now = [0.0]
        self.tools.hooks["production_sdk"] = lambda: now.__setitem__(0, 50.0)
        with patch.object(product.time, "monotonic", lambda: now[0]):
            self.refused("native compilation input or budget changed", lambda: self.compile(50.0))
        self.assertEqual(self.names()[-1], "production_sdk")

    def test_a_vanished_output_is_reported_as_missing(self):
        self.tools.hooks["production_module_universal"] = lambda: (
            self.parts() / "module.so"
        ).unlink()
        with self.assertRaises(FileNotFoundError):
            self.compile()

    def test_a_dangling_lua_header_is_not_a_link_refusal(self):
        header = self.lua / "lua-5.4.7/src/lua.h"
        header.unlink()
        header.symlink_to("absent")
        with self.assertRaises(FileNotFoundError):
            product._lua_headers(self.lua)

    def test_missing_lua_headers_are_reported_before_the_archive_is_read(self):
        shutil.rmtree(self.lua / "lua-5.4.7")
        with patch.object(tarfile, "open") as read:
            with self.assertRaises(FileNotFoundError):
                product._lua_headers(self.lua)
        read.assert_not_called()


if __name__ == "__main__":
    unittest.main()
