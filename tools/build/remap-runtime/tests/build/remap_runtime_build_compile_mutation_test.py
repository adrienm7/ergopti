# tools/build/remap-runtime/tests/build/remap_runtime_build_compile_mutation_test.py
"""One owned compilation: its modes, its commands and its closed receipt.

Covers: Modes, Receipt, Tampering.
"""

import json
import os
import unittest
from pathlib import Path
from unittest.mock import patch

from remap_runtime_build_compile_mutation_support import BUILD, LABELS, CompileCase
from remap_runtime_build_owned_mutation_support import put, sha

ASSET_FLAG = "ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO"


class Modes(CompileCase):
    def refused_before_any_work(self, code, message, **options):
        self.refused(code, lambda: self.compile(**options), message)
        self.assertEqual(self.events, [])

    def test_only_the_two_named_deadlines_are_admitted(self):
        for seconds in (299, 301, 3599, 300.0, True):
            self.refused_before_any_work(
                "invalid_budget",
                "Owned compilation requires the 300 s calibration or the hosted runner deadline",
                seconds=seconds,
            )

    def test_the_owner_is_fresh_and_private(self):
        put(self.owner / "earlier", b"x", 0o600)
        self.refused_before_any_work(
            "unsafe_path", "Actual owned build requires a fresh empty owner"
        )
        (self.owner / "earlier").unlink()
        self.owner.chmod(0o755)
        self.refused("owner_mode", self.compile)

    def test_a_distribution_needs_the_live_signing_path(self):
        for options in (
            {"distribution": "yes"},
            {"distribution": True},
            {"distribution": True, "prepare": True},
            {"distribution": True, "signing": ("i", "k", "l")},
        ):
            with self.subTest(options=options):
                self.setUp()
                self.refused_before_any_work(
                    "invalid_budget",
                    "Distribution requires the fixed live signing path",
                    **options,
                )

    def test_packaging_needs_its_exclusive_live_signing_mode(self):
        for options in (
            {"production": "lua"},
            {"production": "lua", "prepare": True},
            {"production": "lua", "signing": ("i", "k", "l")},
            {
                "production": "lua",
                "prepare": True,
                "signing": ("i", "k", "l"),
                "distribution": True,
            },
        ):
            with self.subTest(options=options):
                self.setUp()
                self.refused_before_any_work(
                    "invalid_budget",
                    "Production packaging requires its exclusive live signing mode",
                    **options,
                )

    def test_the_installed_sdk_needs_the_packaging_path(self):
        for installed in (True, 1, None):
            with self.subTest(installed=installed):
                self.setUp()
                self.refused_before_any_work(
                    "invalid_budget",
                    "Installed SDK source requires the exclusive live signed production path",
                    installed_sdk=installed,
                )

    def test_only_darwin_with_every_tool_compiles(self):
        with patch.object(BUILD.sys, "platform", "linux"):
            self.refused_before_any_work(
                "tool_unavailable", "Actual owned compilation requires the Darwin SDK"
            )
        for name in ("git", "xcodebuild", "xcrun"):
            with self.subTest(name=name):
                self.setUp()
                self.missing = name
                self.refused_before_any_work(
                    "tool_unavailable", "An actual fixed native tool is unavailable"
                )


class Receipt(CompileCase):
    def test_the_receipt_describes_this_compilation_and_claims_nothing_more(self):
        record = self.compile()
        self.assertEqual(json.loads(self.receipt.read_text()), record)
        pending = self.owner / ".owned-native-build-result.pending.json"
        self.assertEqual(pending.read_bytes(), self.receipt.read_bytes())
        expected = {
            "schema": 3,
            "source_profile": "owned_vhd_broker_source_v2",
            "source_factory_sha256": BUILD.SOURCE_FACTORY_SHA256,
            "status": "passed",
            "qualification": "unsigned_actual_owned_four_target_compilation",
            "budget_seconds": 300,
            "pins": self.projection.pins,
            "source_inventory_entries": 7,
            "owned_replacements": 3,
            "staged_files": 4,
            "staged_links": 2,
            "generated_inputs": [
                {"path": "generated-%02d" % n, "sha256": sha(b"version\n"), "bytes": 8}
                for n in range(12)
            ],
            "native_capture_executed": False,
            "installation_executed": False,
            "signing_executed": False,
            "auth_executed": False,
        }
        self.assertEqual(
            {key: value for key, value in record.items() if key not in ("products", "phases")},
            expected,
        )
        self.assertEqual([row["target"] for row in record["products"]], list(LABELS))
        for row in record["products"]:
            data = ("product " + row["target"]).encode()
            self.assertEqual((row["sha256"], row["bytes"]), (sha(data), len(data)))

    def test_the_phases_follow_the_reviewed_order_and_commands(self):
        record = self.compile(3600)
        self.assertEqual(record["budget_seconds"], 3600)
        native = [
            label + "_" + step
            for label in LABELS
            for step in ("generate", "build", "architectures")
        ]
        self.assertEqual(
            [row["phase"] for row in record["phases"]],
            ["xcode_version", "xcodegen_acquisition", "xcodegen_version", "sdk_path", "version"]
            + native,
        )
        tools = {name: str(path) for name, path in self.tools.items()}
        self.assertEqual(
            self.commands["xcode_version"],
            ([tools["xcodebuild"], "-version"], self.owner),
        )
        self.assertEqual(
            self.commands["xcodegen_version"],
            ([tools["xcodegen"], "--version"], self.owner),
        )
        self.assertEqual(
            self.commands["sdk_path"], ([tools["xcrun"], "--show-sdk-path"], self.owner)
        )
        script = str(self.stage / "scripts" / "update_version.py")
        self.assertEqual(self.commands["version"], ([BUILD.sys.executable, script], self.stage))
        for label, recipe, relative in BUILD.TARGETS:
            project = self.stage / recipe
            self.assertEqual(
                self.commands[label + "_generate"], ([tools["xcodegen"], "generate"], project)
            )
            build, cwd = self.commands[label + "_build"]
            flags = [ASSET_FLAG] if label == "core" else []
            self.assertEqual(build, BUILD.build_command(tools["xcodebuild"], project) + flags)
            self.assertEqual(cwd, project)
            lipo, cwd = self.commands[label + "_architectures"]
            self.assertEqual(lipo, [tools["xcrun"], "lipo", "-archs", str(project / relative)])
        self.assertEqual([label for label, _, _ in self.plists], ["core", "console"])
        for label, data, options in self.plists:
            self.assertEqual((data, options["repository"]), (label.encode(), self.repository))

    def test_a_given_upstream_is_used_instead_of_an_acquisition(self):
        upstream = self.base / "upstream"
        self.compile(upstream=str(upstream))
        self.assertNotIn("pristine", self.events)
        prepared = next(c for c in self.factory.calls if c[0] == "prepare_owned_source")
        self.assertEqual(prepared[1:3], (self.repository, upstream))
        self.setUp()
        self.compile()
        prepared = next(c for c in self.factory.calls if c[0] == "prepare_owned_source")
        self.assertEqual(prepared[2], self.owner / "pristine")

    def test_the_sources_are_checked_under_the_single_deadline(self):
        self.compile()
        self.near(self.deadline, 300)
        self.assertEqual(
            self.factory.names()[:3],
            ["capture_dependencies", "capture_vhd_dependencies", "prepare_owned_source"],
        )
        self.assertEqual(self.factory.calls[0][1], self.repository)


class Tampering(CompileCase):
    def unfinished(self, code, message=None):
        self.refused(code, self.compile, message)
        self.assertFalse(self.receipt.exists())

    def test_a_product_that_predates_its_build_is_refused(self):
        self.hooks["version"] = lambda: put(self.product("core"), b"old", 0o755)
        self.unfinished("product_identity", "A native product predates this actual build")
        self.setUp()

        def dangling():
            self.product("cli").parent.mkdir(parents=True)
            self.product("cli").symlink_to("nowhere")

        self.hooks["version"] = dangling
        self.unfinished("product_identity", "A native product predates this actual build")

    def test_the_project_name_is_closed(self):
        for recipe in ("", "name: a\nname: b\n", "name: ../out\n", "name: a b\n"):
            with self.subTest(recipe=recipe):
                self.setUp()
                self.project_recipe = lambda label: recipe
                if "/" in recipe:
                    self.hooks["duktape_generate"] = lambda: None
                    with patch.object(self, "act", self.quiet_act):
                        self.unfinished(
                            "source_identity", "The actual verified project name is not closed"
                        )
                else:
                    self.unfinished(
                        "source_identity", "The actual verified project name is not closed"
                    )

    def quiet_act(self, name, command, cwd):
        self.events.append(name)

    def test_a_tool_changed_during_the_compilation_is_refused(self):
        for name in ("xcodebuild", "xcrun", "xcodegen"):
            with self.subTest(name=name):
                self.setUp()
                tool = self.tools[name]
                self.hooks["cli_build"] = lambda: tool.write_bytes(b"other tool")
                self.unfinished(
                    "source_identity", "Native tool image changed across actual compilation"
                )
                self.assertIn("native tool changed: " + str(tool), self.screen)

    def test_a_tool_redirected_during_the_compilation_is_refused(self):
        tool = self.tools["xcrun"]

        def redirect():
            copy = self.base / "copy"
            os.replace(tool, copy)
            tool.symlink_to(copy)

        self.hooks["cli_build"] = redirect
        self.unfinished("source_identity")

    def test_an_earlier_product_changed_by_a_later_phase_is_refused(self):
        for name, victim in (
            ("cli_build", "duktape"),
            ("console_architectures", "core"),
        ):
            with self.subTest(name=name):
                self.setUp()
                self.hooks[name] = lambda: self.product(victim).write_bytes(b"other")
                self.unfinished("source_identity")

    def test_a_plist_changed_while_validated_stops_the_compilation(self):
        for label in ("core", "console"):
            with self.subTest(label=label):
                self.setUp()
                path = self.product(label).parents[1] / "Info.plist"
                self.hooks["plist_" + label] = lambda: path.write_bytes(b"other")
                self.unfinished("source_identity")

    def test_a_source_changed_by_the_compiler_is_refused(self):
        self.hooks["cli_build"] = lambda: (self.stage / "generated-00").write_bytes(b"new")
        self.unfinished("source_identity", "Retained source changed")

    def test_an_architecture_answer_that_is_not_two_slices_is_refused(self):
        self.lipo["console"] = b"arm64\n"
        self.unfinished("product_architecture")

    def test_a_product_changed_while_the_record_is_validated_leaves_no_receipt(self):
        self.hooks["validate"] = lambda: self.product("core").write_bytes(b"other")
        self.unfinished("source_identity")

    def test_a_source_changed_while_the_record_is_validated_leaves_no_receipt(self):
        self.hooks["validate"] = lambda: (self.stage / "generated-01").write_bytes(b"new")
        self.unfinished("source_identity")
        self.assertTrue((self.owner / ".owned-native-build-result.pending.json").exists())

    def after_pending(self, change):
        real = BUILD.BASE.write_json

        def write(path, value):
            real(path, value)
            change()

        return patch.object(BUILD.BASE, "write_json", write)

    def test_a_product_or_source_changed_after_the_pending_receipt_is_not_published(self):
        for change in (
            lambda: self.product("cli").write_bytes(b"other"),
            lambda: (self.stage / "generated-02").write_bytes(b"new"),
        ):
            self.setUp()
            with self.after_pending(change):
                self.unfinished("source_identity")

    def test_a_change_at_the_final_write_is_still_refused(self):
        real = BUILD._WRITE_EXCLUSIVE
        for victim in ("product", "source"):
            with self.subTest(victim=victim):
                self.setUp()
                path = self.product("cli") if victim == "product" else None

                def write(target, data):
                    real(target, data)
                    if Path(target) == self.receipt:
                        (path or self.stage / "generated-03").write_bytes(b"other")

                with patch.object(BUILD, "_WRITE_EXCLUSIVE", write):
                    self.refused("source_identity", self.compile)


if __name__ == "__main__":
    unittest.main()
