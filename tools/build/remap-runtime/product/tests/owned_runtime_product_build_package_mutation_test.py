# tools/build/remap-runtime/product/tests/owned_runtime_product_build_package_mutation_test.py
"""Admission, custody and command planning of the owned runtime product build.

Covers: Package, PackageCases2.
"""

import os
from pathlib import Path
import plistlib
import stat
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from owned_runtime_product_build_mutation_support import (
    APP,
    DNS,
    LEAF,
    MACOS,
    PackageFixture,
    Refusal,
    SLUG,
    git,
    later,
    product,
    put,
)


class Package(PackageFixture):
    def test_packages_reports_an_unqualified_result(self):
        before = self.fds()
        result = self.package()
        self.assertEqual(self.fds(), before)
        stage = self.owner / "production_runtime_package"
        _, helper, module = self.staged_paths()
        summary = ("source_receipts", "product_snapshot")
        self.assertEqual(
            {key: result[key] for key in result if key not in summary},
            {
                "root": str(stage),
                "staged_helper": str(helper),
                "staged_module": str(module),
                "status": "native_packaged_products_validated",
                "installation_qualified": False,
                "capture_qualified": False,
                "virtual_hid_qualified": False,
            },
        )
        self.assertEqual(result["product_snapshot"], product._snapshot(stage, later()))
        self.assertEqual(len(result["source_receipts"]), len(product.SOURCE_PATHS) + 1)
        self.assertGreater(len(self.claims), 20)

    def test_packaged_and_staged_bundles_hold_the_same_bytes(self):
        self.package()
        installer, helper, module = self.staged_paths()
        contents = installer / "Contents"
        expected = {
            ("MacOS/" + APP + "-Runtime-Installer"): (b"built installer", 0o755),
            "Resources/OwnedRuntime/bin/cli": (b"cli", 0o755),
            "Resources/OwnedRuntime/Core.app/Contents/Info.plist": (b"plist", 0o644),
        }
        for root in (contents, helper / "Contents"):
            for name, (data, mode) in expected.items():
                self.assertEqual((root / name).read_bytes(), data)
                self.assertEqual(stat.S_IMODE((root / name).stat().st_mode), mode)
            self.assertEqual(
                plistlib.loads((root / "Info.plist").read_bytes()),
                {
                    "CFBundleExecutable": (APP + "-Runtime-Installer"),
                    "CFBundleIdentifier": (DNS + "." + SLUG + ".runtime-installer"),
                    "CFBundlePackageType": "APPL",
                    "CFBundleVersion": "1",
                    "CFBundleShortVersionString": "1.0",
                    "LSBackgroundOnly": True,
                },
            )
            self.assertEqual(
                stat.S_IMODE((root / "Resources/OwnedRuntime/bin").stat().st_mode), 0o700
            )
        self.assertFalse((contents / "Resources/VirtualHIDDriverPayload").exists())
        self.assertEqual(module.read_bytes(), b"built module.so")
        self.assertEqual(stat.S_IMODE(module.stat().st_mode), 0o755)
        self.assertEqual(
            (self.owner / "native_production_parts/approved_publisher.der").read_bytes(), LEAF
        )

    def test_signs_and_validates_with_exact_tool_arguments(self):
        limit = later()
        self.package(deadline=limit)
        work = self.owner / "native_production_parts"
        start = self.names().index("production_installer_sign")
        self.assertEqual(
            self.tools.calls[start:],
            [
                ("production_" + name, argv, work, self.owner, limit)
                for name, argv in self.expected_tools()
            ],
        )

    def test_entry_refusals(self):
        platform = "production packaging requires an unprivileged native Darwin owner"
        for target, name, value in (
            (product.sys, "platform", "linux"),
            (product.os, "getuid", lambda: 0),
            (product.os, "geteuid", lambda: os.getuid() + 1),
        ):
            with patch.object(target, name, value):
                self.refused(platform, self.package)
        absent = "original signed claim or budget absent"
        self.refused(absent, lambda: self.package(claim_current=None))
        self.refused(absent, lambda: self.package(deadline=time.monotonic() - 1))
        self.refused("current source owner absent", lambda: self.package(source_current="text"))
        principal = "actual signed principal or certificate missing"
        good = "A" * 40
        for changes in (
            {"signing_identity": None},
            {"signing_identity": "a" * 40},
            {"signing_identity": "A" * 39},
            {"signing_identity": good + "A"},
            {"leaf": bytearray(b"x")},
            {"leaf": b""},
            {"leaf": b"x" * 65537},
        ):
            with self.subTest(changes=str(changes)[:40]):
                self.refused(principal, lambda: self.package(**changes))
        credential = "signing credential custody refused"
        link = self.root / "keylink"
        link.symlink_to(self.keychain)
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.root)
        for value in (link, "signing.keychain", self.root / "lua"):
            self.refused(credential, lambda: self.package(keychain=value))
        actual = Path.stat

        def foreign(path, **kwargs):
            info = actual(path, **kwargs)
            if path == self.keychain:
                fields = list(info)
                fields[4] += 1
                return os.stat_result(fields)
            return info

        with patch.object(Path, "stat", foreign):
            self.refused(credential, self.package)
        self.assertEqual(self.tools.calls, [])

    def test_certificate_size_limit_is_inclusive(self):
        self.package(leaf=b"x" * 65536)

    def test_record_admission(self):

        def current():
            return None

        self.refused(
            "production Core requires the exact idle-gated source factory",
            lambda: self.package(record={"source_factory_sha256": "x"}),
        )
        profile = "production source requires the exact current factory profile"
        good = {
            "schema": 3,
            "source_factory_sha256": product.CURRENT_SOURCE_FACTORY_SHA256,
            "source_profile": "owned_vhd_broker_source_v2",
        }
        for changes in ({"schema": 2}, {"source_factory_sha256": "x"}, {"source_profile": "x"}):
            self.refused(
                profile,
                lambda: self.package(record=dict(good, **changes), source_current=current),
            )
        supplier = "production SDK source supplier differs"
        sdk = dict(good, source_profile="owned_installed_sdk_source_v1")
        for record in (
            sdk,
            dict(sdk, sdk_supplier_sha256="x"),
            dict(good, sdk_supplier_sha256=product.SDK_SOURCE_SUPPLIER_SHA256),
        ):
            self.refused(supplier, lambda: self.package(record=record, source_current=current))
        sdk["sdk_supplier_sha256"] = product.SDK_SOURCE_SUPPLIER_SHA256
        self.refused(
            "report profile cannot acquire SDK payload scope",
            lambda: self.package(record=sdk, source_current=current, daemon_report=True),
        )
        image = object()
        absent = "original staged SDK payload source absent"
        base = dict(
            record=sdk,
            source_current=current,
            staged_source=image,
            driver_payload=SimpleNamespace(image=image),
            driver_payload_current=current,
        )
        for changes in (
            {"staged_source": None},
            {"driver_payload": None},
            {"driver_payload": SimpleNamespace(image=object())},
            {"driver_payload_current": None},
        ):
            self.refused(absent, lambda: self.package(**dict(base, **changes)))
        legacy = "legacy production cannot acquire SDK resource scope"
        for changes in (
            {"staged_source": image},
            {"driver_payload": image},
            {"driver_payload_current": current},
        ):
            self.refused(legacy, lambda: self.package(**changes))
        self.assertEqual(self.tools.calls, [])

    def test_current_source_record_is_checked_with_the_claim(self):
        calls = []
        record = {
            "schema": 3,
            "source_factory_sha256": product.CURRENT_SOURCE_FACTORY_SHA256,
            "source_profile": "owned_vhd_broker_source_v2",
        }
        self.package(record=record, source_current=lambda: calls.append(None))
        # once on admission, then with every claim check after the first
        self.assertEqual(len(calls), len(self.claims))

    def test_sdk_profile_stages_driver_resources_in_both_apps(self):
        checks = []
        before = self.fds()
        self.package(**self.sdk_arguments(checks))
        self.assertEqual(self.fds(), before)
        for root in (
            self.owner / ("production_runtime_package/" + APP + "-Runtime-Installer.app"),
            self.app
            / ("Contents/Resources/OwnedRuntimeInstaller/" + APP + "-Runtime-Installer.app"),
            self.app,
        ):
            payload = root / "Contents/Resources/VirtualHIDDriverPayload"
            self.assertEqual(
                (payload / product.VIRTUAL_HID_RESOURCE_NAMES[0]).read_bytes(), b"package"
            )
        self.assertTrue(checks)

    def test_detached_sdk_payload_during_packaging(self):
        arguments = self.sdk_arguments([])

        def detach():
            arguments["driver_payload"].image = object()

        self.tools.hooks["production_module_architectures"] = detach
        self.refused("original SDK payload detached", lambda: self.package(**arguments))

    def test_main_payload_change_before_handoff(self):
        arguments = self.sdk_arguments([])

        def change():
            os.utime(
                self.app
                / "Contents/Resources/VirtualHIDDriverPayload"
                / product.VIRTUAL_HID_RESOURCE_NAMES[0],
                ns=(1, 1),
            )

        actual = product._snapshot
        calls = []

        def snapshot(root, budget, **kwargs):
            if Path(root).name == "VirtualHIDDriverPayload" and self.app in Path(root).parents:
                calls.append(None)
                if len(calls) == 2:
                    change()
            return actual(root, budget, **kwargs)

        with patch.object(product, "_snapshot", snapshot):
            self.refused(
                "Main payload resources changed before outer signing handoff",
                lambda: self.package(**arguments),
            )

    def test_signed_inventory_must_stay_in_runtime(self):
        directories = "signed directory inventory escaped fixed Runtime products"
        files = "signed file inventory escaped fixed Runtime products"
        for changes, reason in (
            ({"directories": {"Other": self.stamp(0o755)}}, directories),
            ({"directories": {"Runtime/x": self.stamp(0o750)}}, directories),
            ({"files": {"Other/x": self.files["Runtime/bin/cli"]}}, files),
        ):
            self.reset()
            with self.subTest(reason=reason):
                self.refused(reason, lambda: self.package(**changes))

    def test_validator_streams_and_stability(self):
        stream = "native product validator emitted an unrecognized stream"
        final = "final staged native product validation or custody changed"
        for name, reason in (
            ("production_products_validate", stream),
            ("production_staged_module_validate", final),
        ):
            for output in ((b"o", b""), (b"", b"e")):
                self.reset()
                self.tools.validator_output[name] = output
                with self.subTest(name=name, output=output):
                    self.refused(reason, self.package)
        stage = self.owner / "production_runtime_package"
        helper = self.app / "Contents/Resources/OwnedRuntimeInstaller"
        module = (
            self.app
            / ("Contents/Resources/" + MACOS + "/adapters/native")
            / "installed_physical_source.so"
        )
        cases = (
            (
                "production_module_validate",
                lambda: os.utime(stage / "installed_physical_source.so", ns=(1, 1)),
                "native validation changed product identities/content",
            ),
            (
                "production_staged_installer_validate",
                lambda: os.utime(
                    helper / (APP + "-Runtime-Installer.app/Contents/Info.plist"), ns=(1, 1)
                ),
                final,
            ),
            ("production_staged_installer_validate", lambda: os.utime(module, ns=(1, 1)), final),
            (
                "production_staged_installer_validate",
                lambda: os.utime(stage / "installed_physical_source.so", ns=(1, 1)),
                final,
            ),
        )
        for phase, change, reason in cases:
            self.reset()
            self.tools.hooks[phase] = change
            with self.subTest(phase=phase):
                self.refused(reason, self.package)

    def test_compiled_artifacts_and_sources_are_retained(self):
        work = self.owner / "native_production_parts"
        for change, reason in (
            (lambda: os.utime(work / "validator", ns=(1, 1)), "compiled artifact changed"),
            (lambda: (self.repository / product.MODULE_SOURCE).write_bytes(b"d"), None),
        ):
            self.reset()
            self.tools.hooks["production_installer_sign"] = change
            with self.assertRaises(Refusal) as caught:
                self.package()
            if reason:
                self.assertEqual(str(caught.exception), reason)
            self.assertEqual(self.names()[-1], "production_installer_sign")
            git(self.repository, "checkout", "-q", "--", ".")

    def test_closure_change_between_compile_and_package(self):
        actual = product.compile_native_parts

        def stale(*args, **kwargs):
            work, receipts = actual(*args, **kwargs)
            return work, receipts[:-1]

        before = self.fds()
        with patch.object(product, "compile_native_parts", stale):
            self.refused("compiled source closure changed before packaging", self.package)
        self.assertEqual(self.fds(), before)

    def test_budget_expiry_during_packaging(self):
        now = [0.0]
        actual = product._snapshot_leaf
        leaves = []

        def leaf(path, deadline):
            result = actual(path, deadline)
            leaves.append(path)
            # Expire only after the last compiled artifact was rehashed.
            if path.name == self.last:
                now[0] = 100.0
            return result

        def arm():
            work = self.owner / "native_production_parts"
            self.last = list(product._snapshot(work, 1e12)[1])[-1]
            armed.append(None)

        armed = []
        self.last = None
        self.tools.hooks["production_module_architectures"] = arm
        with patch.object(product.time, "monotonic", lambda: now[0]):
            with patch.object(product, "_snapshot_leaf", leaf):
                self.refused(
                    "live source/budget changed during packaging",
                    lambda: self.package(deadline=50.0),
                )

    def test_app_staging_custody(self):
        resources = self.app / "Contents/Resources"
        adapters = resources / (MACOS + "/adapters")
        missing = "fixed app staging parent is missing or linked"
        adapters.rename(adapters.with_name("moved"))
        with self.assertRaises(FileNotFoundError):
            self.package()
        adapters.symlink_to(adapters.with_name("moved"))
        self.reset()
        self.refused(missing, self.package)
        adapters.unlink()
        adapters.with_name("moved").rename(adapters)
        helper = resources / "OwnedRuntimeInstaller"
        for make in (lambda: helper.mkdir(), lambda: helper.symlink_to("absent")):
            self.reset()
            make()
            self.refused("owned installer destination already exists", self.package)
            helper.unlink() if helper.is_symlink() else helper.rmdir()
        native = adapters / "native"
        self.reset()
        native.mkdir()
        self.package()
        for make in (
            lambda: (native / "installed_physical_source.so").write_bytes(b"x"),
            lambda: (native / "installed_physical_source.so").symlink_to("absent"),
        ):
            self.reset()
            native.mkdir()
            make()
            self.refused("native module destination already exists", self.package)
        self.reset()
        put(native, b"file")
        self.refused("native module directory custody changed", self.package)


class PackageCases2(PackageFixture):
    def test_app_ancestor_ownership(self):
        actual = Path.stat

        def foreign(path, **kwargs):
            info = actual(path, **kwargs)
            if path == self.app:
                fields = list(info)
                fields[4] += 1
                return os.stat_result(fields)
            return info

        with patch.object(Path, "stat", foreign):
            self.refused("app staging ancestor custody changed", self.package)

    def test_helper_change_before_the_final_copy(self):
        actual = product._write_exclusive
        changed = []

        def write(path, *args, **kwargs):
            result = actual(path, *args, **kwargs)
            if "OwnedRuntimeInstaller/" in str(path) and not changed:
                changed.append(path)
                os.utime(
                    self.owner
                    / ("production_runtime_package/" + APP + "-Runtime-Installer.app")
                    / "Contents/Info.plist",
                    ns=(1, 1),
                )
            return result

        with patch.object(product, "_write_exclusive", write):
            self.refused("signed helper changed before final copy", self.package)


if __name__ == "__main__":
    unittest.main()
