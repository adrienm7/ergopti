# tools/build/remap-runtime/product/tests/owned_runtime_product_build_revocation_mutation_test.py
"""A claim or payload revoked during packaging stops it at the very next step.

Covers: Admission, Claim, Payload, Scopes, Layout.
"""

import os
from pathlib import Path
import stat
import sys
import unittest
from unittest.mock import patch
from owned_runtime_product_build_mutation_support import (
    APP,
    BLOCKED,
    MACOS,
    PackageFixture,
    Refusal,
    later,
    mask,
    product,
)


NAME = APP + "-Runtime-Installer.app"


class Revoked(Refusal):
    pass


class Revocable(PackageFixture):
    """A claim and a payload owner the test revokes at a chosen instant."""

    def setUp(self):
        super().setUp()
        self.revoked = False
        self.payload_revoked = False
        self.driver_checks = []

    def claim(self):
        self.claims.append(None)
        if self.revoked:
            raise Revoked("claim revoked")

    def driver_check(self):
        self.driver_checks.append(None)
        if self.payload_revoked:
            raise Revoked("payload revoked")

    def sdk_profile(self, check=None):
        arguments = self.sdk_arguments([])
        arguments["driver_payload_current"] = check or self.driver_check
        return arguments

    def paths(self):
        stage = self.owner / "production_runtime_package"
        _, helper, module = self.staged_paths()
        return stage, stage / NAME / "Contents/Resources/OwnedRuntime", helper, module

    def after_write(self, matches, action):
        """Run `action` right after the first product write that matches."""
        actual, done = product._write_exclusive, []

        def write(path, *args, **kwargs):
            result = actual(path, *args, **kwargs)
            if not done and matches(Path(str(path))):
                done.append(True)
                action()
            return result

        return patch.object(product, "_write_exclusive", write)

    def after_last_validation(self, action):
        """Run `action` once the last staged validation has been fully judged."""
        actual = product._snapshot
        stage = self.paths()[0]

        def snapshot(root, budget, **kwargs):
            result = actual(root, budget, **kwargs)
            if Path(root) == stage and "production_staged_module_validate" in self.names():
                action()
            return result

        return patch.object(product, "_snapshot", snapshot)

    def revoke(self):
        self.revoked = True

    def revoke_payload(self):
        self.payload_revoked = True


class Admission(Revocable):
    def test_a_claim_refused_on_admission_compiles_nothing(self):
        calls = []

        def claim():
            calls.append(None)
            if len(calls) == 1:
                raise Revoked("claim revoked")

        self.refused("claim revoked", lambda: self.package(claim_current=claim))
        self.assertEqual(self.tools.calls, [])

    def test_a_payload_refused_on_admission_compiles_nothing(self):
        def check():
            self.driver_checks.append(None)
            if len(self.driver_checks) == 1:
                raise Revoked("payload revoked")

        self.refused("payload revoked", lambda: self.package(**self.sdk_profile(check)))
        self.assertEqual(self.tools.calls, [])

    def test_root_and_missing_credential(self):
        platform = "production packaging requires an unprivileged native Darwin owner"
        with patch.object(product.os, "getuid", lambda: 0):
            with patch.object(product.os, "geteuid", lambda: 0):
                self.refused(platform, self.package)
        with self.assertRaises(FileNotFoundError):
            self.package(keychain=self.root / "absent")

    def test_a_one_byte_certificate_is_a_certificate(self):
        self.assertEqual(self.package(leaf=b"x")["status"], "native_packaged_products_validated")

    def test_admission_stops_at_the_deadline_instant(self):
        with patch.object(product.time, "monotonic", lambda: 50.0):
            self.refused(
                "original signed claim or budget absent",
                lambda: self.package(deadline=50.0),
            )


class Claim(Revocable):
    def test_a_claim_lost_while_compiling_stages_nothing(self):
        self.tools.hooks["production_module_architectures"] = self.revoke
        self.refused("claim revoked", self.package)
        self.assertFalse(self.paths()[0].exists())

    def test_no_further_directory_after_revocation(self):
        products = self.paths()[1]
        actual = Path.mkdir

        def mkdir(path, *args, **kwargs):
            actual(path, *args, **kwargs)
            if path.parent == products:
                self.revoke()

        with patch.object(Path, "mkdir", mkdir):
            self.refused("claim revoked", self.package)
        self.assertEqual(len(list(products.iterdir())), 1)

    def test_no_further_signed_file_after_revocation(self):
        products = self.paths()[1]
        with self.after_write(lambda path: products in path.parents, self.revoke):
            self.refused("claim revoked", self.package)
        self.assertEqual(len([p for p in products.rglob("*") if p.is_file()]), 1)

    def test_no_further_final_copy_after_revocation(self):
        helper = self.paths()[2]
        with self.after_write(lambda path: helper in path.parents, self.revoke):
            self.refused("claim revoked", self.package)
        self.assertEqual(len([p for p in helper.rglob("*") if p.is_file()]), 1)

    def test_no_final_module_after_the_last_copy(self):
        _, _, helper, module = self.paths()
        source = self.owner / "production_runtime_package" / NAME
        actual = product._write_exclusive

        def files(root):
            return sum(1 for path in root.rglob("*") if path.is_file())

        def write(path, *args, **kwargs):
            result = actual(path, *args, **kwargs)
            if helper in Path(str(path)).parents and files(helper) == files(source):
                self.revoke()
            return result

        with patch.object(product, "_write_exclusive", write):
            self.refused("claim revoked", self.package)
        self.assertFalse(module.exists())

    def test_revocation_before_the_handoff(self):
        with self.after_last_validation(self.revoke):
            self.refused("claim revoked", self.package)

    def test_the_deadline_instant_stops_the_products(self):
        now = [0.0]
        actual = product._snapshot_leaf
        state = {"last": None, "armed": False}

        def leaf(path, deadline):
            result = actual(path, deadline)
            if state["armed"] and path.name == state["last"]:
                now[0] = 50.0
            return result

        def arm():
            work = self.owner / "native_production_parts"
            state["last"] = list(product._snapshot(work, 1e12)[1])[-1]
            state["armed"] = True

        self.tools.hooks["production_module_architectures"] = arm
        with patch.object(product.time, "monotonic", lambda: now[0]):
            with patch.object(product, "_snapshot_leaf", leaf):
                self.refused(
                    "live source/budget changed during packaging",
                    lambda: self.package(deadline=50.0),
                )


class Payload(Revocable):
    MODULE = "installed_physical_source.so"

    def staged_module(self):
        """The signed module of the package: the payload is staged right after it."""
        return self.paths()[0] / self.MODULE

    def destination(self):
        return self.paths()[0] / NAME / "Contents/Resources/VirtualHIDDriverPayload"

    def test_a_revoked_claim_is_seen_before_the_payload_owner(self):
        counted = []

        def revoke():
            counted.append(len(self.driver_checks))
            self.revoke()

        with self.after_write(lambda path: path == self.staged_module(), revoke):
            self.refused("claim revoked", lambda: self.package(**self.sdk_profile()))
        self.assertEqual(len(self.driver_checks), counted[0])

    def test_a_revoked_payload_is_never_staged(self):
        with self.after_write(lambda path: path == self.staged_module(), self.revoke_payload):
            self.refused("payload revoked", lambda: self.package(**self.sdk_profile()))
        self.assertFalse(self.destination().exists())

    def test_a_claim_lost_inside_the_payload_check_stages_nothing(self):
        armed = []

        def check():
            if armed:
                self.revoke()

        with self.after_write(lambda path: path == self.staged_module(), lambda: armed.append(1)):
            self.refused("claim revoked", lambda: self.package(**self.sdk_profile(check)))
        self.assertFalse(self.destination().exists())

    def test_a_claim_lost_inside_the_last_payload_check(self):
        armed = []

        def check():
            if armed:
                self.revoke()

        with self.after_last_validation(lambda: armed.append(True)):
            self.refused("claim revoked", lambda: self.package(**self.sdk_profile(check)))

    def test_a_payload_revoked_before_the_handoff(self):
        with self.after_last_validation(self.revoke_payload):
            self.refused("payload revoked", lambda: self.package(**self.sdk_profile()))


class Scopes(Revocable):
    """The SDK profile holds every product descriptor behind deferred signals."""

    def masks(self, **arguments):
        seen = {}

        def record(name):
            actual = getattr(product, name)

            def wrapped(*args, **kwargs):
                seen.setdefault(name, set()).add(BLOCKED <= mask())
                return actual(*args, **kwargs)

            return patch.object(product, name, wrapped)

        with record("_snapshot"), record("_compiled_bytes"), record("_write_exclusive"):
            self.package(**arguments)
        return seen

    def expected(self, deferred):
        return {name: {deferred} for name in ("_snapshot", "_compiled_bytes", "_write_exclusive")}

    def test_legacy_profile_takes_no_scope(self):
        self.assertEqual(self.masks(), self.expected(False))

    def test_sdk_profile_scopes_every_access(self):
        self.assertEqual(self.masks(**self.sdk_profile()), self.expected(True))


class Layout(Revocable):
    def test_folders_are_never_writable_by_others(self):
        previous = os.umask(0)
        self.addCleanup(os.umask, previous)
        self.package()
        stage, _, helper, module = self.paths()
        self.assertEqual(stat.S_IMODE(stage.stat().st_mode), 0o700)
        installer = stage / NAME
        for folder in (
            installer / "Contents",
            installer / "Contents/MacOS",
            installer / "Contents/Resources",
            installer / "Contents/Resources/OwnedRuntime",
            helper.parent,
            helper,
            module.parent,
        ):
            with self.subTest(folder=str(folder.relative_to(self.root))):
                self.assertEqual(stat.S_IMODE(folder.stat().st_mode), 0o755)

    def test_the_packaging_backend_runs_as_its_own_module(self):
        sys.modules.pop("fixed_live_product_backend", None)
        self.package(deadline=later())
        backend = sys.modules["fixed_live_product_backend"]
        self.assertEqual(backend.__file__, str(self.repository / product.NATIVE_BACKEND))

    def vanishing(self, target):
        """Remove `target` between its existence check and its resolution."""
        actual, done = Path.resolve, []

        def resolve(path, strict=False):
            if path == target and target.exists() and not done:
                done.append(True)
                target.rmdir()
            return actual(path, strict=strict)

        return patch.object(Path, "resolve", resolve)

    def test_an_app_folder_removed_mid_check_is_reported_as_missing(self):
        parent = self.app / ("Contents/Resources/" + MACOS + "/adapters")
        actual, seen = Path.resolve, []

        def resolve(path, strict=False):
            if path == parent:
                seen.append(None)
                if len(seen) == 2:
                    parent.rmdir()
            return actual(path, strict=strict)

        with patch.object(Path, "resolve", resolve):
            with self.assertRaises(FileNotFoundError):
                self.package()

    def test_a_native_folder_removed_mid_check_is_reported_as_missing(self):
        native = self.app / ("Contents/Resources/" + MACOS + "/adapters/native")
        with self.vanishing(native):
            with self.assertRaises(FileNotFoundError):
                self.package()


if __name__ == "__main__":
    unittest.main()
