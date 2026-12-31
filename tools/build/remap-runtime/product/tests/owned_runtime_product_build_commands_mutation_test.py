# tools/build/remap-runtime/product/tests/owned_runtime_product_build_commands_mutation_test.py
"""Admission, custody and command planning of the owned runtime product build.

Covers: Commands, LuaHeaders, HammerspoonHeaders.
"""

import io
import os
from pathlib import Path
import shutil
import stat
import tarfile
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from owned_runtime_product_build_mutation_support import (
    ARCHS,
    BUILD_REL,
    Base,
    HEADERS,
    L,
    LUA_NAMES,
    Refusal,
    header_rows,
    later,
    product,
    put,
    sha,
)


class Commands(Base):
    def setUp(self):
        super().setUp()
        self.repository, self.work = self.root / "repo", self.root / "work"
        self.sdk, self.headers = self.root / "MacOSX15.2.sdk", self.root / "headers"
        for path in (self.repository, self.work, self.sdk, self.headers):
            path.mkdir()

    def commands(self, report=False, **roots):
        arguments = dict(
            repository=self.repository, work=self.work, sdk=self.sdk, lua_headers=self.headers
        )
        arguments.update(roots)
        return product.compile_commands(
            *[str(value) for value in arguments.values()], daemon_report=report
        )

    def in_repository(self, relative):
        return str(self.repository / relative)

    def in_work(self, name):
        return str(self.work / name)

    def clang(self, arch, source, output):
        return [
            "/usr/bin/xcrun",
            "clang",
            "-arch",
            arch,
            "-isysroot",
            str(self.sdk),
            "-mmacosx-version-min=13.0",
            "-I",
            self.in_repository(L + "CPOSIXCompatibility/include"),
            "-c",
            source,
            "-o",
            output,
        ]

    def swift(self, arch, sources, objects, output, defines=()):
        return (
            [
                "/usr/bin/xcrun",
                "swiftc",
                "-parse-as-library",
                "-target",
                arch + "-apple-macosx13.0",
                "-sdk",
                str(self.sdk),
                "-import-objc-header",
                self.in_repository(product.SIGNATURE_HEADER),
            ]
            + list(defines)
            + [self.in_repository(source) for source in sources]
            + objects
            + ["-o", output]
        )

    def module(self, arch):
        return [
            "/usr/bin/xcrun",
            "clang++",
            "-arch",
            arch,
            "-isysroot",
            str(self.sdk),
            "-mmacosx-version-min=13.0",
            "-std=c++17",
            "-fobjc-arc",
            "-bundle",
            "-undefined",
            "dynamic_lookup",
            f'-DERGOPTI_MACOS_FOLDER="{product.rel("ergoptia.macos")}"',
            "-I",
            str(self.headers),
            "-I",
            self.in_repository(BUILD_REL + "/remap-runtime/publisher"),
            "-framework",
            "Foundation",
            "-framework",
            "Security",
            self.in_repository(product.MODULE_SOURCE),
            "-o",
            self.in_work("module_" + arch + ".so"),
        ]

    def report_objects(self, arch):
        rows = []
        for stem in (
            "CPOSIXCompatibility",
            "OwnedProgramCompatibility",
            "OwnedVHDReportSocketIdentity",
        ):
            source = self.in_repository(L + "CPOSIXCompatibility/" + stem + ".c")
            output = self.in_work(stem + "_" + arch + ".o")
            row = ("report_" + stem.lower() + "_" + arch, self.clang(arch, source, output))
            rows.append((row, output))
        return rows

    def architecture_rows(self, arch, report):
        lifecycle = self.in_work("lifecycle_" + arch + ".o")
        source = self.in_repository(product.LIFECYCLE_C)
        rows = [("lifecycle_" + arch, self.clang(arch, source, lifecycle))]
        objects, sources, defines = [lifecycle], product.HELPER_SOURCES, ()
        if report:
            for row, output in self.report_objects(arch):
                rows.append(row)
                objects.append(output)
            sources += product.REPORT_SWIFT_SOURCES + product.IDLE_CORE_SWIFT_SOURCES
            defines = (
                "-D",
                "ERGOPTI_DAEMON_REPORT",
                "-D",
                "ERGOPTI_OWNED_IDLE_CORE",
                "-D",
                "SWIFT_PACKAGE",
                "-I",
                self.in_repository(L + "CPOSIXCompatibility/include"),
                "-Xcc",
                "-fmodule-map-file=" + self.in_work("report.modulemap"),
            )
        installer = self.in_work("installer_" + arch)
        validator = self.in_work("validator_" + arch)
        rows.append(("installer_" + arch, self.swift(arch, sources, objects, installer, defines)))
        rows.append(
            ("validator_" + arch, self.swift(arch, product.VALIDATOR_SOURCES, [], validator))
        )
        rows.append(("module_" + arch, self.module(arch)))
        return rows

    def expected(self, report):
        rows = [row for arch in ARCHS for row in self.architecture_rows(arch, report)]
        for role, suffix in (("installer", ""), ("validator", ""), ("module", ".so")):
            thin = [self.in_work(role + "_" + arch + suffix) for arch in ARCHS]
            argv = ["/usr/bin/lipo", "-create", *thin, "-output", self.in_work(role + suffix)]
            rows.append((role + "_universal", argv))
        return tuple(rows)

    def test_exact_argument_vectors(self):
        for report in (False, True):
            with self.subTest(report=report):
                self.assertEqual(self.commands(report), self.expected(report))

    def test_inputs_are_canonical_roots(self):
        link = self.root / "link"
        link.symlink_to(self.work)
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.root)
        for name in ("repository", "work", "sdk", "lua_headers"):
            for value in (link, "work"):
                with self.subTest(root=name, value=str(value)):
                    self.refused(
                        "noncanonical compile input", lambda: self.commands(**{name: value})
                    )
        put(self.root / "file", b"x")
        invalid = "invalid native compile roots"
        bad_sdks = []
        for name in ("iPhoneOS.sdk", "MacOSX15.sdkx", "MacOSX..sdk", "xMacOSX.sdk"):
            (self.root / name).mkdir()
            bad_sdks.append(self.root / name)
        put(self.root / "MacOSX1.sdk", b"x")
        for roots in [
            {"work": self.root / "file"},
            {"sdk": self.root / "MacOSX1.sdk"},
            {"lua_headers": self.root / "file"},
        ] + [{"sdk": path} for path in bad_sdks]:
            self.refused(invalid, lambda: self.commands(**roots))
        for name in ("MacOSX.sdk", "MacOSX26.sdk"):
            (self.root / name).mkdir()
            self.commands(sdk=self.root / name)
        put(self.work / "stale", b"x")
        self.refused("native compile work directory is not exclusive", self.commands)


class LuaHeaders(Base):
    NAMES = LUA_NAMES

    def build(self, members=None, extracted=None, size=None):
        members = (
            {name: ("header " + name).encode() for name in self.NAMES}
            if members is None
            else members
        )
        buffer = io.BytesIO()
        with tarfile.open(fileobj=buffer, mode="w:gz") as archive:
            for name, data in members.items():
                info = tarfile.TarInfo("lua-5.4.7/src/" + name)
                if data is None:
                    info.type = tarfile.SYMTYPE
                    info.linkname = "x"
                    archive.addfile(info)
                else:
                    info.size = len(data)
                    archive.addfile(info, io.BytesIO(data))
        put(self.root / "lua.tar.gz", buffer.getvalue())
        for name, data in members.items():
            put(self.root / "lua-5.4.7/src" / name, data or b"")
        for name, data in (extracted or {}).items():
            put(self.root / "lua-5.4.7/src" / name, data)
        patcher = patch.object(product, "LUA_ARCHIVE_SHA256", sha(buffer.getvalue()))
        patcher.start()
        self.addCleanup(patcher.stop)

    def headers(self):
        return product._lua_headers(str(self.root))

    def test_returns_directory_and_stamps(self):
        self.build()
        before = self.fds()
        directory, stamps = self.headers()
        self.assertEqual(directory, self.root / "lua-5.4.7/src")
        self.assertEqual(
            stamps,
            tuple((name, product.identity((directory / name).lstat())) for name in self.NAMES),
        )
        self.assertEqual(self.fds(), before)

    def test_root_and_archive_admission(self):
        self.build()
        link = self.root / "link"
        link.symlink_to(self.root)
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.root)
        for value in (link, "."):
            self.refused("Lua build input is not canonical", lambda: product._lua_headers(value))
        archive = self.root / "lua.tar.gz"
        archive.rename(self.root / "real.tar.gz")
        archive.symlink_to(self.root / "real.tar.gz")
        self.refused("Lua archive is not an ordinary input", self.headers)
        archive.unlink()
        archive.mkdir()
        self.refused("Lua archive is not an ordinary input", self.headers)
        archive.rmdir()
        (self.root / "real.tar.gz").rename(archive)
        os.link(archive, self.root / "second")
        self.refused("Lua archive shape refused", self.headers)
        (self.root / "second").unlink()
        data = archive.read_bytes()
        archive.write_bytes(data + b"x")
        self.refused("Lua archive pin changed", self.headers)
        for size in (0, (4 << 20) + 1):
            archive.write_bytes(bytes(size))
            self.refused("Lua archive shape refused", self.headers)
        archive.write_bytes(bytes(4 << 20))
        self.refused("Lua archive pin changed", self.headers)

    def test_archive_identity_must_hold(self):
        self.build()
        actual = Path.lstat

        def lstat(path):
            if path.name == "lua.tar.gz":
                return os.stat_result((0,) * 10)
            return actual(path)

        with patch.object(Path, "lstat", lstat):
            self.refused("Lua archive pin changed", self.headers)

    def test_header_namespace_and_contents(self):
        self.build()
        headers = self.root / "lua-5.4.7/src"
        (self.root / "lua-5.4.7").rename(self.root / "moved")
        (self.root / "lua-5.4.7").symlink_to(self.root / "moved")
        self.refused("Lua header namespace changed", self.headers)
        (self.root / "lua-5.4.7").unlink()
        (self.root / "moved").rename(self.root / "lua-5.4.7")
        differs = "Lua extracted header differs from pinned archive"
        leaf = headers / "lauxlib.h"
        data = leaf.read_bytes()
        leaf.write_bytes(data + b"x")
        self.refused(differs, self.headers)
        leaf.write_bytes(data)
        os.link(leaf, self.root / "second")
        self.refused(differs, self.headers)
        (self.root / "second").unlink()
        leaf.unlink()
        leaf.symlink_to(headers / "lua.h")
        self.refused("Lua header acquired a link", self.headers)

    def test_member_shapes(self):
        base = {name: b"h" for name in self.NAMES}
        for size, accepted in ((1, True), (128 * 1024 - 1, True), (0, False), (128 * 1024, False)):
            with self.subTest(size=size):
                self.build(dict(base, **{"lua.h": b"x" * size}))
                if accepted:
                    self.headers()
                else:
                    self.refused("Lua header archive shape refused", self.headers)
        self.build(dict(base, **{"lua.h": None}))
        self.refused("Lua header archive shape refused", self.headers)
        self.build(base)
        with patch.object(tarfile.TarFile, "extractfile", lambda *a: None):
            self.refused("Lua header absent from pinned archive", self.headers)


class HammerspoonHeaders(Base):
    def setUp(self):
        super().setUp()
        self.directory = self.root / "headers"
        for name, data in HEADERS.items():
            put(self.directory / name, data)
        patcher = patch.object(product, "HAMMERSPOON_HEADERS", header_rows(HEADERS))
        patcher.start()
        self.addCleanup(patcher.stop)

    def current(self, root=None):
        return product._current_hammerspoon_headers(root or self.directory)

    def test_returns_name_stamp_and_digest(self):
        before = self.fds()
        self.assertEqual(
            self.current(),
            tuple(
                (name, product.identity((self.directory / name).lstat()), sha(data))
                for name, data in HEADERS.items()
            ),
        )
        self.assertEqual(self.fds(), before)

    def test_namespace(self):
        changed = "Hammerspoon header namespace changed"
        link = self.root / "link"
        link.symlink_to(self.directory)
        self.refused(changed, lambda: self.current(link))
        put(self.directory / "extra", b"x")
        self.refused(changed, self.current)
        (self.directory / "extra").unlink()
        (self.directory / "lua.h").unlink()
        self.refused(changed, self.current)
        put(self.root / "file", b"x")
        self.refused(changed, lambda: self.current(self.root / "file"))

    def test_custody_and_blob(self):
        custody = "Hammerspoon header custody changed"
        leaf = self.directory / "lua.h"
        data = leaf.read_bytes()
        with patch.object(product.os, "getuid", return_value=os.getuid() + 1):
            self.refused(custody, self.current)
        leaf.write_bytes(data + b"x")
        self.refused(custody, self.current)
        leaf.write_bytes(data)
        os.link(leaf, self.root / "second")
        self.refused(custody, self.current)
        (self.root / "second").unlink()
        exact = "Hammerspoon header is not the exact source Git blob"
        leaf.write_bytes(data.upper())
        self.refused(exact, self.current)
        leaf.write_bytes(data)
        rows = header_rows(HEADERS)
        for index in (2, 3):
            bad = list(rows[0])
            bad[index] = "0" * len(bad[index])
            with patch.object(product, "HAMMERSPOON_HEADERS", (tuple(bad),) + rows[1:]):
                self.refused(exact, self.current)
        with patch.object(product.os, "pread", lambda fd, n, o: data[:-1]):
            self.refused(exact, self.current)
        actual = Path.lstat

        def lstat(path):
            if path == leaf:
                return os.stat_result((0,) * 10)
            return actual(path)

        with patch.object(Path, "lstat", lstat):
            self.refused(exact, self.current)

    def acquire(self, deadline=None, create=True):
        calls = []

        def run_phase(name, argv, cwd, owner, limit):
            calls.append((name, argv, cwd, owner, limit))
            path = Path(argv[argv.index("--output") + 1])
            if create:
                put(path, HEADERS[path.name])

        owner = self.root / "owner"
        owner.mkdir(exist_ok=True)
        limit = deadline or later()
        result = product._acquire_hammerspoon_headers(
            owner, SimpleNamespace(run_phase=run_phase), limit
        )
        return owner, limit, calls, result

    def test_acquisition_downloads_each_pinned_header(self):
        owner, limit, calls, (root, stamps) = self.acquire()
        self.assertEqual(root, owner / "hammerspoon_native_lua_headers")
        self.assertEqual(stat.S_IMODE(root.stat().st_mode), 0o700)
        self.assertEqual(stamps, self.current(root))
        base = (
            "https://raw.githubusercontent.com/Hammerspoon/hammerspoon/"
            "1469832361b4c3687ec7d589c1b4efe4d3b742ee/LuaSkin/lua-5.4.7/src/"
        )
        self.assertEqual(
            calls,
            [
                (
                    "production_hammerspoon_" + name.replace(".", "_"),
                    [
                        "/usr/bin/curl",
                        "--fail",
                        "--silent",
                        "--show-error",
                        "--location",
                        "--proto",
                        "=https",
                        "--proto-redir",
                        "=https",
                        "--tlsv1.2",
                        "--max-filesize",
                        "131072",
                        "--output",
                        str(root / name),
                        base + name,
                    ],
                    owner,
                    owner,
                    limit,
                )
                for name in HEADERS
            ],
        )

    def test_acquisition_refusals(self):
        self.refused(
            "Hammerspoon header acquisition budget expired",
            lambda: self.acquire(time.monotonic() - 1),
        )
        shutil.rmtree(self.root / "owner")
        with patch.object(Path, "exists", lambda path: True):
            self.refused("Hammerspoon header destination already exists", self.acquire)
        shutil.rmtree(self.root / "owner")
        with self.assertRaises(Refusal):
            self.acquire(create=False)


if __name__ == "__main__":
    unittest.main()
