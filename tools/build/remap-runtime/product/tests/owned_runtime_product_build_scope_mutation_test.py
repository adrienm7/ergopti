# tools/build/remap-runtime/product/tests/owned_runtime_product_build_scope_mutation_test.py
"""Admission, custody and command planning of the owned runtime product build.

Covers: Scope, Writer.
"""

import os
from pathlib import Path
import signal
import stat
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from owned_runtime_product_build_mutation_support import (
    BLOCKED,
    Base,
    Refusal,
    ScopeFixture,
    later,
    mask,
    product,
    put,
)


class Scope(ScopeFixture):
    def test_defers_signals_and_restores_the_mask(self):
        before = mask()
        with product._ResourceDescriptorScope() as scope:
            self.assertEqual(mask(), before | BLOCKED)
            seen = []
            self.assertEqual(scope.callback(lambda: seen.append(mask()) or 7), 7)
            self.assertEqual(seen, [before])
            self.assertEqual(mask(), before | BLOCKED)
            descriptor = scope.open(self.root, os.O_RDONLY)
        self.assertEqual(mask(), before)
        self.assertTrue(scope.mask_restored)
        self.assertFalse(scope.debt)
        self.assertEqual(
            scope.owners,
            [{"descriptor": None, "close_attempted": True, "closed": True, "debt": False}],
        )
        with self.assertRaises(OSError):
            os.fstat(descriptor)

    def test_callback_failure_reblocks(self):
        before = mask()
        with product._ResourceDescriptorScope() as scope:
            with self.assertRaises(KeyError):
                scope.callback(lambda: {}["x"])
            self.assertEqual(mask(), before | BLOCKED)

    def test_close_is_single_use(self):
        with product._ResourceDescriptorScope() as scope:
            descriptor = scope.open(self.root, os.O_RDONLY)
            scope.owners.append(dict(scope.owners[0]))
            scope.close(descriptor)
            scope.owners.pop()
            self.assertTrue(scope.owners[0]["closed"])
            descriptor = scope.open(self.root, os.O_RDONLY)
            scope.owners[1]["close_attempted"] = True
            self.refused(
                "resource descriptor close already attempted", lambda: scope.close(descriptor)
            )
            scope.owners[1]["close_attempted"] = False

    def test_open_mode_and_directory_descriptor(self):
        previous = os.umask(0)
        self.addCleanup(os.umask, previous)
        with product._ResourceDescriptorScope() as scope:
            parent = scope.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
            scope.open("made", os.O_WRONLY | os.O_CREAT, 0o640, dir_fd=parent)
            scope.open("defaulted", os.O_WRONLY | os.O_CREAT, dir_fd=parent)
        self.assertEqual(stat.S_IMODE((self.root / "made").stat().st_mode), 0o640)
        self.assertEqual(stat.S_IMODE((self.root / "defaulted").stat().st_mode), 0o777)

    def test_refused_open_is_retained_debt(self):
        with self.assertRaises(FileNotFoundError) as caught:
            with product._ResourceDescriptorScope() as scope:
                scope.open(self.root / "absent", os.O_RDONLY)
        self.assertTrue(scope.debt)
        self.assertEqual(len(scope.failures), 1)
        self.assertTrue(scope.owners[0]["debt"])
        self.assertIs(caught.exception._resource_custody, scope)

    def test_swallowed_open_refusal_still_refuses_at_exit(self):
        def operation():
            with product._ResourceDescriptorScope() as scope:
                try:
                    scope.open(self.root / "absent", os.O_RDONLY)
                except FileNotFoundError:
                    pass

        self.refused("resource custody retirement unresolved", operation)

    def test_close_refusal_without_a_primary_is_raised(self):
        before = mask()
        with self.assertRaisesRegex(OSError, "unacknowledged") as caught:
            with product._ResourceDescriptorScope() as scope:
                scope.open(self.root, os.O_RDONLY)
                with self.refuse_close():
                    scope.__exit__(None, None, None)
        self.assertTrue(scope.debt)
        self.assertIs(caught.exception._resource_custody, scope)
        self.assertEqual(mask(), before)

    def test_close_refusal_keeps_the_primary(self):
        primary = ValueError("primary")
        scope = product._ResourceDescriptorScope()
        scope.__enter__()
        descriptor = scope.open(self.root, os.O_RDONLY)
        with self.refuse_close():
            self.assertFalse(scope.__exit__(ValueError, primary, None))
        self.assertEqual(primary.__notes__, ["Resource custody also refused: OSError"])
        self.assertIs(primary._resource_custody, scope)
        self.assertTrue(scope.debt)
        self.assertTrue(scope.owners[0]["debt"])
        self.assertIsNotNone(scope.owners[0]["descriptor"], descriptor)

    def test_close_preserving(self):
        with self.assertRaises(Refusal):
            with product._ResourceDescriptorScope() as scope:
                first = scope.open(self.root, os.O_RDONLY)
                second = scope.open(self.root, os.O_RDONLY)
                primary = ValueError("primary")
                with self.refuse_close():
                    scope.close_preserving(first, primary)
                    with self.assertRaises(OSError):
                        scope.close_preserving(second, None)
                self.assertEqual(primary.__notes__, ["Resource close also refused: OSError"])

    def test_primary_is_not_noted_twice_and_prior_custody_is_kept(self):
        primary = ValueError("primary")
        prior = SimpleNamespace(debt=True)
        primary._resource_custody = prior
        scope = product._ResourceDescriptorScope()
        scope.__enter__()
        scope.failures.append(primary)
        self.assertFalse(scope.__exit__(ValueError, primary, None))
        self.assertIs(scope.prior_custody, prior)
        self.assertTrue(scope.debt)
        self.assertEqual(getattr(primary, "__notes__", []), [])
        again = product._ResourceDescriptorScope()
        again.__enter__()
        primary._resource_custody = again
        self.assertFalse(again.__exit__(ValueError, primary, None))
        self.assertIsNone(again.prior_custody)
        self.assertFalse(again.debt)

    def test_recorded_debt_refuses_a_successful_body(self):
        scope = product._ResourceDescriptorScope()
        scope.__enter__()
        scope.debt = True
        self.refused(
            "resource custody retirement unresolved", lambda: scope.__exit__(None, None, None)
        )

    def test_entry_failures_retire_and_refuse(self):
        for call in (1, 2):
            scope = product._ResourceDescriptorScope()
            fault, _ = self.mask_fault({call})
            before = mask()
            with fault:
                with self.assertRaises(KeyboardInterrupt) as caught:
                    scope.__enter__()
            self.assertTrue(scope.debt)
            self.assertIs(caught.exception._resource_custody, scope)
            self.assertEqual(scope.failures, [caught.exception])
            signal.pthread_sigmask(signal.SIG_SETMASK, before)

    def test_callback_reblock_failure(self):
        for operation_fails in (False, True):
            scope = product._ResourceDescriptorScope()
            scope.__enter__()
            fault, _ = self.mask_fault({2})

            def operation():
                if operation_fails:
                    raise ValueError("operation")

            with fault:
                expected = ValueError if operation_fails else KeyboardInterrupt
                with self.assertRaises(expected) as caught:
                    scope.callback(operation)
            self.assertTrue(scope.debt)
            self.assertEqual(len(scope.failures), 1)
            if operation_fails:
                self.assertEqual(
                    caught.exception.__notes__,
                    ["Resource signal deferral also refused: KeyboardInterrupt"],
                )
            scope.debt = False
            scope.failures.clear()
            scope.__exit__(None, None, None)

    def test_exit_deferral_failure_is_raised(self):
        scope = product._ResourceDescriptorScope()
        scope.__enter__()
        fault, _ = self.mask_fault({1})
        with fault:
            with self.assertRaisesRegex(KeyboardInterrupt, "call 1"):
                scope.__exit__(None, None, None)
        self.assertTrue(scope.debt)
        self.assertTrue(scope.mask_restored)

    def test_restore_failure_observes_the_kernel_mask(self):
        for restore, expected in ((True, True), (False, False)):
            before = mask()
            scope = product._ResourceDescriptorScope()
            scope.__enter__()
            fault, calls = self.mask_fault({2}, restore)
            with fault:
                with self.assertRaisesRegex(KeyboardInterrupt, "call 2"):
                    scope.__exit__(None, None, None)
            self.assertEqual(scope.mask_restored, expected)
            self.assertEqual(scope.debt, not expected)
            self.assertEqual(calls, [signal.SIG_BLOCK, signal.SIG_SETMASK, signal.SIG_BLOCK])
            signal.pthread_sigmask(signal.SIG_SETMASK, before)
        scope = product._ResourceDescriptorScope()
        before = mask()
        scope.__enter__()
        fault, _ = self.mask_fault({2, 3}, False)
        with fault:
            with self.assertRaisesRegex(KeyboardInterrupt, "call 2"):
                scope.__exit__(None, None, None)
        self.assertEqual(len(scope.failures), 2)
        self.assertTrue(scope.debt)

    def test_held_sources_are_closed_once(self):
        first, second = self.source(), self.source()
        gone = SimpleNamespace(descriptor=-1)
        with product._ResourceDescriptorScope((first, gone, second)) as scope:
            pass
        self.assertEqual((first.closed, second.closed), (1, 1))
        self.assertEqual((first.descriptor, second.descriptor), (-1, -1))
        self.assertEqual([row["source"] for row in scope.owners], [first, second])
        for row in scope.owners:
            self.assertEqual(
                (row["descriptor"], row["closed"], row["close_attempted"], row["debt"]),
                (None, True, True, False),
            )
        zero = SimpleNamespace(descriptor=0, close=lambda: None)
        with product._ResourceDescriptorScope((zero,)):
            pass
        self.assertEqual(zero.descriptor, -1)

    def test_held_source_refusal(self):
        first, second = self.source(True), self.source(True)
        with self.assertRaisesRegex(OSError, "source close") as caught:
            with product._ResourceDescriptorScope((first, second)) as scope:
                pass
        self.assertIs(caught.exception, scope.failures[0])
        self.assertEqual((first.closed, second.closed, first.descriptor), (1, 1, -1))
        self.assertTrue(scope.debt)
        self.assertEqual([row["debt"] for row in scope.owners], [True, True])

    def test_retire_sdk_sources(self):
        first, backend = self.source(), self.source()
        product._retire_sdk_sources([first], backend, None)
        self.assertEqual((first.closed, backend.closed), (1, 1))
        primary = ValueError("p")
        first, backend = self.source(True), self.source()
        product._retire_sdk_sources([first], backend, primary)
        self.assertEqual((first.closed, backend.closed), (1, 1))
        self.assertEqual(primary.__notes__, ["Resource custody also refused: OSError"])
        first, backend = self.source(True), self.source()
        with self.assertRaisesRegex(OSError, "source close"):
            product._retire_sdk_sources([first], backend, None)

    def test_retirement_with_refused_deferral(self):
        for primary in (None, ValueError("p")):
            prior = SimpleNamespace(debt=True)
            if primary is not None:
                primary._resource_custody = prior
            backend = self.source()
            before = mask()
            fault, _ = self.mask_fault({2})
            with fault:
                if primary is None:
                    with self.assertRaises(KeyboardInterrupt):
                        product._retire_sdk_sources([], backend, primary)
                else:
                    product._retire_sdk_sources([], backend, primary)
            signal.pthread_sigmask(signal.SIG_SETMASK, before)
            self.assertEqual(backend.closed, 1)
            if primary is not None:
                custody = primary._resource_custody
                self.assertIs(custody.prior_custody, prior)
                self.assertTrue(custody.debt)
                self.assertEqual(
                    primary.__notes__,
                    ["SDK source retirement also refused: KeyboardInterrupt"],
                )
        primary = ValueError("p")
        fault, _ = self.mask_fault({2})
        before = mask()
        with fault:
            product._retire_sdk_sources([], self.source(), primary)
        signal.pthread_sigmask(signal.SIG_SETMASK, before)
        self.assertIsNone(primary._resource_custody.prior_custody)


class Writer(Base):
    def write(self, path, data=b"data", mode=0o644, deadline=None, **kwargs):
        return product._write_exclusive(path, data, mode, deadline or later(), **kwargs)

    def test_writes_exact_mode_and_bytes(self):
        previous = os.umask(0o077)
        self.addCleanup(os.umask, previous)
        data = os.urandom(65536 * 2 + 1)
        sizes, synced = [], []
        actual = os.write

        def write(descriptor, chunk):
            sizes.append(len(chunk))
            return actual(descriptor, chunk)

        before = self.fds()
        with patch.object(product.os, "write", write):
            with patch.object(product.os, "fsync", synced.append):
                self.write(self.root / "leaf", data, 0o755)
        self.assertEqual(self.fds(), before)
        self.assertEqual(sizes, [65536, 65536, 1])
        self.assertEqual(len(synced), 1)
        self.assertEqual((self.root / "leaf").read_bytes(), data)
        self.assertEqual(stat.S_IMODE((self.root / "leaf").stat().st_mode), 0o755)

    def test_open_flags(self):
        seen = []
        actual = os.open

        def record(path, flags, *rest, **kwargs):
            seen.append(flags)
            return actual(path, flags, *rest, **kwargs)

        with patch.object(product.os, "open", record):
            self.write(self.root / "leaf")
        for flag in (os.O_WRONLY, os.O_CREAT, os.O_EXCL, os.O_NOFOLLOW, os.O_CLOEXEC):
            self.assertTrue(seen[0] & flag)

    def test_refusals(self):
        leaf = "output leaf bytes or mode refused"
        for data, mode in (
            (bytearray(b"x"), 0o644),
            ("x", 0o644),
            (b"x", 0o600),
            (b"x", True),
            (b"x", 420.0),
        ):
            self.refused(leaf, lambda: self.write(self.root / "a", data, mode))
        self.refused(
            "product write budget expired",
            lambda: self.write(self.root / "b", deadline=time.monotonic() - 1),
        )
        for count in (0, -1):
            with patch.object(product.os, "write", lambda fd, c: count):
                self.refused(
                    "output write refused", lambda: self.write(self.root / ("c%d" % count))
                )
        changed = "output identity changed"
        actual = os.write
        with patch.object(
            product.os, "write", lambda fd, c: actual(fd, c) + 0 if not actual(fd, b"+") else len(c)
        ):
            self.refused(changed, lambda: self.write(self.root / "d"))
        with patch.object(product.os, "getuid", return_value=os.getuid() + 1):
            self.refused(changed, lambda: self.write(self.root / "e"))

        def link(fd, chunk):
            os.link(self.root / "f", self.root / "f2")
            return actual(fd, chunk)

        with patch.object(product.os, "write", link):
            self.refused(changed, lambda: self.write(self.root / "f"))

        def swap(fd, chunk):
            os.replace(self.root / "other", self.root / "g")
            return actual(fd, chunk)

        put(self.root / "other", b"data")
        with patch.object(product.os, "write", swap):
            self.refused(changed, lambda: self.write(self.root / "g"))

    def test_fixed_leaf_under_a_directory_descriptor(self):
        directory = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
        self.addCleanup(os.close, directory)
        before = self.fds()
        self.write("leaf", directory_descriptor=directory)
        self.assertEqual(self.fds(), before)
        self.assertEqual((self.root / "leaf").read_bytes(), b"data")
        (self.root / "sub").mkdir()
        for name in ("sub/x", ".", "..", Path("x"), str(self.root / "y")):
            with self.subTest(name=str(name)):
                self.refused(
                    "resource output is not one fixed leaf",
                    lambda: self.write(name, directory_descriptor=directory),
                )
        with product._ResourceDescriptorScope() as scope:
            self.write("owned", directory_descriptor=directory, resource_owner=scope)
            self.assertEqual([row["closed"] for row in scope.owners], [True])


if __name__ == "__main__":
    unittest.main()
