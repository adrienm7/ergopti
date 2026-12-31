# tools/build/remap-runtime/product/tests/owned_runtime_product_build_compile_native_mutation_test.py
"""Admission, custody and command planning of the owned runtime product build.

Covers: CompileNative.
"""

import os
import shutil
import stat
import time
import unittest
from unittest.mock import patch
from owned_runtime_product_build_mutation_support import Native, Refusal, later, product, put


class CompileNative(Native):
    def compile(self, deadline=None, report=False, **changes):
        arguments = dict(repository=self.repository, owner=self.owner, lua=self.lua)
        arguments.update(changes)
        return product.compile_native_parts(
            str(arguments["repository"]),
            str(arguments["owner"]),
            str(arguments["lua"]),
            later() if deadline is None else deadline,
            daemon_report=report,
        )

    def test_builds_every_phase_inside_the_owner(self):
        for report in (False, True):
            with self.subTest(report=report):
                shutil.rmtree(self.owner)
                self.owner.mkdir(mode=0o700)
                self.tools.calls.clear()
                before = self.fds()
                limit = later()
                work, receipts = self.compile(limit, report)
                self.assertEqual(self.fds(), before)
                self.assertEqual(work, self.owner / "native_production_parts")
                self.assertEqual(stat.S_IMODE(work.stat().st_mode), 0o700)
                selected = product.product_source_paths(daemon_report=report)
                self.assertEqual(
                    [row["path"] for row in receipts],
                    [str(self.repository / p) for p in (product.NATIVE_BACKEND, *selected)],
                )
                roster = ["production_" + name for name, _ in self.planned(work, report)]
                self.assertEqual(
                    self.names(),
                    [
                        "production_hammerspoon_lua_h",
                        "production_hammerspoon_lua_hpp",
                        "production_sdk",
                    ]
                    + roster
                    + [
                        "production_installer_architectures",
                        "production_validator_architectures",
                        "production_module_architectures",
                    ],
                )
                sdk_call = self.tools.calls[2]
                self.assertEqual(
                    sdk_call[1:],
                    (
                        ["/usr/bin/xcrun", "--sdk", "macosx", "--show-sdk-path"],
                        self.owner,
                        self.owner,
                        limit,
                    ),
                )
                for name, argv, cwd, owner, deadline in self.tools.calls[3:]:
                    self.assertEqual((cwd, owner, deadline), (work, self.owner, limit))
                last = self.tools.calls[-1][1]
                self.assertEqual(last, product.architecture_check_command(work / "module.so"))
                module_map = work / "report.modulemap"
                self.assertEqual(module_map.exists(), report)
                if report:
                    self.assertEqual(
                        module_map.read_bytes(), product.report_module_map(self.repository)
                    )

    def planned(self, work, report):
        scratch = self.root / "plan"
        shutil.rmtree(scratch, ignore_errors=True)
        scratch.mkdir()
        return product.compile_commands(
            self.repository,
            scratch,
            self.sdk,
            self.owner / "hammerspoon_native_lua_headers",
            daemon_report=report,
        )

    def test_platform_identity_and_budget(self):
        owner = "native product build requires a non-root Darwin owner"
        for target, name, value in (
            (product.sys, "platform", "linux"),
            (product.os, "getuid", lambda: 0),
            (product.os, "geteuid", lambda: 0),
        ):
            with patch.object(target, name, value):
                self.refused(owner, self.compile)
        budget = "original native budget exhausted"
        for value in (time.monotonic() - 1, "later", None, True):
            self.refused(budget, lambda: product.compile_native_parts("/", "/", "/", value))
        with patch.object(product.time, "monotonic", lambda: 5.0):
            self.refused(budget, lambda: product.compile_native_parts("/", "/", "/", 5))

    def test_owner_custody(self):
        custody = "native owner custody refused"
        link = self.root / "link"
        link.symlink_to(self.owner)
        put(self.root / "file", b"x", 0o700)
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.root)
        for owner in (link, "owner", self.root / "file"):
            self.refused(custody, lambda: self.compile(owner=owner))
        with patch.object(product.os, "getuid", lambda: os.geteuid() + 1):
            self.refused(custody, self.compile)
        self.owner.chmod(0o755)
        self.refused(custody, self.compile)

    def test_backend_pin(self):
        with patch.object(product, "NATIVE_BACKEND_SHA256", "0" * 64):
            before = self.fds()
            self.refused("original native tool owner source differs", self.compile)
            self.assertEqual(self.fds(), before)
        self.assertEqual(self.tools.calls, [])

    def test_sdk_discovery_is_one_closed_path(self):
        closed = "native SDK discovery did not return one closed path"
        for output, error in (
            (str(self.sdk).encode(), b""),
            (str(self.sdk).encode() + b"\n\n", b""),
            (b"a\n" + str(self.sdk).encode() + b"\n", b""),
            (str(self.sdk).encode() + b"\n", b"warning"),
        ):
            self.tools.sdk_output, self.tools.sdk_error = output, error
            shutil.rmtree(self.owner)
            self.owner.mkdir(mode=0o700)
            self.refused(closed, self.compile)

    def test_source_change_before_and_during_a_child(self):
        source = self.repository / product.MODULE_SOURCE

        def drift():
            source.write_bytes(b"drift")

        self.tools.hooks["production_lifecycle_arm64"] = drift
        before = self.fds()
        with self.assertRaises(Refusal):
            self.compile()
        self.assertEqual(self.fds(), before)
        self.assertEqual(self.names()[-1], "production_lifecycle_arm64")

    def reset(self):
        shutil.rmtree(self.owner)
        self.owner.mkdir(mode=0o700)
        self.tools.calls.clear()
        self.tools.hooks.clear()

    def test_every_retained_input_is_rechecked_around_children(self):
        def lua():
            put(self.lua / "lua-5.4.7/src/lua.h.new", b"h")
            os.replace(self.lua / "lua-5.4.7/src/lua.h.new", self.lua / "lua-5.4.7/src/lua.h")

        def headers():
            leaf = self.owner / "hammerspoon_native_lua_headers/lua.h"
            os.utime(leaf, ns=(1, 1))

        for change in (lua, headers):
            for phase in ("production_lifecycle_arm64", "production_sdk"):
                self.reset()
                self.tools.hooks[phase] = change
                with self.subTest(change=change.__name__, phase=phase):
                    if change is headers and phase == "production_sdk":
                        # A change before the header stamp is taken is admitted.
                        continue
                    if change is lua and phase == "production_sdk":
                        self.refused("native compilation input or budget changed", self.compile)
                    else:
                        self.refused("source changed during native child", self.compile)

    def test_module_map_change_is_detected(self):
        def change():
            os.utime(self.owner / "native_production_parts/report.modulemap", ns=(1, 1))

        self.tools.hooks["production_lifecycle_arm64"] = change
        before = self.fds()
        with self.assertRaises(Refusal):
            self.compile(report=True)
        self.assertEqual(self.fds(), before)

    def test_budget_expiry_between_phases(self):
        now = [0.0]

        def expire():
            now[0] = 100.0

        self.tools.hooks["production_sdk"] = expire
        with patch.object(product.time, "monotonic", lambda: now[0]):
            self.refused("native compilation input or budget changed", lambda: self.compile(50.0))
        self.assertEqual(self.names()[-1], "production_sdk")

    def test_final_recheck(self):
        def drift():
            (self.repository / product.MODULE_SOURCE).write_bytes(b"drift")

        self.tools.hooks["production_module_architectures"] = drift
        with self.assertRaises(Refusal):
            self.compile()

    def test_output_custody(self):
        custody = "native product output custody refused"
        for index, damage in enumerate(
            (
                lambda work: os.link(work / "installer", work / "second"),
                lambda work: ((work / "validator").unlink(), (work / "validator").mkdir()),
                lambda work: (
                    (work / "module.so").rename(work / "real"),
                    (work / "module.so").symlink_to(work / "real"),
                ),
            )
        ):
            self.reset()
            work = self.owner / "native_production_parts"
            self.tools.hooks["production_module_universal"] = lambda: damage(work)
            with self.subTest(case=index):
                self.refused(custody, self.compile)

    def test_module_map_descriptor_is_closed_when_stat_refuses(self):
        actual = os.fstat
        maps = []

        def fstat(descriptor):
            if os.readlink("/proc/self/fd/%d" % descriptor).endswith("report.modulemap"):
                maps.append(descriptor)
                if len(maps) == 2:
                    raise OSError("refused")
            return actual(descriptor)

        before = self.fds()
        with patch.object(product.os, "fstat", fstat):
            with self.assertRaises(OSError):
                self.compile(report=True)
        self.assertEqual(self.fds(), before)


if __name__ == "__main__":
    unittest.main()
