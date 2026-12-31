# tools/build/remap-runtime/tests/build/remap_runtime_build_sequence_mutation_test.py
"""Where the shipping owner is asked, and what each entry point hands over.

Covers: Sequence, Production, Tools, Entries.
"""

import unittest
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_build_compile_mutation_support import BUILD, CompileCase, passed
from remap_runtime_build_owned_mutation_support import sha
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import HERE

SDK_PROFILE = "owned_installed_sdk_source_v1"


class Shipping(CompileCase):
    """A compilation whose shipping owner records every time it is consulted."""

    def shipping(self, name="_PreparationSink", **options):
        case = self

        class Owner:
            packaged = "packaged"

            def __init__(self, *arguments):
                case.sinks.append(arguments)

            def current(self, deadline):
                case.events.append("sink")

            def capture(self, label, root, deadline):
                case.events.append("capture " + label)

            def core_idle_controls(self, pristine, deadline):
                case.events.append("idle")
                case.idle = pristine
                return passed("production_core_idle_controls")

            def prepare(self, record, inputs, image, retained, deadline):
                case.record = record
                return SimpleNamespace(compilation=record, preparation="p", signing="s")

        with patch.object(BUILD, name, Owner):
            return self.compile(**options)

    def materialize(self, *arguments):
        self.events.append("materialize")
        return super().materialize(*arguments)

    def generated(self, *arguments):
        self.events.append("generated")
        return super().generated(*arguments)

    def before_images(self):
        return self.events[: self.events.index("duktape_generate")]


class Sequence(Shipping):
    def framed(self, *middle):
        steps = ["xcode_version", "xcodegen_acquisition"]
        events = ["sink", "sink"]
        for step in steps:
            events += [step, "sink"]
        events += ["sink", "xcodegen_version", "sink", "sdk_path", "sink"]
        events += ["pristine", "sink", *middle]
        return events + ["materialize", "sink", "version", "sink", "generated"]

    def test_every_foreign_step_is_framed_by_the_owner_check(self):
        self.shipping(prepare=True)
        expected = self.framed()
        self.assertEqual(self.before_images()[: len(expected)], expected)

    def test_the_image_builder_captures_for_the_same_owner(self):
        self.shipping(prepare=True)
        captured = [event for event in self.events if event.startswith("capture ")]
        self.assertEqual(captured, ["capture " + label for label, _, _ in BUILD.TARGETS])

    def test_without_shipping_nothing_is_consulted(self):
        self.compile()
        self.assertNotIn("sink", self.events)

    def test_the_acquisition_receives_the_owner_only_when_there_is_one(self):
        seen = []

        def acquire(owner, tools, deadline, phases, **options):
            seen.append(sorted(options))
            return owner / "pristine"

        with patch.object(BUILD, "_acquire_pristine", acquire):
            self.shipping(prepare=True)
            self.setUp()
            with patch.object(BUILD, "_acquire_pristine", acquire):
                self.compile()
        self.assertEqual(seen, [["shipping_sink"], []])

    def test_the_staged_image_is_checked_before_the_version_step(self):
        at = []
        self.hooks["version"] = lambda: at.append(self.factory.names()[-1])
        self.compile()
        self.assertEqual(at, ["current_staged_source"])


class Production(Shipping):
    OPTIONS = {"prepare": True, "signing": ("i", "k", "l"), "production": "lua"}

    def test_packaging_runs_the_idle_controls_and_answers_four_outcomes(self):
        result = self.shipping("_ProductionSink", **self.OPTIONS)
        self.assertIs(type(result), BUILD.CompilationProduction)
        self.assertEqual(
            (result.preparation, result.signing, result.packaging), ("p", "s", "packaged")
        )
        self.assertIs(result.compilation, self.record)
        self.assertEqual(self.idle, self.owner / "pristine")
        arguments = self.sinks[0]
        self.assertEqual(arguments[4:], ("i", "k", "l", "lua"))
        at = self.events.index("idle")
        self.assertEqual(self.events[at - 1 : at + 2], ["sink", "idle", "materialize"])
        phases = [row["phase"] for row in self.record["phases"]]
        self.assertEqual(phases[phases.index("version") - 1], "production_core_idle_controls")
        self.assertEqual(self.record["source_profile"], "owned_vhd_broker_source_v2")
        self.assertNotIn("sdk_supplier_sha256", self.record)
        self.assertIn("prepare_owned_source", self.factory.names())

    def test_the_installed_sdk_names_its_supplier_and_profile(self):
        self.shipping("_ProductionSink", installed_sdk=True, **self.OPTIONS)
        self.assertEqual(self.record["source_profile"], SDK_PROFILE)
        supplier = HERE / "core_sdk" / "sdk_source.py"
        self.assertEqual(self.record["sdk_supplier_sha256"], sha(supplier.read_bytes()))
        self.assertIn("prepare_sdk_owned_source", self.factory.names())
        self.assertNotIn("prepare_owned_source", self.factory.names())


class Tools(CompileCase):
    def test_the_metadata_token_is_handed_to_the_acquisition_when_present(self):
        seen = []
        real = self.acquire

        def acquire(owner, deadline, **options):
            seen.append(options)
            return real(owner, deadline)

        for token in (None, "token"):
            self.setUp()
            real = self.acquire
            with patch.object(BUILD.BASE, "_take_tool_metadata_token", lambda: token):
                with patch.object(BUILD.BASE, "acquire_xcodegen", acquire):
                    self.compile()
        self.assertEqual(seen, [{}, {"metadata_token": "token"}])

    def test_an_owner_given_as_text_is_accepted(self):
        record = BUILD._compile_owned(str(self.repository), str(self.owner), 300)
        self.assertEqual(record["status"], "passed")

    def test_a_vanished_tool_stops_before_any_command(self):
        self.tools["git"].unlink()
        self.assertRaises(FileNotFoundError, self.compile)
        self.assertEqual(self.events, [])

    def test_a_vanished_generator_stops_before_it_is_run(self):
        self.tools["xcodegen"].unlink()
        self.assertRaises(FileNotFoundError, self.compile)
        self.assertNotIn("xcodegen_version", self.events)


class Entries(unittest.TestCase):
    CREDENTIALS = {"identity": "i", "keychain": "k", "public_leaf": "l"}
    SIGNING = ("i", "k", "l")

    def handed(self, call):
        seen = []

        def compile_owned(*arguments, **options):
            seen.append((arguments, options))
            return "answer"

        with patch.object(BUILD, "_compile_owned", compile_owned):
            self.assertEqual(call(), "answer")
        return seen[0]

    def test_each_entry_point_asks_for_exactly_its_mode(self):
        place = ("r", "o", 300, "u")
        for name, keys, options in (
            ("compile_owned", {}, {}),
            ("compile_owned_and_prepare", {}, {"prepare": True}),
            (
                "compile_owned_prepare_and_sign",
                self.CREDENTIALS,
                {"prepare": True, "signing": self.SIGNING},
            ),
            (
                "compile_owned_prepare_sign_and_export",
                self.CREDENTIALS,
                {"prepare": True, "signing": self.SIGNING, "distribution": True},
            ),
            (
                "compile_owned_prepare_sign_and_package",
                {**self.CREDENTIALS, "lua_build": "lua"},
                {
                    "prepare": True,
                    "signing": self.SIGNING,
                    "production": "lua",
                    "installed_sdk": False,
                },
            ),
        ):
            with self.subTest(name=name):
                entry = getattr(BUILD, name)
                self.assertEqual(self.handed(lambda: entry(*place, **keys)), (place, options))


if __name__ == "__main__":
    unittest.main()
