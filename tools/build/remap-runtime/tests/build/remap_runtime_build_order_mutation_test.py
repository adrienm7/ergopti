# tools/build/remap-runtime/tests/build/remap_runtime_build_order_mutation_test.py
"""Which check refuses first: each cut is taken before the next step runs.

Covers: Images, Coordination.
"""

import contextlib
import io
import json
import os
import unittest
from unittest.mock import patch

from remap_runtime_build_compile_mutation_support import BUILD
import remap_runtime_build_images_mutation_test as images

TOOL = "Native tool image changed across actual compilation"
RELATIVE = "Native tool redirects or is relative"


class Cuts:
    """Shared cases of the two image builders."""

    def rewriting(self, path):
        return lambda: path.write_bytes(b"other")

    def during_architectures(self, change):
        real = BUILD.architectures
        seen = []

        def wrapped(data):
            seen.append(data)
            if len(seen) == 2:
                change()
            return real(data)

        return patch.object(BUILD, "architectures", wrapped)

    def test_a_product_changed_under_lipo_wins_over_its_bad_answer(self):
        self.lipo["duktape"] = b"arm64\n"
        self.hooks["duktape_architectures"] = self.rewriting(self.product("duktape"))
        self.refused("source_identity", self.images)

    def test_a_product_changed_after_the_answer_stops_before_its_plist(self):
        with self.during_architectures(self.rewriting(self.product("core"))):
            self.refused("source_identity", self.images)
        self.assertEqual(self.plists, [])

    def test_an_input_changed_after_the_answer_stops_before_the_plist(self):
        def edit():
            self.rewriting(self.stage / next(iter(self.expected)))()

        with self.during_architectures(edit):
            self.refused("source_identity", self.images)
        self.assertEqual(self.plists, [])

    def test_a_change_during_plist_validation_stops_before_the_next_step(self):
        for victim in ("plist", "image", "input"):
            with self.subTest(victim=victim):
                self.setUp()
                self.hooks["plist_core"] = lambda: self.rewriting(self.victim(victim))()
                self.refused("source_identity", self.images)
                self.assertNotIn(self.next_step(victim), self.events)

    def victim(self, kind):
        return {
            "plist": self.product("core").parents[1] / "Info.plist",
            "image": self.product("core"),
            "input": self.stage / next(iter(self.expected)),
        }[kind]

    def test_a_lipo_answer_past_its_bound_is_not_read(self):
        self.lipo["duktape"] = b"arm64 x86_64".ljust(1025)
        self.refused("unsafe_path", self.images)
        self.setUp()
        self.lipo["duktape"] = b"arm64 x86_64".ljust(1024)
        self.images()

    def test_a_plist_changed_by_a_later_target_is_refused(self):
        plist = self.product("core").parents[1] / "Info.plist"
        self.hooks["cli_build"] = self.rewriting(plist)
        self.refused("source_identity", self.images)

    def test_the_name_is_read_among_the_other_lines_of_the_recipe(self):
        self.project_recipe = lambda label: "# x\ntargets: y\nname: Model_%s\n" % label
        self.images()


class Images(Cuts, images.PlainCase):
    def next_step(self, victim):
        # The plain path has nothing else to run before the next generation.
        return "console_architectures" if victim == "input" else "console_generate"

    def test_every_command_is_the_fixed_one(self):
        self.images()
        tools = self.native()
        for label, recipe, relative in BUILD.TARGETS:
            project = self.stage / recipe
            self.assertEqual(
                self.commands[label + "_generate"], ([tools["xcodegen"], "generate"], project)
            )
            self.assertEqual(
                self.commands[label + "_architectures"],
                ([tools["xcrun"], "lipo", "-archs", str(project / relative)], project),
            )

    def test_a_relative_tool_is_named_and_an_edited_input_comes_first(self):
        relative = dict(self.native(), xcrun=os.path.relpath(self.tools["xcrun"]))
        self.refused("tool_unavailable", lambda: self.images(relative), RELATIVE)
        (self.stage / next(iter(self.expected))).write_bytes(b"other")
        self.refused("source_identity", lambda: self.images(relative))


class Coordination(Cuts, images.Coordinated):
    def next_step(self, victim):
        return "console_build"

    def test_an_input_edited_by_a_generator_stops_before_the_compiler(self):
        source = lambda: self.stage / next(iter(self.expected))
        self.hooks["duktape_generate"] = lambda: source().write_bytes(b"other")
        self.refused("source_identity", self.images)
        self.assertEqual(self.events, ["duktape_generate"])

    def test_the_shipping_owner_is_consulted_between_any_two_commands(self):
        self.images(images.Sink(self.events))
        commands = [
            at
            for at, event in enumerate(self.events)
            if event != "sink" and not event.startswith("capture ")
        ]
        for first, second in zip(commands, commands[1:]):
            self.assertIn("sink", self.events[first:second], self.events)

    def test_an_acquisition_refused_before_registration_closes_its_span(self):
        def begin(*arguments):
            raise BUILD.BASE.NativeBuildError("phase_exit", "x")

        with patch.object(BUILD, "_BEGIN_PHASE", begin):
            with BUILD._observe_compilation(self.owner):
                self.refused("phase_exit", self.images)
        journal = (self.owner / "owned-compilation-boundaries.jsonl").read_text()
        ends = [
            (row["event"], row["code"])
            for row in map(json.loads, journal.splitlines())
            if row["phase"] == "core_build" and row["event"] != "enter"
        ]
        self.assertEqual(ends, [("refused", "phase_exit")])

    def test_an_edited_input_comes_before_the_tool_inventory(self):
        real = self.write_stage

        def edited():
            expected = real()
            self.after_snapshot = self.stage / next(iter(expected))
            return expected

        self.write_stage = edited
        snapshot = BUILD.snapshot_inputs

        def then_edit(*arguments):
            value = snapshot(*arguments)
            self.after_snapshot.write_bytes(b"other")
            return value

        with patch.object(BUILD, "snapshot_inputs", then_edit):
            self.refused("source_identity", lambda: self.images(tools={"xcrun": "x"}))

    def test_the_owner_is_private(self):
        self.owner.chmod(0o755)
        self.refused("owner_mode", self.images)
        self.assertEqual(self.events, [])

    def screen_of(self):
        with contextlib.redirect_stderr(io.StringIO()) as screen:
            self.expected = self.write_stage()
            deadline = BUILD.time.monotonic() + 120
            inputs = BUILD.snapshot_inputs(self.stage, self.expected, deadline)
            image = type("Image", (), {"root": self.stage, "projection": self.projection})()
            tools = {n: str(self.tools[n]) for n in ("xcodegen", "xcodebuild", "xcrun")}
            BUILD._compile_owned_product_images(inputs, self.owner, tools, deadline, image, None)
        return screen.getvalue()

    def test_an_untouched_tool_is_not_mentioned(self):
        self.assertNotIn("native tool", self.screen_of())

    def test_a_ctime_change_of_a_tool_is_reported_and_tolerated(self):
        tool = self.tools["xcrun"]
        self.hooks["core_build"] = lambda: tool.chmod(0o755)
        line = "native tool ctime changed, bytes and incarnation unchanged: %s (ctime)" % tool
        self.assertIn(line, self.screen_of())

    def test_one_build_finishes_before_the_next_is_acquired(self):
        real = self.begin

        def begin(name, *arguments):
            self.events.append("begin " + name)
            return real(name, *arguments)

        with patch.object(BUILD, "_BEGIN_PHASE", begin):
            self.images()
        acquired = self.events.index("begin console_build")
        self.assertLess(self.events.index("core_architectures"), acquired)
        acquired = self.events.index("begin cli_build")
        self.assertLess(self.events.index("console_architectures"), acquired)


if __name__ == "__main__":
    unittest.main()
