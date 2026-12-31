"""The whole hosted receiving with the native compiler boundary faked: success."""

import hashlib
import os
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from receive_core_sdk_mutation_support import (
    CONTROLS,
    RECEIVE,
    SHA,
    UPSTREAM_TREE,
    ReceivingCase,
    World,
    temporary,
)

from mutation_support import APP_SLUG, APP_STEM, CORE_SDK, ROOT

KARABINER = "https://github.com/pqrs-org/Karabiner-Elements.git"
OBSERVER = f"{APP_STEM}-Remap-Core-Observer.xcodeproj"
COMPILE_FIRST, COMPILE_LAST = "xcode-version", "production-negative"


class Success(ReceivingCase):
    def expected_commands(self):
        world = self.world
        tools = {name: str(path) for name, path in world.tools.items()}
        git, xcodebuild, xcrun = tools["git"], tools["xcodebuild"], tools["xcrun"]
        owner, root, pristine = world.owner, world.root, world.owner / "pristine"
        repository = str(world.repository)
        duktape, cli = root / "vendor/duktape-src", root / f"{UPSTREAM_TREE}/bin/cli"
        console = root / UPSTREAM_TREE / "console"
        project = root / f"{UPSTREAM_TREE}/apps/CoreService"
        generate = [tools["xcodegen"], "generate"]

        def archs(path):
            return [xcrun, "lipo", "-archs", str(path)]

        common = [
            xcodebuild,
            "-project",
            OBSERVER,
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

        def git_at(path, *arguments):
            return [git, "-C", str(path), *arguments]

        positive = "Core-NativeObserver-Positive"
        core_binary = (
            f"build/Release/{APP_STEM}-Remap-Core.app/Contents/MacOS/{APP_STEM}-Remap-Core"
        )
        clone = [git, "-c", "http.sslVerify=true", "-c", "transfer.fsckObjects=true", "clone"]
        rows = [
            ("source-head", git_at(repository, "rev-parse", "HEAD"), owner),
            (
                "source-tree",
                git_at(repository, "ls-tree", "-rz", "--full-tree", SHA, "--", CORE_SDK),
                owner,
            ),
            ("acquisition", clone + ["--no-checkout", KARABINER, str(pristine)], owner),
            ("checkout", git_at(pristine, "checkout", "--detach", "upstream-sha"), owner),
            ("submodules", git_at(pristine, "submodule", "update", "--init", "--recursive"), owner),
            ("identity-upstream", git_at(pristine, "rev-parse", "HEAD"), owner),
            (
                "identity-cpm",
                git_at(pristine / "vendor/cpm-cmake-package-lock", "rev-parse", "HEAD"),
                owner,
            ),
            (
                "identity-vhd",
                git_at(
                    pristine / "vendor/Karabiner-DriverKit-VirtualHIDDevice", "rev-parse", "HEAD"
                ),
                owner,
            ),
            ("source-clean", git_at(pristine, "diff", "--exit-code"), owner),
            ("xcode-version", [xcodebuild, "-version"], owner),
            ("xcodegen-version", [tools["xcodegen"], "--version"], owner),
            ("sdk-path", [xcrun, "--sdk", "macosx", "--show-sdk-path"], owner),
            ("version", [sys.executable, str(root / "scripts/update_version.py")], root),
            ("duktape-generate", generate, duktape),
            ("duktape-build", [xcodebuild, "build", "duktape-src"], duktape),
            ("installed-cli-generate", generate, cli),
            ("installed-cli-build", [xcodebuild, "build", "cli"], cli),
            (
                "installed-cli-architectures",
                archs(cli / f"build/Release/{APP_SLUG}_remap_cli"),
                cli,
            ),
            ("console-generate", generate, console),
            ("console-build", [xcodebuild, "build", "console"], console),
            (
                "console-architectures",
                archs(console / "build/Release/C.app/Contents/MacOS/C"),
                console,
            ),
            ("core-observer-generate", generate + ["--spec", "observer-project.yml"], project),
            ("core-positive", common + ["-target", f"{APP_STEM}-Remap-Core"], project),
            ("core-positive-architectures", archs(project / core_binary), project),
            ("observer-positive", common + ["-target", positive], project),
            (
                "observer-positive-architectures",
                archs(project / "build/Release" / positive),
                project,
            ),
            (
                "production-negative",
                common + ["-target", "Core-NativeObserver-Production-Negative"],
                project,
            ),
            ("native-controls", [str(project / "build/Release" / positive)], project),
        ]
        # 300 s for the whole receiving, 70 s for the controls, from a clock at 1000.
        return [
            (name, command, cwd, 1070.0 if name == "native-controls" else 1300.0)
            for name, command, cwd in rows
        ]

    def test_every_step_runs_once_in_order_and_the_application_is_never_executed(self):
        self.received()
        self.assertEqual(self.world.commands, self.expected_commands())
        for _, command, _, _ in self.world.commands:
            self.assertNotIn(".app/", command[0])

    def test_owner_handlers_pins_and_image_are_set_up_before_compiling(self):
        attempt = self.received()
        self.assertIsNotNone(attempt.backend)
        self.assertEqual(attempt.backend.UPSTREAM, "upstream-sha")
        self.assertEqual(
            self.world.events[:3],
            [("handlers",), ("owner", self.world.owner), ("phase", "source-head")],
        )
        observed = {name: f"identity-{name}-oid" for name in ("upstream", "cpm", "vhd")}
        self.assertEqual(self.events("pins"), [("pins", observed)])
        owner = self.world.owner
        self.assertEqual(
            self.events("prepare"),
            [("prepare", (self.world.repository, owner / "pristine", owner))],
        )

    def test_the_two_receipts_name_what_was_received(self):
        attempt = self.received()
        owner = self.world.owner
        source = RECEIVE.source
        self.assertEqual(
            self.events("receipt"),
            [
                (
                    "receipt",
                    owner / "SOURCE.json",
                    {
                        "version": 1,
                        "source_sha": SHA,
                        "run_id": "123",
                        "run_attempt": "2",
                        "actual_staged_inventory": ("inventory",),
                        "operational_source_module_sha256": RECEIVE.SOURCE_SHA,
                        "build_source_sha256": source.BUILD_SHA,
                        "source_factory_sha256": source.FACTORY_SHA,
                        "shipping_qualified": False,
                    },
                )
            ],
        )
        products = tuple(
            (name, str(path), hashlib.sha256(b"data " + path.name.encode()).hexdigest())
            for name, path in self.products()
        )
        self.assertEqual(attempt.products, products)
        self.assertEqual(
            attempt.receipt,
            {
                "version": 1,
                "source_sha": SHA,
                "run_id": "123",
                "run_attempt": "2",
                "scope": "complete_cli_and_console_and_core_sdk_and_observer_mechanics_only",
                "arch": "arm64",
                "direct_statuses": tuple(
                    (name, 65 if name == "production-negative" else 0) for name in self.names()
                ),
                "controls": tuple(CONTROLS),
                "products": products,
                "image_terminal": False,
                "customer_exit73_resolved": False,
            },
        )

    def products(self):
        root = self.world.root
        project = root / f"{UPSTREAM_TREE}/apps/CoreService/build/Release"
        return (
            ("installed-cli", root / f"{UPSTREAM_TREE}/bin/cli/build/Release/{APP_SLUG}_remap_cli"),
            ("console", root / UPSTREAM_TREE / "console/build/Release/C.app/Contents/MacOS/C"),
            (
                "core-positive",
                project / f"{APP_STEM}-Remap-Core.app/Contents/MacOS/{APP_STEM}-Remap-Core",
            ),
            ("observer-positive", project / "Core-NativeObserver-Positive"),
        )

    def test_every_built_product_is_held_and_its_plist_judged(self):
        self.received()
        root = self.world.root
        taken = [event[1] for event in self.events("snapshot")]
        products = [path.relative_to(root).as_posix() for _, path in self.products()]
        console = f"{UPSTREAM_TREE}/console/"
        self.assertEqual(
            taken,
            [
                "vendor/duktape-src/build/Release/libduktape.a",
                f"{UPSTREAM_TREE}/bin/cli/{APP_SLUG}_remap_cli.xcodeproj/project.pbxproj",
                products[0],
                console + "C.xcodeproj/project.pbxproj",
                products[1],
                console + "build/Release/C.app/Contents/Info.plist",
                f"{UPSTREAM_TREE}/apps/CoreService/{OBSERVER}/project.pbxproj",
                products[2],
                products[3],
            ],
        )
        self.assertEqual(
            self.events("plist"),
            [
                (
                    "plist",
                    b"data Info.plist",
                    "console",
                    {"repository": self.world.repository, "deadline": 1300.0},
                )
            ],
        )
        last = []
        for event in reversed(self.world.events):
            if event == ("image",):
                break
            if event[0] == "current":
                last.insert(0, event[1])
        self.assertEqual(last, [root / path for path in taken])

    def test_inputs_are_rechecked_around_every_compiler_step(self):
        self.received()
        gaps = [0]
        for event in self.world.events:
            if event[0] == "phase":
                gaps.append(0)
            elif event == ("image",):
                gaps[-1] += 1
        names = self.names()
        first, last = names.index(COMPILE_FIRST), names.index(COMPILE_LAST)
        # One check before the first compiler step, two between two steps (after
        # one, before the next), two around the native controls and one after.
        expected = [0] * first + [1] + [2] * (last - first) + [2, 1]
        self.assertEqual(gaps, expected)

    def test_intel_hosts_and_tool_links_are_received(self):
        links = temporary(self)
        which = {}
        for name, path in self.world.tools.items():
            (links / name).symlink_to(path)
            which[name] = str(links / name)
        real = dict(self.world.tools)
        self.world.tools["xcodegen"] = links / "xcodegen"
        attempt = self.received(machine="x86_64", which=which)
        self.assertEqual(attempt.receipt["arch"], "x86_64")
        used = {command[0] for _, command, _, _ in self.world.commands}
        for name in ("git", "xcodebuild", "xcrun", "xcodegen"):
            self.assertIn(str(real[name]), used)
            self.assertNotIn(str(links / name), used)

    def test_longest_hosted_identities_are_accepted(self):
        attempt = self.received(
            environment={"GITHUB_RUN_ID": "1" * 20, "GITHUB_RUN_ATTEMPT": "9" * 6}
        )
        self.assertEqual(attempt.receipt["run_id"], "1" * 20)

    def test_compiler_notes_and_streams_of_the_negative_control(self):
        refusal = (
            "a.cpp: error: 'arm_issuer_monitor' is a private member\n"
            "a.cpp: error: no matching constructor for initialization of 'issuer_exit'\n"
            "a.cpp: note: declared private here\n"
        )
        for out, err in ((refusal, ""), ("", refusal)):
            self.world = World(self)
            self.world.answers["production-negative"] = (1, out, err)
            self.received()


class Ownership(unittest.TestCase):
    def test_a_new_attempt_has_no_phase_owner(self):
        owner = temporary(self)
        guardian = owner / "guardian.py"
        guardian.write_text("g")
        owner_input = (guardian, guardian.lstat(), b"g")
        attempt = RECEIVE.Attempt(None, owner, owner_input)
        with self.assertRaisesRegex(RuntimeError, "^Actual original phase owner missing$"):
            attempt.phase("a", ["cmd"], owner, RECEIVE.time.monotonic() + 30)

    def test_a_guardian_with_the_same_bytes_but_touched_is_refused(self):
        owner = temporary(self)
        guardian = owner / "guardian.py"
        guardian.write_text("g")
        attempt = RECEIVE.Attempt(None, owner, (guardian, guardian.lstat(), b"g"))
        os.utime(guardian, ns=(1, 1))
        with self.assertRaisesRegex(RuntimeError, "^Original guardian input changed$"):
            attempt.current_owner()


class LoadedOwners(unittest.TestCase):
    def registered(self, module, path):
        self.assertTrue(module.__name__)
        self.assertIs(sys.modules[module.__name__], module)
        self.assertEqual(module.__file__, str(path))

    def test_both_authenticated_owners_are_registered_under_their_own_file(self):
        source_path = Path(RECEIVE.__file__).with_name("operational_core_source.py")
        with mock.patch.dict(sys.modules):
            spec = RECEIVE.importlib.util.spec_from_file_location("fresh_receive", RECEIVE.__file__)
            fresh = RECEIVE.importlib.util.module_from_spec(spec)
            spec.loader.exec_module(fresh)
            self.registered(fresh.source, source_path)
            module, (path, _, _) = fresh._load_owner(ROOT)
            self.registered(module, path)

    def test_a_missing_guardian_is_refused(self):
        with self.assertRaises(FileNotFoundError):
            RECEIVE._load_owner(temporary(self))


if __name__ == "__main__":
    unittest.main()
