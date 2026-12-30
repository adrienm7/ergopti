# tools/build/remap-runtime/source/tests/remap_runtime_source_primitives_mutation_test.py
"""Decision logic of the owned source projection over a synthetic pinned factory.

Covers: Primitives, Dependencies, Assembly, Preparation.
"""

import dataclasses
import os
from pathlib import Path
import sys
import time
import types
import unittest
from unittest.mock import patch
import remap_runtime_source_mutation_support as S
from remap_runtime_source_mutation_support import (
    BUILD_REL,
    Base,
    GRABBER,
    LIFECYCLE,
    LOWER,
    PEER,
    REAL,
    RECEIVER,
    REPOSITORY,
    REQUESTS,
    SRC,
    SUBJECT,
    TIMEOUT,
    TRANSPORT_PATH,
    UPPER,
    original,
    sha,
    write,
)
from remap_runtime_source_mutation_fixtures import expected_auth_outputs
from remap_runtime_source_mutation_support import setUpModule, tearDownModule  # noqa: F401


class Primitives(Base):
    def test_require_and_deadline(self):
        SUBJECT.require(1, "code", "message")
        self.refused("code", "message", lambda: SUBJECT.require(0, "code", "message"))
        message = "The original absolute source deadline expired"
        with patch.object(SUBJECT.time, "monotonic", return_value=10.0):
            SUBJECT.deadline(11)
            SUBJECT.deadline(10.5)
            SUBJECT.deadline(10**20 - 1)
            for value in (10, 0, -1, 10**20, "11", True, None, float("nan")):
                with self.subTest(value=value):
                    self.refused("deadline", message, lambda: SUBJECT.deadline(value))
        with patch.object(SUBJECT.time, "monotonic", return_value=-5.0):
            self.refused("deadline", message, lambda: SUBJECT.deadline(0))
            SUBJECT.deadline(0.5)

    def test_identity_fields(self):
        info = types.SimpleNamespace(
            st_dev=1,
            st_ino=2,
            st_uid=3,
            st_mode=4,
            st_nlink=5,
            st_size=6,
            st_mtime_ns=7,
            st_ctime_ns=8,
        )
        self.assertEqual(SUBJECT.identity(info), (1, 2, 3, 4, 5, 6, 7, 8))

    def test_root_identity(self):
        root = self.scratch()
        info = root.lstat()
        self.assertEqual(
            SUBJECT.root_identity(root), (info.st_dev, info.st_ino, info.st_uid, info.st_mode)
        )
        link = root / "link"
        link.symlink_to(root)
        write(root / "file", b"x")
        relative = "Source root redirects or is relative"
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(root)
        for value in (str(root), Path("."), link):
            with self.subTest(value=value):
                self.refused("unsafe_path", relative, lambda: SUBJECT.root_identity(value))
        owned = "Source root is not an owned directory"
        self.refused("unsafe_path", owned, lambda: SUBJECT.root_identity(root / "file"))
        with patch.object(SUBJECT.os, "getuid", return_value=os.getuid() + 1):
            self.refused("unsafe_path", owned, lambda: SUBJECT.root_identity(root))
        self.refused(
            "unsafe_path",
            "Actual source root is unavailable",
            lambda: SUBJECT.root_identity(root / "absent"),
        )

    def test_read_input_returns_the_sealed_bytes(self):
        root = self.scratch()
        write(root / "a/b.txt", b"bytes")
        row = SUBJECT.read_input(root, "a/b.txt", 5, time.monotonic() + 10)
        self.assertEqual((row.path, row.data), ("a/b.txt", b"bytes"))
        self.assertEqual(row.identity, SUBJECT.identity((root / "a/b.txt").lstat()))
        with self.assertRaises(dataclasses.FrozenInstanceError):
            row.data = b""
        self.assertFalse(hasattr(row, "__dict__"))

    def test_read_input_refusals(self):
        root = self.scratch()
        write(root / "a/b.txt", b"bytes")
        future = time.monotonic() + 30
        relative = "Relative source path expands or aliases its owner"
        for value in (b"a", None, "", "a//b", "./a", str(root / "a/b.txt"), "a/../a/b.txt"):
            with self.subTest(value=value):
                self.refused(
                    "unsafe_path",
                    relative,
                    lambda: SUBJECT.read_input(root, value, 99, future),
                )

        def read(name, limit=99):
            return SUBJECT.read_input(root, name, limit, future)

        self.refused(
            "source_changed",
            "Retained source descriptor differs or exceeds its bound",
            lambda: read("a/b.txt", 4),
        )
        (root / "alias").symlink_to(root / "a/b.txt")
        (root / "linked").symlink_to(root / "a")
        for name in ("alias", "linked/b.txt"):
            with self.subTest(name=name):
                self.refused("unsafe_path", "Source input redirects", lambda: read(name))
        ordinary = "Source input is not an ordinary singly linked owned file"
        self.refused("unsafe_path", ordinary, lambda: read("a"))
        with patch.object(SUBJECT.os, "getuid", return_value=os.getuid() + 1):
            self.refused("unsafe_path", ordinary, lambda: read("a/b.txt"))
        os.link(root / "a/b.txt", root / "second")
        self.refused("unsafe_path", ordinary, lambda: read("second"))
        self.refused("unsafe_path", "Actual source input is unavailable", lambda: read("absent"))
        self.refused(
            "deadline",
            "The original absolute source deadline expired",
            lambda: SUBJECT.read_input(root, "a/b.txt", 9, 1),
        )

    def test_read_input_redirected_parent_alone_refuses(self):
        root = self.scratch()
        write(root / "a/b.txt", b"bytes")
        actual = Path.resolve

        def resolve(path, strict=False):
            if path == root / "a":
                return root / "elsewhere"
            return actual(path, strict=strict)

        with patch.object(Path, "resolve", resolve):
            self.refused(
                "unsafe_path",
                "Source input redirects",
                lambda: SUBJECT.read_input(root, "a/b.txt", 9, time.monotonic() + 10),
            )

    def test_read_input_detects_changes_between_open_and_return(self):
        root = self.scratch()
        write(root / "b", b"bytes")
        changed = "Source descriptor or selected path changed during read"
        sealed = "Retained source descriptor differs or exceeds its bound"
        actual_open, actual_fstat, actual_resolve = os.open, os.fstat, Path.resolve

        def read():
            return SUBJECT.read_input(root, "b", 99, time.monotonic() + 30)

        def swapped_open(path, flags, *rest):
            write(root / "other", b"bytes")
            os.replace(root / "other", root / "b")
            return actual_open(path, flags, *rest)

        with patch.object(SUBJECT.os, "open", swapped_open):
            self.refused("source_changed", sealed, read)
        opened = []

        def record(path, flags, *rest):
            opened.append(flags)
            return actual_open(path, flags, *rest)

        with patch.object(SUBJECT.os, "open", record):
            read()
        self.assertTrue(opened[0] & os.O_NOFOLLOW)
        self.assertTrue(opened[0] & os.O_NONBLOCK)
        calls = []

        def fstat(descriptor):
            calls.append(descriptor)
            if len(calls) == 2:
                os.utime(root / "b", ns=(1, 1))
            return actual_fstat(descriptor)

        with patch.object(SUBJECT.os, "fstat", fstat):
            self.refused("source_changed", changed, read)
        seen = []

        def resolve(path, strict=False):
            if path == root / "b":
                seen.append(path)
                if len(seen) == 2:
                    return root / "moved"
            return actual_resolve(path, strict=strict)

        with patch.object(Path, "resolve", resolve):
            self.refused("source_changed", changed, read)
        actual_fdopen = os.fdopen

        class Short:
            def __init__(self, stream):
                self.stream = stream

            def __enter__(self):
                return self

            def __exit__(self, *args):
                self.stream.close()

            def fileno(self):
                return self.stream.fileno()

            def read(self, size):
                return self.stream.read(size)[:-1]

        with patch.object(SUBJECT.os, "fdopen", lambda fd, mode: Short(actual_fdopen(fd, mode))):
            self.refused("source_changed", changed, read)

    def test_load_fixed_executes_the_sealed_bytes(self):
        row = SUBJECT.SealedInput("/nowhere/fixed.py", (), b"VALUE = __name__\nWHERE = __file__\n")
        module = SUBJECT.load_fixed("sealed_stand_in", row)
        self.addCleanup(sys.modules.pop, "sealed_stand_in")
        self.assertEqual((module.VALUE, module.WHERE), ("sealed_stand_in", "/nowhere/fixed.py"))
        self.assertIs(sys.modules["sealed_stand_in"], module)


class Dependencies(Base):
    def test_closed_dependency_scope(self):
        rows = SUBJECT.capture_dependencies(S.WORLD.repository, S.WORLD.deadline)
        self.assertEqual(tuple(row.path for row in rows), tuple(p for p, _ in SUBJECT.DEPENDENCIES))
        self.assertEqual(len(rows), 35)
        unreleased = "Actual reviewed parent/auth composition is incomplete"
        pins = SUBJECT.DEPENDENCIES
        for name, value in (
            ("list", list(pins)),
            ("short", pins[:-1]),
            ("long", pins + pins[-1:]),
            ("renamed", (((BUILD_REL + "/a"), ""),) + pins[1:]),
        ):
            with self.subTest(case=name), patch.object(SUBJECT, "DEPENDENCIES", value):
                self.refused(
                    "dependency_unreleased",
                    unreleased,
                    lambda: SUBJECT.capture_dependencies(S.WORLD.repository, S.WORLD.deadline),
                )
        path = self.keep(S.WORLD.repository / pins[0][0])
        path.write_bytes(b"drifted")
        self.refused(
            "dependency_changed",
            "Actual fixed executable source dependency changed",
            lambda: SUBJECT.capture_dependencies(S.WORLD.repository, S.WORLD.deadline),
        )

    def test_real_pins_name_the_checked_out_dependencies(self):
        repository = REPOSITORY
        with patch.multiple(SUBJECT, **REAL):
            rows = SUBJECT.capture_dependencies(
                repository, time.monotonic() + TIMEOUT
            ) + SUBJECT.capture_vhd_dependencies(repository, time.monotonic() + TIMEOUT)
        self.assertEqual(len(rows), 37)

    def test_vhd_dependency_scope(self):
        rows = SUBJECT.capture_vhd_dependencies(S.WORLD.repository, S.WORLD.deadline)
        self.assertEqual(
            tuple(row.path for row in rows),
            ((BUILD_REL + "/remap-runtime/virtual-device/remap_runtime_vhd.hpp"), TRANSPORT_PATH),
        )
        pins = SUBJECT.VHD_DEPENDENCIES
        for value in (list(pins), pins[::-1], pins[:1]):
            with patch.object(SUBJECT, "VHD_DEPENDENCIES", value):
                self.refused(
                    "dependency_unreleased",
                    "Official broker dependency scope differs",
                    lambda: SUBJECT.capture_vhd_dependencies(S.WORLD.repository, S.WORLD.deadline),
                )
        path = self.keep(S.WORLD.repository / pins[0][0])
        path.write_bytes(b"drifted")
        self.refused(
            "dependency_changed",
            "Actual official broker source dependency changed",
            lambda: SUBJECT.capture_vhd_dependencies(S.WORLD.repository, S.WORLD.deadline),
        )


class Assembly(Base):
    def dependencies(self):
        return S.PROJECTION.dependencies

    def auth_originals(self):
        excluded = {path for path, _ in SUBJECT.VHD_ORIGINAL_INPUTS}
        return {path: data for path, data in S.WORLD.originals.items() if path not in excluded}

    def assemble(self, originals=None, dependencies=None):
        return SUBJECT._assemble_outputs(
            self.auth_originals() if originals is None else originals,
            self.dependencies()[:35] if dependencies is None else dependencies,
            S.WORLD.deadline,
        )

    def test_auth_projection_bytes_and_order(self):
        result = self.assemble()
        expected = expected_auth_outputs()
        self.assertEqual(len(expected), 62)
        self.assertEqual([path for path, _ in result], sorted(expected))
        self.assertEqual(dict(result), expected)

    def test_auth_projection_refusals(self):
        self.refused(
            "dependency_changed",
            "Retained dependency inventory differs from the closed factory",
            lambda: self.assemble(dependencies=self.dependencies()[:34]),
        )
        originals = self.auth_originals()
        inventory = "Original source inventory differs"
        extra = dict(originals, extra=b"x")
        self.refused("inventory", inventory, lambda: self.assemble(extra))
        missing = dict(originals)
        del missing[LIFECYCLE]
        self.refused("inventory", inventory, lambda: self.assemble(missing))
        preimage = "Retained actual upstream byte preimage differs"
        for value in (b"other", bytearray(originals[LIFECYCLE])):
            with self.subTest(value=type(value).__name__):
                self.refused(
                    "preimage",
                    preimage,
                    lambda: self.assemble(dict(originals, **{LIFECYCLE: value})),
                )

    def overlap(self, name, message):
        rows = tuple(
            (path, "0" * 64 if path == RECEIVER else digest)
            for path, digest in getattr(SUBJECT, name)
        )
        if name == "STREAM_INPUTS":
            self.assertIn(RECEIVER, [path for path, _ in rows])
        with patch.object(SUBJECT, name, rows):
            self.refused("preimage", message, self.assemble)
            self.refused(
                "preimage",
                message,
                lambda: SUBJECT.prepare_owned_source(
                    S.WORLD.repository, S.WORLD.upstream, S.WORLD.deadline
                ),
            )

    def test_overlapping_scopes_must_agree(self):
        self.overlap("AUTH_VENDOR_ORIGINAL_PREIMAGES", "Source scopes disagree on genuine bytes")
        self.overlap("STREAM_INPUTS", "Stream original overlaps disagree")

    def vhd(self, originals=None, dependencies=None):
        return SUBJECT._assemble_vhd_outputs(
            S.WORLD.originals if originals is None else originals,
            self.dependencies() if dependencies is None else dependencies,
            S.WORLD.deadline,
        )

    def test_broker_projection_follows_the_auth_projection(self):
        result = self.vhd()
        header = (
            S.WORLD.repository / (BUILD_REL + "/remap-runtime/virtual-device/remap_runtime_vhd.hpp")
        ).read_bytes()
        expected = expected_auth_outputs()
        for path in (LOWER, PEER, REQUESTS):
            expected[path] += b"|vhd:" + header
        expected[GRABBER] = S.WORLD.originals[GRABBER] + b"|vhd:" + header + b"|grabber"
        expected[UPPER] = S.WORLD.originals[UPPER] + b"|vhd:" + header
        expected[(SRC + "/share/remap_runtime_vhd.hpp")] = header
        self.assertEqual(len(expected), 65)
        self.assertEqual([path for path, _ in result], sorted(expected))
        self.assertEqual(dict(result), expected)

    def test_broker_projection_refusals(self):
        complete = "Complete official broker source inventory differs"
        for originals, dependencies in (
            (tuple(S.WORLD.originals.items()), None),
            (None, list(self.dependencies())),
            (None, self.dependencies()[:-1]),
        ):
            self.refused("dependency_changed", complete, lambda: self.vhd(originals, dependencies))
        preimage = "Actual official broker caller preimage differs"
        for value in (b"other", bytearray(S.WORLD.originals[GRABBER]), None):
            originals = dict(S.WORLD.originals)
            if value is None:
                del originals[GRABBER]
            else:
                originals[GRABBER] = value
            self.refused("preimage", preimage, lambda: self.vhd(originals))

    def test_broker_projection_closed_scopes(self):
        good = S.WORLD.transport_preimages
        for scope in (good[:-1], good[::-1]):
            with patch.object(S.WORLD, "transport_preimages", scope):
                self.refused(
                    "inventory", "Official broker following projection scope differs", self.vhd
                )
        actual = SUBJECT._assemble_outputs
        with patch.object(SUBJECT, "_assemble_outputs", lambda *a: actual(*a)[:-1]):
            self.refused("inventory", "Original auth projection scope differs", self.vhd)
        output = "Official broker output scope differs"
        with patch.object(S.WORLD, "transport", lambda rows, header: dict(rows, extra=b"")):
            self.refused("inventory", output, self.vhd)
        replaced = tuple(
            (
                (SRC + "/share/remap_runtime_vhd.hpp")
                if path == (SRC + "/share/constants.hpp")
                else path,
                data,
            )
            for path, data in actual(
                self.auth_originals(), self.dependencies()[:35], S.WORLD.deadline
            )
        )
        with patch.object(SUBJECT, "_assemble_outputs", lambda *a: replaced):
            self.refused("inventory", "Official broker header already owned", self.vhd)


class Preparation(Base):
    def test_canonical_projection_is_complete(self):
        self.assertEqual(S.PROJECTION.repository, S.WORLD.repository)
        self.assertEqual(S.PROJECTION.upstream, S.WORLD.upstream)
        self.assertEqual(
            S.PROJECTION.repository_identity, SUBJECT.root_identity(S.WORLD.repository)
        )
        self.assertEqual(S.PROJECTION.upstream_identity, SUBJECT.root_identity(S.WORLD.upstream))
        self.assertEqual(
            S.PROJECTION.pins, (("upstream", "up-pin"), ("cpm", "cpm-pin"), ("vhd", "vhd-pin"))
        )
        self.assertEqual(
            S.PROJECTION.inventory,
            tuple((r.path, r.mode, r.git_oid, r.sha256) for r in S.WORLD.inventory_rows),
        )
        self.assertEqual(
            {row.path: row.data for row in S.PROJECTION.source_inputs}, S.WORLD.originals
        )
        self.assertEqual(len(S.PROJECTION.dependencies), 37)
        self.assertEqual(len(S.PROJECTION.replacements), 65)
        self.assertEqual((S.PROJECTION.sdk_dependencies, S.PROJECTION.sdk_originals), ((), ()))
        self.assertIn((S.WORLD.upstream, ".", "up-pin", S.WORLD.deadline), S.WORLD.inventory_calls)
        with self.assertRaises(dataclasses.FrozenInstanceError):
            S.PROJECTION.pins = ()
        self.assertFalse(hasattr(S.PROJECTION, "__dict__"))

    def prepare(self):
        return SUBJECT.prepare_owned_source(
            str(S.WORLD.repository), str(S.WORLD.upstream), S.WORLD.deadline
        )

    def test_drifted_preimage_and_occupied_output(self):
        path = self.keep(S.WORLD.upstream / LIFECYCLE)
        path.write_bytes(b"drifted")
        self.refused("preimage", "Genuine upstream preimage drifted", self.prepare)
        path.write_bytes(original(LIFECYCLE))
        header = self.keep(S.WORLD.upstream / (SRC + "/share/remap_runtime_vhd.hpp"))
        occupied = "Generated source header already exists"
        write(header, b"x")
        self.refused("inventory", occupied, self.prepare)
        header.unlink()
        header.symlink_to("absent")
        self.refused("inventory", occupied, self.prepare)

    def test_overlapping_broker_scope(self):
        rows = SUBJECT.VHD_ORIGINAL_INPUTS + ((LIFECYCLE, sha(original(LIFECYCLE))),)
        with patch.object(SUBJECT, "VHD_ORIGINAL_INPUTS", rows):
            self.refused("inventory", "Official broker original scope overlaps", self.prepare)

    def test_deadline_and_roots(self):
        expired = "The original absolute source deadline expired"
        self.refused(
            "deadline",
            expired,
            lambda: SUBJECT.prepare_owned_source(S.WORLD.base / "absent", S.WORLD.upstream, 1),
        )


if __name__ == "__main__":
    unittest.main()
