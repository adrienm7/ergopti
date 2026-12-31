# tools/build/remap-runtime/product/tests/owned_runtime_product_build_boundaries_mutation_test.py
"""Exact deadlines, size floors and vanished inputs of the owned runtime product build.

Covers: Deadlines, Vanished, Smallest, Custody, Resources.
"""

import json
import os
from pathlib import Path
import signal
import stat
import time
import sys
import unittest
from unittest.mock import patch
from owned_runtime_product_build_mutation_support import (
    BLOCKED,
    Base,
    REPOSITORY,
    ScopeFixture,
    later,
    mask,
    product,
    put,
    rel,
    sha,
)


NOW = 50.0


class Frozen(Base):
    """A clock the test moves, so a deadline can be met to the exact instant."""

    def freeze(self, at=0.0):
        self.now = [at]
        patcher = patch.object(product.time, "monotonic", lambda: self.now[0])
        patcher.start()
        self.addCleanup(patcher.stop)


class Deadlines(Frozen):
    def leaf(self):
        path = self.root / "tree/leaf"
        put(path, b"compiled")
        return path, (product.identity(path.lstat()), sha(b"compiled"))

    def test_the_deadline_instant_is_already_expired(self):
        path, expected = self.leaf()
        empty = self.root / "empty"
        empty.mkdir()
        self.freeze(NOW)
        for reason, operation in (
            ("product snapshot budget expired", lambda: product._snapshot(empty, NOW)),
            ("compiled copy budget expired", lambda: product._compiled_bytes(path, expected, NOW)),
            ("compiled hash budget expired", lambda: product._snapshot_leaf(path, NOW)),
            (
                "product write budget expired",
                lambda: product._write_exclusive(self.root / "out", b"x", 0o644, NOW),
            ),
            (
                "resource copy budget expired",
                lambda: product._stage_virtual_hid_resources(None, None, NOW, lambda: None),
            ),
            (
                "Hammerspoon header acquisition budget expired",
                lambda: product._acquire_hammerspoon_headers(self.root, None, NOW),
            ),
        ):
            with self.subTest(reason=reason):
                self.refused(reason, operation)

    def test_expiry_between_the_walk_and_the_hash(self):
        self.leaf()
        self.freeze()
        actual = os.open

        def acquire(*args, **kwargs):
            self.now[0] = NOW
            return actual(*args, **kwargs)

        with patch.object(product.os, "open", acquire):
            self.refused(
                "product hash budget expired",
                lambda: product._snapshot(self.root / "tree", NOW),
            )

    def test_expiry_at_the_last_resource_boundary(self):
        parent = self.root / "Resources"
        parent.mkdir()
        rows = tuple(zip(product.VIRTUAL_HID_RESOURCE_NAMES, (b"package", b"plist")))
        payload = type("Payload", (), {"resources": rows})()
        self.freeze()
        calls = []

        def current():
            calls.append(None)
            if len(calls) == 8:
                self.now[0] = NOW

        self.refused(
            "resource copy budget expired",
            lambda: product._stage_virtual_hid_resources(parent, payload, NOW, current),
        )


class Vanished(Base):
    """An input that is not there is reported as such, before anything uses it."""

    def test_missing_roots_and_leaves(self):
        absent = self.root / "absent"
        for operation in (
            lambda: product._snapshot(absent, later()),
            lambda: product._current_hammerspoon_headers(absent),
            lambda: product.compile_commands(absent, *self.roots()),
        ):
            with self.assertRaises(FileNotFoundError):
                operation()

    def roots(self):
        for name in ("work", "MacOSX.sdk", "headers"):
            (self.root / name).mkdir(exist_ok=True)
        return (self.root / name for name in ("work", "MacOSX.sdk", "headers"))

    def test_missing_lua_archive(self):
        with self.assertRaises(FileNotFoundError):
            product._lua_headers(self.root)

    @unittest.skipIf(
        sys.version_info < (3, 13), "the standard library tells a loop of links another way"
    )
    def test_a_repository_loop_never_reaches_git(self):
        loop = self.root / "loop"
        loop.symlink_to(loop)
        with patch.object(product.subprocess, "run") as run:
            with self.assertRaises(OSError):
                product.capture_source(loop, product.MODULE_SOURCE)
        run.assert_not_called()

    def test_a_removed_held_source_is_not_current(self):
        path = self.root / "source"
        put(path, b"data")
        descriptor = os.open(path, os.O_RDONLY)
        held = product.HeldSource(
            path, descriptor, product.identity(os.fstat(descriptor)), b"data", "blob"
        )
        self.addCleanup(held.close)
        held.current()
        path.unlink()
        with self.assertRaises(FileNotFoundError):
            held.current()

    @unittest.skipIf(
        sys.version_info < (3, 13), "the standard library tells a loop of links another way"
    )
    def test_a_missing_resource_parent_takes_no_descriptor(self):
        loop = self.root / "loop"
        loop.symlink_to(loop)
        rows = tuple(zip(product.VIRTUAL_HID_RESOURCE_NAMES, (b"package", b"plist")))
        payload = type("Payload", (), {"resources": rows})()
        with self.assertRaises(OSError) as caught:
            product._stage_virtual_hid_resources(loop, payload, later(), lambda: None)
        self.assertFalse(hasattr(caught.exception, "_resource_custody"))

    def test_an_empty_leaf_name_creates_nothing(self):
        descriptor = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
        self.addCleanup(os.close, descriptor)
        with self.assertRaises(FileNotFoundError):
            product._write_exclusive("", b"x", 0o644, later(), directory_descriptor=descriptor)
        self.assertEqual(os.listdir(self.root), [])

    def test_a_child_directory_removed_during_the_walk(self):
        child = self.root / "tree/child"
        child.mkdir(parents=True)
        actual = Path.lstat

        def lstat(path):
            info = actual(path)
            if path == child:
                os.rmdir(child)
            return info

        with patch.object(Path, "lstat", lstat):
            with self.assertRaises(FileNotFoundError):
                product._snapshot(self.root / "tree", later())

    def test_a_child_swapped_for_a_link_is_never_followed(self):
        put(self.root / "tree/leaf", b"x")
        (self.root / "tree/child").mkdir()
        put(self.root / "outside/secret", b"x")
        actual = os.pread

        def pread(*args):
            child = self.root / "tree/child"
            if not child.is_symlink():
                child.rmdir()
                child.symlink_to(self.root / "outside")
            return actual(*args)

        with patch.object(product.os, "pread", pread):
            directories, files = product._snapshot(self.root / "tree", later())
        self.assertEqual((set(directories), set(files)), ({"."}, {"leaf"}))


class Smallest(Base):
    """One byte is a legitimate artifact: only an empty one has no content."""

    def test_one_byte_leaves(self):
        path = self.root / "one"
        put(path, b"x")
        observed = product._snapshot_leaf(path, later())
        self.assertEqual(observed[1], sha(b"x"))
        self.assertEqual(product._compiled_bytes(path, observed, later()), b"x")

    def test_one_byte_lua_archive_is_judged_on_its_digest(self):
        put(self.root / "lua.tar.gz", b"x")
        self.refused("Lua archive pin changed", lambda: product._lua_headers(self.root))

    def test_lua_archive_pin_is_the_released_one(self):
        pins = REPOSITORY / rel("tools.build") / "macos/native-source-pins.json"
        released = json.loads(pins.read_text(encoding="utf-8"))
        self.assertIn(product.LUA_ARCHIVE_SHA256, json.dumps(released))
        self.assertEqual(len(product.LUA_ARCHIVE_SHA256), 64)


class Custody(ScopeFixture):
    def test_a_successful_scope_does_not_swallow_later_errors(self):
        scope = product._ResourceDescriptorScope()
        scope.__enter__()
        self.assertIs(scope.__exit__(None, None, None), False)

    def test_a_scope_that_never_saw_the_mask_records_debt(self):
        scope = product._ResourceDescriptorScope()
        self.assertFalse(scope.__exit__(ValueError, ValueError("primary"), None))
        self.assertTrue(scope.debt)
        self.assertFalse(scope.mask_restored)

    def test_a_refused_open_is_not_recorded_as_closed(self):
        scope = product._ResourceDescriptorScope()
        with self.assertRaises(FileNotFoundError):
            scope.open(self.root / "absent", os.O_RDONLY)
        self.assertEqual(
            scope.owners,
            [{"descriptor": None, "close_attempted": False, "closed": False, "debt": True}],
        )

    def test_the_first_cleanup_refusal_is_the_one_raised(self):
        for exit_calls, expected in (({1, 2}, "call 1"), ({1}, "call 1")):
            before = mask()
            source = self.source(True)
            scope = product._ResourceDescriptorScope((source,))
            scope.__enter__()
            fault, _ = self.mask_fault(exit_calls, False)
            with fault, self.subTest(calls=exit_calls):
                with self.assertRaises(KeyboardInterrupt) as caught:
                    scope.__exit__(None, None, None)
                self.assertEqual(str(caught.exception), expected)
                self.assertIn(caught.exception, scope.failures)
            signal.pthread_sigmask(signal.SIG_SETMASK, before)

    def test_a_leftover_descriptor_refusal_stays_secondary(self):
        scope = product._ResourceDescriptorScope()
        scope.__enter__()
        scope.open(self.root, os.O_RDONLY)
        fault, _ = self.mask_fault({1})
        with fault, self.refuse_close():
            with self.assertRaisesRegex(KeyboardInterrupt, "call 1"):
                scope.__exit__(None, None, None)

    def test_a_close_refusal_is_noted_on_the_pending_refusal(self):
        path = self.root / "leaf"
        put(path, b"compiled")
        os.link(path, self.root / "second")
        expected = (product.identity(path.lstat()), sha(b"compiled"))
        for reason, operation in (
            (
                "product leaf is not one bounded owned regular file",
                lambda scope: product._snapshot(self.root, later(), resource_owner=scope),
            ),
            (
                "compiled leaf custody changed",
                lambda scope: product._compiled_bytes(
                    path, expected, later(), resource_owner=scope
                ),
            ),
            (
                "product write budget expired",
                lambda scope: product._write_exclusive(
                    self.root / "out",
                    b"x",
                    0o644,
                    time.monotonic() - 1,
                    resource_owner=scope,
                ),
            ),
        ):
            with self.subTest(reason=reason):
                scope = product._ResourceDescriptorScope()
                with self.refuse_close():
                    error = self.refused(reason, lambda: operation(scope))
                self.assertEqual(error.__notes__, ["Resource close also refused: OSError"])

    def test_directory_writes_defer_signals(self):
        descriptor = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
        self.addCleanup(os.close, descriptor)
        actual, masks = os.write, []
        before = mask()

        def write(*args):
            masks.append(mask())
            return actual(*args)

        with patch.object(product.os, "write", write):
            product._write_exclusive("a", b"x", 0o644, later(), directory_descriptor=descriptor)
            product._write_exclusive(self.root / "b", b"x", 0o644, later())
        self.assertEqual(masks, [before | BLOCKED, before])

    def test_a_link_to_the_written_file_is_not_the_output(self):
        path = self.root / "out"
        actual = os.write

        def write(*args):
            count = actual(*args)
            path.rename(self.root / "moved")
            path.symlink_to(self.root / "moved")
            return count

        with patch.object(product.os, "write", write):
            self.refused(
                "output identity changed",
                lambda: product._write_exclusive(path, b"x", 0o644, later()),
            )


class Resources(Base):
    def setUp(self):
        super().setUp()
        self.parent = self.root / "a/Resources"
        self.parent.mkdir(parents=True)
        rows = tuple(zip(product.VIRTUAL_HID_RESOURCE_NAMES, (b"package", b"plist")))
        self.payload = type("Payload", (), {"resources": rows})()
        self.calls = []

    def stage(self, current=None):
        return product._stage_virtual_hid_resources(
            self.parent, self.payload, later(), current or (lambda: None)
        )

    def test_the_payload_directory_is_not_writable_by_others(self):
        previous = os.umask(0)
        self.addCleanup(os.umask, previous)
        target, _ = self.stage()
        self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o755)

    def test_an_ancestor_swapped_for_a_link_is_refused(self):
        def current():
            self.calls.append(None)
            if len(self.calls) == 3:
                (self.root / "a").rename(self.root / "moved")
                (self.root / "a").symlink_to(self.root / "moved")

        self.refused("resource ancestor redirects", lambda: self.stage(current))

    def test_a_parent_removed_at_the_last_boundary(self):
        actual = Path.lstat

        def current():
            self.calls.append(None)

        def lstat(path):
            info = actual(path)
            if path == self.parent / "VirtualHIDDriverPayload" and len(self.calls) == 8:
                self.parent.rename(self.root / "gone")
            return info

        with patch.object(Path, "lstat", lstat):
            with self.assertRaises(FileNotFoundError):
                self.stage(current)

    def test_every_copy_is_read_back(self):
        actual = product._snapshot

        def touched(root, deadline, **kwargs):
            result = actual(root, deadline, **kwargs)
            os.utime(root / product.VIRTUAL_HID_RESOURCE_NAMES[0], ns=(1, 1))
            return result

        with patch.object(product, "_snapshot", touched):
            self.refused("compiled leaf custody changed", self.stage)


if __name__ == "__main__":
    unittest.main()
