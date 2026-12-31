# tools/build/remap-runtime/product/tests/owned_runtime_product_build_rosters_mutation_test.py
"""Admission, custody and command planning of the owned runtime product build.

Covers: Rosters, Primitives, CaptureSource.
"""

import hashlib
import os
from pathlib import Path
import subprocess
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from owned_runtime_product_build_mutation_support import (
    ARCHS,
    BUILD_REL,
    Base,
    DNS,
    L,
    REPOSITORY,
    Refusal,
    SLUG,
    SWIFT_FOLDER,
    git,
    product,
    put,
    sha,
)


class Rosters(Base):
    def test_declared_rosters(self):
        swift = L + SWIFT_FOLDER + "/"

        def owned(*names):
            return tuple(swift + name + ".swift" for name in names)

        self.assertEqual(
            product.HELPER_SOURCES,
            ((BUILD_REL + "/owned-runtime-installer/InstallerMain.swift"),)
            + owned(
                "OwnedRuntimeFirstInstallOwner",
                "OwnedRuntimeBootstrapStageOwner",
                "OwnedRuntimeInstallOwner",
                "OwnedRuntimeInstallWorker",
                "OwnedRuntimePublisherIdentity",
                "OwnedRuntimeInstallJournal",
                "OwnedRuntimeServiceLifecycleLock",
                "LauncherConstants",
                "_generated/Identifiers.generated",
            ),
        )
        self.assertEqual(
            product.VALIDATOR_SOURCES,
            ((BUILD_REL + "/owned-runtime-installer/BuildValidationMain.swift"),)
            + owned(
                "OwnedRuntimeBuildValidationEntry",
                "OwnedRuntimeInstallOwner",
                "OwnedRuntimeInstallWorker",
                "OwnedRuntimePublisherIdentity",
                "LauncherConstants",
                "_generated/Identifiers.generated",
            ),
        )
        extra = (
            L + "CPOSIXCompatibility/OwnedRuntimeLifecycleContract.c",
            L + "CPOSIXCompatibility/include/OwnedRuntimeLifecycleContract.h",
            L + "CPOSIXCompatibility/include/OwnedRuntimeSignatureCompatibility.h",
            (BUILD_REL + "/owned-runtime-native/installed_physical_source.mm"),
            (BUILD_REL + "/remap-runtime/publisher/InstalledRuntimePublisher.hpp"),
        )
        self.assertEqual(
            product.SOURCE_PATHS,
            tuple(dict.fromkeys(product.HELPER_SOURCES + product.VALIDATOR_SOURCES + extra)),
        )
        self.assertEqual(
            product.product_source_paths(daemon_report=True), product.REPORT_SOURCE_PATHS
        )
        self.assertEqual(product.ARCHITECTURES, ARCHS)
        for path in product.REPORT_SOURCE_PATHS + (product.NATIVE_BACKEND,):
            self.assertTrue((REPOSITORY / path).is_file(), path)

    def test_declared_pins_and_identifiers(self):
        repository = REPOSITORY
        self.assertEqual(
            sha((repository / product.NATIVE_BACKEND).read_bytes()), product.NATIVE_BACKEND_SHA256
        )
        supplier = repository / (BUILD_REL + "/core_sdk/sdk_source.py")
        self.assertEqual(sha(supplier.read_bytes()), product.SDK_SOURCE_SUPPLIER_SHA256)
        build = (repository / (BUILD_REL + "/remap-runtime/remap_runtime_build.py")).read_text(
            encoding="utf-8"
        )
        self.assertIn(product.CURRENT_SOURCE_FACTORY_SHA256, build)
        self.assertEqual(
            product.CORE_IDLE_FACTORY_SHA256,
            "d30b414066703652ed8d59cf668c0db4f6d8fed0aeebb1f9eb7ac5ed46f6fc22",
        )
        self.assertEqual(
            (product.INSTALLER_ID, product.MODULE_ID),
            (
                (DNS + "." + SLUG + ".runtime-installer"),
                (DNS + "." + SLUG + ".installed-physical-source"),
            ),
        )
        self.assertEqual(product.HAMMERSPOON_COMMIT, "1469832361b4c3687ec7d589c1b4efe4d3b742ee")
        self.assertEqual(
            [(name, size) for name, size, _, _ in product.HAMMERSPOON_HEADERS],
            [
                ("lua.h", 15949),
                ("lauxlib.h", 9314),
                ("luaconf.h", 23620),
                ("lualib.h", 1116),
                ("lua.hpp", 191),
            ],
        )
        for _, _, blob, digest in product.HAMMERSPOON_HEADERS:
            self.assertEqual((len(blob), len(digest)), (40, 64))
        self.assertEqual(product.REPORT_MODULE_MAP_MODE, 0o644)
        self.assertEqual(
            product.VIRTUAL_HID_RESOURCE_NAMES,
            (
                "Karabiner-DriverKit-VirtualHIDDevice-8.5.0.pkg",
                "org.pqrs.service.daemon.Karabiner-VirtualHIDDevice-Daemon.plist",
            ),
        )

    def test_profile_and_module_map(self):
        self.refused(
            "unknown native product profile",
            lambda: product.product_source_paths(daemon_report=1),
        )
        header = "/r/" + L + "CPOSIXCompatibility/include/CPOSIXCompatibility.h"
        self.assertEqual(
            product.report_module_map("/r"),
            b'module CPOSIXCompatibility { header "' + header.encode() + b'" export * }\n',
        )
        quoted = product.report_module_map('/a"b\\c')
        self.assertIn(b'header "/a\\"b\\\\c/apps', quoted)
        for bad in ("/a\nb", "/a\rb", "/a\0b"):
            self.refused("invalid report module path", lambda: product.report_module_map(bad))

    def test_architecture_check(self):
        self.assertEqual(
            product.architecture_check_command("/x"),
            ["/usr/bin/lipo", "/x", "-verify_arch", "arm64", "x86_64"],
        )


class Primitives(Base):
    def test_require_and_identity(self):
        product.require(True, "r")
        self.refused("r", lambda: product.require(False, "r"))
        info = SimpleNamespace(
            st_dev=1,
            st_ino=2,
            st_mode=3,
            st_uid=4,
            st_gid=5,
            st_nlink=6,
            st_size=7,
            st_mtime_ns=8,
            st_ctime_ns=9,
        )
        self.assertEqual(product.identity(info), (1, 2, 3, 4, 5, 6, 7, 8, 9))

    def held(self):
        leaf = self.root / "d/leaf"
        put(leaf, b"data")
        descriptor = os.open(leaf, os.O_RDONLY)
        held = product.HeldSource(leaf, descriptor, product.identity(leaf.stat()), b"data", "blob")
        self.addCleanup(held.close)
        return held

    def test_held_source_currentness(self):
        held = self.held()
        held.current()

        def reason(text):
            return self.refused(text, held.current)

        with patch.object(Path, "resolve", lambda path, strict=False: self.root):
            reason("source acquired a linked ancestor")
        with patch.object(product.os, "fstat", lambda fd: os.stat_result((0,) * 10)):
            reason("held source metadata changed")
        with patch.object(Path, "lstat", lambda path: os.stat_result((0,) * 10)):
            reason("source name or identity changed")
        for data in (b"dat", b"datX", b"data+"):
            with patch.object(product.os, "pread", lambda fd, n, o: data):
                reason("held source bytes changed")
        sizes = []
        with patch.object(product.os, "pread", lambda fd, n, o: sizes.append((n, o)) or b"data"):
            held.current()
        self.assertEqual(sizes, [(5, 0)])

    def test_held_source_close_is_once(self):
        held = self.held()
        descriptor = held.descriptor
        closed = []
        with patch.object(product.os, "close", closed.append):
            held.close()
            held.close()
        self.assertEqual((closed, held.descriptor), ([descriptor], -1))
        os.close(descriptor)
        zero = product.HeldSource(self.root, 0, (), b"", "")
        with patch.object(product.os, "close", closed.append):
            zero.close()
        self.assertEqual(closed[-1], 0)

    def test_source_receipt(self):
        held = self.held()
        self.assertEqual(
            product.source_receipt([held]),
            (
                {
                    "path": str(held.path),
                    "git_blob": "blob",
                    "bytes": 4,
                    "sha256": sha(b"data"),
                },
            ),
        )
        held.path.write_bytes(b"other")
        with self.assertRaises(Refusal):
            product.source_receipt([held])


class CaptureSource(Base):
    NAME = product.MODULE_SOURCE

    def setUp(self):
        super().setUp()
        self.path = self.root / self.NAME
        put(self.path, b"module source\n")
        git(self.root, "init", "-q")
        git(self.root, "add", "--", self.NAME)

    def capture(self, repository=None, relative=None):
        held = product.capture_source(repository or self.root, relative or self.NAME)
        self.addCleanup(held.close)
        return held

    def test_admits_the_index_blob(self):
        held = self.capture(str(self.root))
        self.assertEqual(held.data, b"module source\n")
        self.assertEqual(held.path, self.path)
        header = b"blob 14\0module source\n"
        self.assertEqual(held.git_blob, hashlib.sha1(header).hexdigest())
        held.current()

    def test_name_and_repository_admission(self):
        self.refused("unknown product source", lambda: self.capture(relative="AGENTS.md"))
        canonical = "repository must be its canonical absolute path"
        link = self.root / "link"
        link.symlink_to(self.root)
        self.refused(canonical, lambda: self.capture(link))
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.root)
        self.refused(canonical, lambda: self.capture(Path(".")))

    def test_linked_ancestors_are_refused(self):
        linked = "source has a linked ancestor"
        self.path.rename(self.root / "real.mm")
        self.path.symlink_to(self.root / "real.mm")
        self.refused(linked, self.capture)
        self.path.unlink()
        (self.root / "real.mm").rename(self.path)
        top = self.root / Path(self.NAME).parts[0]
        top.rename(self.root / "moved")
        top.symlink_to(self.root / "moved")
        self.refused(linked, self.capture)

    def test_git_admission(self):
        git(self.root, "rm", "-q", "--cached", "--", self.NAME)
        self.refused("source is not one tracked leaf", self.capture)
        git(self.root, "add", "--", self.NAME)
        git(self.root, "update-index", "--chmod=+x", "--", self.NAME)
        self.refused("source is not a resolved regular tracked leaf", self.capture)
        git(self.root, "update-index", "--chmod=-x", "--", self.NAME)
        self.path.write_bytes(b"worktree drift\n")
        before = self.fds()
        self.refused("source differs from its actual Git index blob", self.capture)
        self.assertEqual(self.fds(), before)

    def test_git_failures(self):
        actual = subprocess.run

        def fail(which, **changes):
            def run(command, **kwargs):
                result = actual(command, **kwargs)
                if command[1] == which:
                    for key, value in changes.items():
                        setattr(result, key, value)
                return result

            return patch.object(product.subprocess, "run", run)

        for changes in ({"returncode": 1}, {"stderr": b"warning"}):
            with fail("ls-files", **changes):
                self.refused("Git source admission failed", self.capture)
            with fail("cat-file", **changes):
                self.refused("Git blob admission failed", self.capture)
        stage = b"100644 " + b"0" * 40 + b" 1\t" + self.NAME.encode() + b"\0"
        other = b"100644 " + b"0" * 40 + b" 0\tother\0"
        for stdout in (stage, other):
            with fail("ls-files", stdout=stdout):
                self.refused("source is not a resolved regular tracked leaf", self.capture)
        record = actual(
            ["git", "ls-files", "--stage", "-z", "--", self.NAME],
            cwd=self.root,
            capture_output=True,
        ).stdout
        for stdout in (record + record, record[:-1] + b"\0x"):
            with fail("ls-files", stdout=stdout):
                self.refused("source is not one tracked leaf", self.capture)

    def test_leaf_bounds(self):
        bounded = "source is not a bounded owned ordinary leaf"
        os.link(self.path, self.root / "second")
        self.refused(bounded, self.capture)
        (self.root / "second").unlink()
        with patch.object(product.os, "getuid", return_value=os.getuid() + 1):
            self.refused(bounded, self.capture)
        for size, accepted in ((0, False), (1, True), (4 << 20, True), ((4 << 20) + 1, False)):
            self.path.write_bytes(b"x" * size)
            git(self.root, "add", "--", self.NAME)
            with self.subTest(size=size):
                if accepted:
                    self.assertEqual(len(self.capture().data), size)
                else:
                    self.refused(bounded, self.capture)

    def test_open_does_not_follow_or_leak(self):
        seen = []
        actual = os.open

        def record(path, flags, *rest):
            seen.append(flags)
            return actual(path, flags, *rest)

        with patch.object(product.os, "open", record):
            self.capture()
        self.assertTrue(seen[0] & os.O_NOFOLLOW)
        self.assertTrue(seen[0] & os.O_CLOEXEC)


if __name__ == "__main__":
    unittest.main()
