"""Core SDK receiving logic on any host: the native compiler boundary is faked. Part: flow."""

import hashlib
import os
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from receive_core_sdk_mutation_support import (
    CONTROLS,
    RECEIVE,
    SDK_NAMES,
    SHA,
    UPSTREAM_TREE,
    World,
)

from mutation_support import APP_SLUG, APP_STEM, CORE_SDK


class Receive(unittest.TestCase):
    def refused(self, world, **options):
        attempt = world.run(**options)
        self.assertEqual((attempt.failure, attempt.receipt), ("RuntimeError", None))

    def received(self):
        world = World(self)
        return world, world.run()

    def test_complete_receiving_runs_every_phase_in_order(self):
        world, attempt = self.received()
        self.assertIsNone(attempt.failure)
        names = [command[0] for command in world.commands]
        self.assertEqual(
            names,
            [
                "source-head",
                "source-tree",
                "acquisition",
                "checkout",
                "submodules",
                "identity-upstream",
                "identity-cpm",
                "identity-vhd",
                "source-clean",
                "xcode-version",
                "xcodegen-version",
                "sdk-path",
                "version",
                "duktape-generate",
                "duktape-build",
                "installed-cli-generate",
                "installed-cli-build",
                "installed-cli-architectures",
                "console-generate",
                "console-build",
                "console-architectures",
                "core-observer-generate",
                "core-positive",
                "core-positive-architectures",
                "observer-positive",
                "observer-positive-architectures",
                "production-negative",
                "native-controls",
            ],
        )

    def test_acquisition_commands(self):
        world, _ = self.received()
        commands = {command[0]: command[1] for command in world.commands}
        git = str(world.tools["git"])
        repo, pristine = str(world.repository), world.owner / "pristine"
        self.assertEqual(commands["source-head"], [git, "-C", repo, "rev-parse", "HEAD"])
        self.assertEqual(
            commands["source-tree"],
            [git, "-C", repo, "ls-tree", "-rz", "--full-tree", SHA, "--", CORE_SDK],
        )
        self.assertEqual(
            commands["acquisition"],
            [
                git,
                "-c",
                "http.sslVerify=true",
                "-c",
                "transfer.fsckObjects=true",
                "clone",
                "--no-checkout",
                "https://github.com/pqrs-org/Karabiner-Elements.git",
                str(pristine),
            ],
        )
        self.assertEqual(
            commands["checkout"], [git, "-C", str(pristine), "checkout", "--detach", "upstream-sha"]
        )
        self.assertEqual(
            commands["submodules"],
            [git, "-C", str(pristine), "submodule", "update", "--init", "--recursive"],
        )
        for name, relative in (
            ("upstream", ""),
            ("cpm", "vendor/cpm-cmake-package-lock"),
            ("vhd", "vendor/Karabiner-DriverKit-VirtualHIDDevice"),
        ):
            self.assertEqual(
                commands["identity-" + name],
                [git, "-C", str(pristine / relative), "rev-parse", "HEAD"],
            )
        self.assertEqual(
            commands["source-clean"], [git, "-C", str(pristine), "diff", "--exit-code"]
        )
        self.assertIn(
            ("pins", {n: f"identity-{n}-oid" for n in ("upstream", "cpm", "vhd")}), world.events
        )
        self.assertIn(("owner", world.owner), world.events)

    def test_compiler_and_tool_commands(self):
        world, _ = self.received()
        commands = {command[0]: command[1] for command in world.commands}
        tools, root = {k: str(v) for k, v in world.tools.items()}, world.root
        self.assertEqual(commands["xcode-version"], [tools["xcodebuild"], "-version"])
        self.assertEqual(commands["xcodegen-version"], [tools["xcodegen"], "--version"])
        self.assertEqual(
            commands["sdk-path"], [tools["xcrun"], "--sdk", "macosx", "--show-sdk-path"]
        )
        self.assertEqual(
            commands["version"], [sys.executable, str(root / "scripts/update_version.py")]
        )
        for name in ("duktape-generate", "installed-cli-generate", "console-generate"):
            self.assertEqual(commands[name], [tools["xcodegen"], "generate"])
        cli = root / f"{UPSTREAM_TREE}/bin/cli/build/Release/{APP_SLUG}_remap_cli"
        console = root / f"{UPSTREAM_TREE}/console/build/Release/C.app/Contents/MacOS/C"
        lipo = [tools["xcrun"], "lipo", "-archs"]
        self.assertEqual(commands["installed-cli-architectures"], lipo + [str(cli)])
        self.assertEqual(commands["console-architectures"], lipo + [str(console)])
        project = root / f"{UPSTREAM_TREE}/apps/CoreService"
        self.assertEqual(
            commands["core-observer-generate"],
            [tools["xcodegen"], "generate", "--spec", "observer-project.yml"],
        )
        common = [
            tools["xcodebuild"],
            "-project",
            f"{APP_STEM}-Remap-Core-Observer.xcodeproj",
            "-configuration",
            "Release",
            "-jobs",
            "3",
            "SYMROOT=" + str(project / "build"),
            "ARCHS=arm64 x86_64",
            "ONLY_ACTIVE_ARCH=NO",
            "CODE_SIGNING_ALLOWED=NO",
            "CODE_SIGNING_REQUIRED=NO",
            "GCC_GENERATE_DEBUGGING_SYMBOLS=NO",
            "SWIFT_ENABLE_EXPLICIT_MODULES=NO",
            "LD_RUNPATH_SEARCH_PATHS=",
            "ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO",
        ]
        self.assertEqual(commands["core-positive"], common + ["-target", f"{APP_STEM}-Remap-Core"])
        self.assertEqual(
            commands["observer-positive"], common + ["-target", "Core-NativeObserver-Positive"]
        )
        self.assertEqual(
            commands["production-negative"],
            common + ["-target", "Core-NativeObserver-Production-Negative"],
        )
        positive = project / "build/Release/Core-NativeObserver-Positive"
        core = (
            project
            / f"build/Release/{APP_STEM}-Remap-Core.app/Contents/MacOS/{APP_STEM}-Remap-Core"
        )
        self.assertEqual(commands["core-positive-architectures"], lipo + [str(core)])
        self.assertEqual(commands["native-controls"], [str(positive)])

    def built(self, root):
        cli = root / f"{UPSTREAM_TREE}/bin/cli/build/Release/{APP_SLUG}_remap_cli"
        console = root / f"{UPSTREAM_TREE}/console/build/Release/C.app/Contents/MacOS/C"
        project = root / f"{UPSTREAM_TREE}/apps/CoreService"
        positive = project / "build/Release/Core-NativeObserver-Positive"
        core = (
            project
            / f"build/Release/{APP_STEM}-Remap-Core.app/Contents/MacOS/{APP_STEM}-Remap-Core"
        )
        return cli, console, core, positive

    def test_deadlines_snapshots_and_plist(self):
        world, _ = self.received()
        root = world.root
        _, _, core, positive = self.built(root)
        deadlines = {command[0]: command[3] for command in world.commands}
        self.assertEqual(deadlines.pop("native-controls"), 1070.0)
        self.assertEqual(set(deadlines.values()), {1300.0})
        self.assertEqual(
            [e[1] for e in world.events if e[0] == "snapshot"],
            [
                "vendor/duktape-src/build/Release/libduktape.a",
                f"{UPSTREAM_TREE}/bin/cli/{APP_SLUG}_remap_cli.xcodeproj/project.pbxproj",
                f"{UPSTREAM_TREE}/bin/cli/build/Release/{APP_SLUG}_remap_cli",
                f"{UPSTREAM_TREE}/console/C.xcodeproj/project.pbxproj",
                f"{UPSTREAM_TREE}/console/build/Release/C.app/Contents/MacOS/C",
                f"{UPSTREAM_TREE}/console/build/Release/C.app/Contents/Info.plist",
                f"{UPSTREAM_TREE}/apps/CoreService/{APP_STEM}-Remap-Core-Observer.xcodeproj/project.pbxproj",
                str(core.relative_to(root)),
                str(positive.relative_to(root)),
            ],
        )
        plist = next(e for e in world.events if e[0] == "plist")
        self.assertEqual(plist[1:3], (b"data Info.plist", "console"))
        self.assertEqual(plist[3], {"repository": world.repository, "deadline": 1300.0})

    def test_products_and_receipts(self):
        world, attempt = self.received()
        pristine = world.owner / "pristine"
        cli, console, core, positive = self.built(world.root)
        digest = lambda name: hashlib.sha256(b"data " + name.encode()).hexdigest()
        products = (
            ("installed-cli", str(cli), digest(f"{APP_SLUG}_remap_cli")),
            ("console", str(console), digest("C")),
            ("core-positive", str(core), digest(f"{APP_STEM}-Remap-Core")),
            ("observer-positive", str(positive), digest("Core-NativeObserver-Positive")),
        )
        self.assertEqual(attempt.products, products)
        source_receipt = next(e for e in world.events if e[0] == "receipt")
        self.assertEqual(source_receipt[1], world.owner / "SOURCE.json")
        self.assertEqual(
            source_receipt[2],
            {
                "version": 1,
                "source_sha": SHA,
                "run_id": "123",
                "run_attempt": "2",
                "actual_staged_inventory": ("inventory",),
                "operational_source_module_sha256": RECEIVE.SOURCE_SHA,
                "build_source_sha256": RECEIVE.source.BUILD_SHA,
                "source_factory_sha256": RECEIVE.source.FACTORY_SHA,
                "shipping_qualified": False,
            },
        )
        self.assertEqual(
            attempt.receipt,
            {
                "version": 1,
                "source_sha": SHA,
                "run_id": "123",
                "run_attempt": "2",
                "scope": "complete_cli_and_console_and_core_sdk_and_observer_mechanics_only",
                "arch": "arm64",
                "direct_statuses": tuple(attempt.statuses),
                "controls": tuple(CONTROLS),
                "products": products,
                "image_terminal": False,
                "customer_exit73_resolved": False,
            },
        )
        self.assertEqual(
            [e[1] for e in world.events if e[0] == "prepare"],
            [(world.repository, pristine, world.owner)],
        )
        # Every held product is rechecked around later phases.
        self.assertIn(("current", core), world.events)

    def test_intel_hosts_and_longest_run_numbers_are_accepted(self):
        attempt = World(self).run(
            machine="x86_64",
            environment={"GITHUB_RUN_ID": "1" * 20, "GITHUB_RUN_ATTEMPT": "1" * 6},
        )
        self.assertEqual(attempt.receipt["arch"], "x86_64")

    def test_hosted_identity_gate_raises_before_any_work(self):
        for options in (
            {"system": "Linux"},
            {"machine": "riscv64"},
            {"environment": {"GITHUB_EVENT_NAME": "push"}},
            {"environment": {"ERGOPTI_RELEASE_MODE": "true"}},
            {"environment": {"GITHUB_SHA": "A" * 40}},
            {"environment": {"GITHUB_SHA": "a" * 41}},
            {"environment": {"ERGOPTI_CORE_SDK_ARCH": "x86_64"}},
            {"environment": {"GITHUB_RUN_ID": "0"}},
            {"environment": {"GITHUB_RUN_ID": "1" * 21}},
            {"environment": {"GITHUB_RUN_ATTEMPT": "0"}},
            {"environment": {"GITHUB_RUN_ATTEMPT": "1" * 7}},
        ):
            world = World(self)
            with self.subTest(options=options), self.assertRaises(RuntimeError):
                world.run(**options)
            self.assertEqual(world.commands, [])

    def test_owner_and_git(self):
        world = World(self)
        (world.owner / "left").write_text("x")
        self.refused(world)
        self.assertEqual(world.commands, [])
        self.refused(World(self), which={"git": None})
        for name, answer in (
            ("source-head", (1, SHA + "\n", "")),
            ("source-head", (0, "b" * 40 + "\n", "")),
            ("source-tree", None),
        ):
            world = World(self)
            world.answers[name] = answer or (1, world.tree, "")
            self.refused(world)

    def test_committed_source_tree(self):
        def tree(change):
            world = World(self)
            change(world)
            self.refused(world)
            self.assertNotIn("acquisition", [c[0] for c in world.commands])

        first = SDK_NAMES[0]
        relative = f"{CORE_SDK}/" + first
        tree(lambda w: setattr(w, "tree", w.tree + w.entry(first)))
        tree(lambda w: setattr(w, "tree", w.tree.replace(w.entry(first), w.entry(first, "100755"))))
        tree(
            lambda w: setattr(
                w, "tree", w.tree.replace(w.entry(first), w.entry(first, kind="tree"))
            )
        )
        tree(lambda w: setattr(w, "tree", w.tree.replace(w.entry(first), "")))
        tree(lambda w: setattr(w, "rows", []))
        tree(lambda w: (w.repository / relative).write_text("changed"))

        def link(world):
            path = world.repository / relative
            path.rename(path.with_suffix(".moved"))
            path.symlink_to(path.with_suffix(".moved"))

        tree(link)

    def test_pristine_acquisition(self):
        for create in (
            lambda p: p.mkdir(),
            lambda p: p.symlink_to("/nowhere"),
        ):
            world = World(self)
            real = world.phase

            def phase(attempt, name, *rest, create=create, real=real, world=world):
                if name == "source-tree":
                    create(world.owner / "pristine")
                return real(attempt, name, *rest)

            world.phase = phase
            self.refused(world)
            self.assertNotIn("acquisition", [c[0] for c in world.commands])
        for name in ("acquisition", "checkout", "submodules", "identity-cpm", "source-clean"):
            world = World(self)
            world.answers[name] = (1, "", "")
            self.refused(world)
            self.assertEqual(world.commands[-1][0], name)

    def test_toolchain(self):
        for name in ("xcodebuild", "xcrun"):
            self.refused(World(self), which={name: None})
        for name in ("git", "xcodebuild", "xcodegen"):
            world = World(self)
            real = world.phase

            def phase(attempt, label, *rest, name=name, real=real, world=world):
                if label == "duktape-build":
                    os.utime(world.tools[name], ns=(1, 1))
                return real(attempt, label, *rest)

            world.phase = phase
            self.refused(world)
            self.assertEqual(world.commands[-1][0], "duktape-build")

    def test_compile_failures_stop(self):
        for name in (
            "version",
            "duktape-build",
            "installed-cli-build",
            "console-build",
            "core-positive",
        ):
            world = World(self)
            world.answers[name] = (1, "", "")
            self.refused(world)
            self.assertEqual(world.commands[-1][0], name)

    def test_every_product_must_be_universal(self):
        for name in (
            "installed-cli-architectures",
            "console-architectures",
            "core-positive-architectures",
            "observer-positive-architectures",
        ):
            for output in ("arm64\n", "arm64 x86_64 arm64\n", "arm64 ppc\n"):
                world = World(self)
                world.answers[name] = (0, output, "")
                with self.subTest(name=name, output=output):
                    self.refused(world)
                    self.assertEqual(world.commands[-1][0], name)

    def test_console_supplier_is_unique(self):
        for targets in ([], [("console", "a", "b")] * 2):
            world = World(self)
            build = world.build

            def patched(build=build, targets=targets):
                result = build()
                result.TARGETS = targets
                return result

            world.build = patched
            self.refused(world)

    def test_production_negative_must_fail_on_private_access_only(self):
        private = "error: 'arm_issuer_monitor' is a private member\n"
        for answer in (
            (0, private, ""),
            (65, private + "fatal error: x\n", ""),
            (65, private + "file not found\n", ""),
            (65, private + "Undefined symbols\n", ""),
            (65, "nothing\n", ""),
            (65, "note: 'issuer_exit' private\n", ""),
            (65, private + "error: unrelated\n", ""),
            (65, private, "error: unrelated\n"),
        ):
            world = World(self)
            world.answers["production-negative"] = answer
            with self.subTest(answer=answer):
                self.refused(world)
        world = World(self)
        world.answers["production-negative"] = (
            1,
            "",
            private + "error: no matching constructor for initialization of 'issuer_exit'\n",
        )
        self.assertIsNotNone(world.run().receipt)

    def test_native_controls(self):
        good = "".join(f"CONTROL {c} PASS\n" for c in CONTROLS)
        lines = good.splitlines(True)
        for answer in (
            (1, good, ""),
            (0, good, "warning"),
            (0, "".join(lines[:-1]), ""),
            (0, "".join(lines[::-1]), ""),
            (0, good + lines[0], ""),
        ):
            world = World(self)
            world.answers["native-controls"] = answer
            self.refused(world)
            self.assertEqual([e for e in world.events if e[0] == "receipt"], [])

    def test_a_guardian_changed_between_phases_stops_the_run(self):
        world = World(self)
        real = world.phase

        def phase(attempt, name, *rest):
            if name == "version":
                (world.repository / "guardian.py").write_text("h")
            return real(attempt, name, *rest)

        world.phase = phase
        self.refused(world)
        self.assertEqual(world.commands[-1][0], "version")

    def test_refused_settlement_withdraws_the_receipt(self):
        attempt = World(self).run(refuse_settle=True)
        self.assertIsNone(attempt.receipt)


if __name__ == "__main__":
    unittest.main()
