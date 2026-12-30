# tools/build/remap-runtime/product/tests/owned_runtime_product_build_outer_edges_mutation_test.py
"""Where the product build stops looking, what it orders and what it refuses late."""

import hashlib
import os
from pathlib import Path
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from owned_runtime_product_build_mutation_support import (
    Base,
    HEADERS,
    Native,
    PackageFixture,
    ScopeFixture,
    git,
    later,
    product,
    put,
)


class Admission(Native):
    def test_links_above_the_repository_are_not_judged_again(self):
        actual = Path.is_symlink
        above = self.root

        def is_symlink(path):
            return path == above or actual(path)

        with patch.object(Path, "is_symlink", is_symlink):
            held = product.capture_source(self.repository, product.NATIVE_BACKEND)
        self.addCleanup(held.close)

    def test_a_tabbed_name_under_the_leaf_is_not_that_leaf(self):
        leaf = self.repository / product.NATIVE_BACKEND
        leaf.unlink()
        put(leaf / "a\tb", b"x")
        git(self.repository, "add", "-A")
        self.refused(
            "source is not a resolved regular tracked leaf",
            lambda: product.capture_source(self.repository, product.NATIVE_BACKEND),
        )

    def test_a_header_is_judged_on_its_owner_not_its_group(self):
        headers = self.root / "headers"
        for name, data in HEADERS.items():
            put(headers / name, data)
        actual, mine = product.identity, os.getuid()

        def owned(user, group):
            return lambda info: (*actual(info)[:3], user, group, *actual(info)[5:])

        with patch.object(product, "identity", owned(mine, mine + 1)):
            product._current_hammerspoon_headers(headers)
        with patch.object(product, "identity", owned(mine + 1, mine)):
            self.refused(
                "Hammerspoon header custody changed",
                lambda: product._current_hammerspoon_headers(headers),
            )

    def test_the_receipts_are_compared_once_more_after_the_last_tool(self):
        finished, actual = [], product.source_receipt
        self.tools.hooks["production_module_architectures"] = lambda: finished.append(True)

        def receipt(sources):
            rows = actual(sources)
            return rows[1:] if finished else rows

        with patch.object(product, "source_receipt", receipt):
            self.refused(
                "final native source changed",
                lambda: product.compile_native_parts(
                    str(self.repository), str(self.owner), str(self.lua), later()
                ),
            )


class Hashing(Base):
    def test_a_large_output_is_hashed_in_bounded_steps_over_its_stated_size(self):
        data = b"a" * (64 * 1024 + 1)
        path = self.root / "output"
        put(path, data)
        clock = iter((0.0, 100.0))
        with patch.object(product.time, "monotonic", lambda: next(clock)):
            self.refused("compiled hash budget expired", lambda: product._snapshot_leaf(path, 50.0))
        offered = data + b"b" * len(data)
        with patch.object(
            product.os, "pread", lambda descriptor, size, at: offered[at : at + size]
        ):
            _, digest = product._snapshot_leaf(path, time.monotonic() + 60)
        self.assertEqual(digest, hashlib.sha256(data).hexdigest())


class Retirement(ScopeFixture):
    def test_earlier_unresolved_custody_stays_unresolved(self):
        """An exception arriving as the scope is entered leaves it without debt of its own."""
        actual = product._ResourceDescriptorScope.__enter__

        def interrupted(scope):
            actual(scope)
            raise KeyboardInterrupt

        for prior in (None, SimpleNamespace(debt=False), SimpleNamespace(debt=True)):
            with self.subTest(prior=prior):
                primary = ValueError("p")
                if prior is not None:
                    primary._resource_custody = prior
                source = self.source()
                with patch.object(product._ResourceDescriptorScope, "__enter__", interrupted):
                    product._retire_sdk_sources([], source, primary)
                custody = primary._resource_custody
                self.assertIs(custody.prior_custody, prior)
                self.assertIs(bool(custody.debt), prior is not None and prior.debt)
                os.close(source.descriptor)


class Order(PackageFixture):
    DEEP = "a/b"
    LONG = ("aaaaaaaaaaaaaaaaaaaaaaaa", "zzzzzzzzzzzzzzzzzzzzzzzz")

    def made(self, action):
        """Every directory made while the action runs, in order."""
        actual, rows = Path.mkdir, []

        def mkdir(path, *arguments, **options):
            actual(path, *arguments, **options)
            rows.append(path)

        with patch.object(Path, "mkdir", mkdir):
            action()
        return rows

    def shallowest_first(self, rows, base):
        names = [path.relative_to(base).as_posix() for path in rows if base in path.parents]
        self.assertEqual(names, sorted(names, key=lambda name: (name.count("/"), name)))
        return names

    def test_signed_directories_are_made_by_depth_then_name(self):
        first, last = self.LONG
        # The stamps sort against the names, so only the name can order equals.
        for place, name in enumerate((last, first, self.DEEP, "a")):
            self.directories["Runtime/" + name] = (place, 0, 0, self.stamp(0o755)[3])
        rows = self.made(self.package)
        installer, _, _ = self.staged_paths()
        names = self.shallowest_first(rows, installer / "Contents/Resources/OwnedRuntime")
        self.assertIn(self.DEEP, names)

    def test_the_staged_copy_is_made_by_depth_then_name(self):
        installer, helper, _ = self.staged_paths()
        first, last = self.LONG

        def extend():
            folder = installer / "Contents"
            made = []
            for spare in ("one", "two"):
                (folder / spare).mkdir()
                made.append(folder / spare)
            older, newer = sorted(made, key=lambda path: path.stat().st_ino)
            # The older folder takes the later name, against the order of creation.
            older.rename(folder / last)
            newer.rename(folder / first)
            (folder / self.DEEP).mkdir(parents=True)

        self.tools.hooks["production_installer_sign"] = extend
        rows = self.made(self.package)
        # The hook makes its folders in the installer, which is outside the copy.
        names = self.shallowest_first(rows, helper)
        self.assertIn("Contents/" + self.DEEP, names)

    def planting(self, after, planted):
        actual = Path.mkdir

        def mkdir(path, *arguments, **options):
            actual(path, *arguments, **options)
            if path.name == after:
                installer, _, _ = self.staged_paths()
                actual(installer / planted, parents=True, exist_ok=True)

        return patch.object(Path, "mkdir", mkdir)

    def test_only_the_bundle_root_has_to_be_new(self):
        with self.planting("production_runtime_package", "Contents"):
            with self.assertRaises(FileExistsError):
                self.package()
        self.reset()
        with self.planting("Contents", "Contents/MacOS"):
            self.assertEqual(self.package()["status"], "native_packaged_products_validated")


if __name__ == "__main__":
    unittest.main()
