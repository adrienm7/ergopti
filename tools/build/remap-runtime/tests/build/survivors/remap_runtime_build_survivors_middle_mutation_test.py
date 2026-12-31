# tools/build/remap-runtime/tests/build/survivors/remap_runtime_build_survivors_middle_mutation_test.py
"""Which check answers first, in the packaging scope and in both image builders.

Each case changes one thing at a fixed point and observes that the check placed
right after that point refuses before the next step runs: a later check would
also refuse, but only once a command, a capture or a parse has used the change.

Covers: PackagingScope, PlainCuts, CoordinatedCuts.
"""

import hashlib
import json
import threading
import types
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import remap_runtime_build_images_mutation_test as images
from remap_runtime_build_compile_mutation_support import BUILD
from remap_runtime_build_owned_mutation_support import put

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import PRODUCTS

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "sink"))
from remap_runtime_build_sink_packaging_mutation_test import PackagingCase

JOURNAL = "owned-compilation-boundaries.jsonl"
CHANGED_INPUT = "Retained source changed"
CHANGED_PRODUCT = "Native product changed across a foreign phase"
CHANGED_TOOL = "Native tool image changed across actual compilation"


class PackagingScope(PackagingCase):
    """The closures handed to the packager answer for the scope at each call."""

    def setUp(self):
        super().setUp()
        self.answers = []
        self.retire_claim_in_source = False
        self.retire_source_in_payload = False

    def factory(self):
        factory = super().factory()
        staged, payload = factory.current_staged_source, factory.current_virtual_hid_driver_payload

        def current_staged(image, deadline):
            staged(image, deadline)
            if self.retire_claim_in_source:
                self.retire_claim_in_source = False
                self.sink._distribution_claim = None

        def current_payload(value, deadline):
            payload(value, deadline)
            if self.retire_source_in_payload:
                self.retire_source_in_payload = False
                self.source_retired = True

        factory.current_staged_source = current_staged
        factory.current_virtual_hid_driver_payload = current_payload
        return factory

    def answer(self, check):
        """Record what one check answers, without letting it stop the packager."""
        try:
            check()
        except (BUILD.BASE.NativeBuildError, self.sink.module.ArtifactRefusal) as error:
            self.answers.append((getattr(error, "code", type(error).__name__), str(error)))
        else:
            self.answers.append(None)

    def codes(self):
        return [answer and answer[0] for answer in self.answers]

    def export_patch(self, wrapper):
        export = BUILD._ProductionSink.export_signed
        return patch.object(
            BUILD._ProductionSink,
            "export_signed",
            lambda sink, *arguments: wrapper(export, sink, *arguments),
        )

    def test_the_claim_itself_is_asked_whether_the_signed_tree_still_holds(self):
        # The sink's own check does not look at the signed tree; only the claim does.
        def during(arguments, keywords):
            self.rewrite(PRODUCTS[2][0])
            self.answer(arguments[9])

        self.during_package = during
        self.produce("signed_content")
        self.assertEqual(self.codes(), ["signed_content"], self.log)

    def test_the_sink_is_checked_even_when_the_claim_answers_nothing(self):
        # A claim that checks nothing must not make the whole retained check vacuous.
        digest = hashlib.sha256(b"control\n").hexdigest()
        control = self.base / "control"
        put(control / "control.txt", b"control\n", 0o644)

        def quiet(export, sink, *arguments):
            changed = list(arguments)
            claim = changed[7]
            members, inputs = claim.members(), claim.inputs()
            stand_in = types.SimpleNamespace(
                current=lambda: None, members=lambda: members, inputs=lambda: inputs
            )
            changed[7] = stand_in
            held = sink._distribution_claim
            sink._distribution_claim = stand_in
            sink.control_source = BUILD.snapshot_inputs(
                control, {"control.txt": digest}, changed[8]
            )
            try:
                return export(sink, *changed)
            finally:
                sink._distribution_claim = held

        def during(arguments, keywords):
            (control / "control.txt").write_bytes(b"edited\n")
            self.answer(arguments[9])

        self.during_package = during
        with self.export_patch(quiet):
            self.produce("source_identity")
        self.assertEqual(self.answers, [("source_identity", CHANGED_INPUT)], self.log)

    def test_a_check_still_running_when_the_scope_ends_refuses(self):
        # A packager thread may hold the check past the end of the scope.
        gate, entered = threading.Event(), threading.Event()
        worker = {}

        def during(arguments, keywords):
            real = self.sink.current

            def current(deadline):
                if threading.current_thread() is worker["thread"]:
                    entered.set()
                    self.assertTrue(gate.wait(60))
                else:
                    real(deadline)

            self.sink.current = current
            worker["thread"] = threading.Thread(target=self.answer, args=(arguments[9],))
            worker["thread"].start()
            self.assertTrue(entered.wait(60))

        def releasing(export, sink, *arguments):
            try:
                return export(sink, *arguments)
            finally:
                gate.set()
                worker["thread"].join(60)

        self.during_package = during
        with self.export_patch(releasing):
            self.produce()
        self.assertFalse(worker["thread"].is_alive())
        self.assertEqual(
            self.answers, [("handoff_required", "Original packaging scope retired")], self.log
        )

    def test_a_withdrawn_claim_stops_the_source_check_before_the_factory(self):
        def during(arguments, keywords):
            held, self.sink._distribution_claim = self.sink._distribution_claim, None
            before = self.events.count("source")
            self.answer(keywords["source_current"])
            self.assertEqual(self.events.count("source"), before)
            self.sink._distribution_claim = held

        self.during_package = during
        self.produce()
        self.assertEqual(self.sink.packaged, "packaged by the stand-in", self.log)
        self.assertEqual(self.codes(), ["handoff_required"])

    def test_a_claim_withdrawn_while_the_factory_answers_is_seen(self):
        def during(arguments, keywords):
            held = self.sink._distribution_claim
            self.retire_claim_in_source = True
            self.answer(keywords["source_current"])
            self.sink._distribution_claim = held

        self.during_package = during
        self.produce()
        self.assertEqual(self.sink.packaged, "packaged by the stand-in", self.log)
        self.assertEqual(self.codes(), ["handoff_required"], self.log)

    def test_a_retired_source_stops_the_payload_check_before_the_factory(self):
        self.PROFILE = BUILD.SDK_OWNED_SOURCE_PROFILE

        def during(arguments, keywords):
            before = [event for event in self.events if event[0] == "payload"]
            self.source_retired = True
            self.answer(keywords["driver_payload_current"])
            self.source_retired = False
            after = [event for event in self.events if event[0] == "payload"]
            self.assertEqual(after, before)

        self.during_package = during
        self.produce()
        self.assertEqual(self.sink.packaged, "packaged by the stand-in", self.log)
        self.assertEqual(self.codes(), ["source_retired"])

    def test_a_source_retired_while_the_payload_answers_is_seen(self):
        self.PROFILE = BUILD.SDK_OWNED_SOURCE_PROFILE

        def during(arguments, keywords):
            self.retire_source_in_payload = True
            self.answer(keywords["driver_payload_current"])
            self.source_retired = False

        self.during_package = during
        self.produce()
        self.assertEqual(self.sink.packaged, "packaged by the stand-in", self.log)
        self.assertEqual(self.codes(), ["source_retired"], self.log)

    def test_the_packaging_scope_itself_ends_with_the_export(self):
        # The claim also retires; the packaging guard must say so first, by itself.
        kept = {}

        def keep(arguments, keywords):
            kept["retained"] = arguments[9]
            kept["claim"] = self.sink._distribution_claim

        self.during_package = keep
        self.produce()
        self.sink._distribution_claim = kept["claim"]
        self.answer(kept["retained"])
        self.assertEqual(
            self.answers,
            [("handoff_required", "Original production signing scope absent or retired")],
        )


class Clocked:
    """A deadline clock a test moves forward, and an Apple tool to watch."""

    def setUp(self):
        super().setUp()
        self.offset = 0
        real = BUILD.time.monotonic
        clock = patch.object(BUILD.time, "monotonic", lambda: real() + self.offset)
        clock.start()
        self.addCleanup(clock.stop)

    def expire(self):
        self.offset = 10**6

    def input_path(self):
        return self.stage / BUILD.TARGETS[-1][1] / "project.yml"

    def edit_input(self):
        # Still one closed name, so only the retained snapshot can notice.
        self.input_path().write_bytes(b"name: Model_cli\n# edited\n")

    def after_tool_identity(self, number, action):
        """Run `action` after the `number`-th identity read of xcrun."""
        tool = self.tools["xcrun"].stat()
        identity, seen = BUILD._identity, []

        def reading(info):
            value = identity(info)
            if (info.st_dev, info.st_ino) == (tool.st_dev, tool.st_ino):
                seen.append(True)
                if len(seen) == number:
                    action()
            return value

        return patch.object(BUILD, "_identity", reading)

    def dangling(self):
        link = self.base / "dangling-xcrun"
        link.symlink_to(self.base / "nowhere")
        return link

    def refused_outside_inputs(self, operation):
        """The expiry is judged where it happened, not inside a later input check."""
        with BUILD._observe_compilation(self.owner):
            self.refused("phase_deadline", operation)
        rows = [json.loads(line) for line in (self.owner / JOURNAL).read_text().splitlines()]
        refused = [(row["stage"], row["code"]) for row in rows if row["event"] == "refused"]
        self.assertEqual(refused, [])


class Edits(images.Sink):
    """A shipping owner whose capture of one target runs an action."""

    def __init__(self, events, label, action):
        super().__init__(events)
        self.label, self.action = label, action

    def capture(self, label, root, deadline):
        super().capture(label, root, deadline)
        if label == self.label:
            self.action()


class PlainCuts(Clocked, images.PlainCase):
    def test_a_tool_link_that_leads_nowhere_is_a_missing_file(self):
        tools = dict(self.native(), xcrun=str(self.dangling()))
        with self.assertRaises(FileNotFoundError):
            self.images(tools)

    def test_a_tool_removed_during_a_target_is_a_missing_file(self):
        def remove():
            self.tools["xcrun"].unlink()
            self.tools["xcrun"].symlink_to(self.base / "nowhere")

        self.hooks["duktape_architectures"] = remove
        with self.assertRaises(FileNotFoundError):
            self.images()

    def test_an_input_edited_after_the_tool_inventory_wins_over_a_prebuilt_product(self):
        def edit():
            self.edit_input()
            put(self.product("duktape"), b"old", 0o755)

        with self.after_tool_identity(1, edit):
            self.refused("source_identity", self.images, CHANGED_INPUT)
        self.assertEqual(self.events, [])

    def test_an_input_edited_after_a_generation_stops_before_the_build(self):
        current_product, done = BUILD.current_product, []

        def checking(snapshot, root):
            current_product(snapshot, root)
            if "core_generate" in self.events and not done:
                done.append(True)
                self.edit_input()

        with patch.object(BUILD, "current_product", checking):
            self.refused("source_identity", self.images, CHANGED_INPUT)
        self.assertTrue(done)
        self.assertNotIn("core_build", self.events)

    def test_an_expiry_during_a_command_is_judged_right_after_it(self):
        self.hooks["duktape_generate"] = self.expire
        self.refused_outside_inputs(self.images)

    def test_an_input_edited_by_a_build_stops_before_its_capture(self):
        self.hooks["duktape_build"] = self.edit_input
        self.refused("source_identity", lambda: self.images(sink=images.Sink(self.events)))
        self.assertNotIn("capture duktape", self.events)

    def test_a_product_changed_by_a_generator_stops_before_the_next_build(self):
        self.hooks["core_generate"] = lambda: self.product("duktape").write_bytes(b"other")
        self.refused("source_identity", self.images, CHANGED_PRODUCT)
        self.assertNotIn("core_build", self.events)

    def test_an_input_edited_by_a_capture_stops_before_lipo(self):
        sink = Edits(self.events, "duktape", self.edit_input)
        self.refused("source_identity", lambda: self.images(sink=sink))
        self.assertNotIn("duktape_architectures", self.events)

    def test_an_expiry_during_lipo_stops_before_its_answer_is_read(self):
        real, read = BUILD.architectures, []

        def reading(data):
            read.append(data)
            return real(data)

        self.hooks["duktape_architectures"] = self.expire
        with patch.object(BUILD, "architectures", reading):
            self.refused("phase_deadline", self.images)
        self.assertEqual(read, [])

    def test_an_input_edited_during_plist_validation_is_named_before_the_tools(self):
        def edit():
            self.edit_input()
            self.tools["xcrun"].write_bytes(b"other tool")

        self.hooks["plist_core"] = edit
        self.refused("source_identity", self.images, CHANGED_INPUT)

    def test_an_expiry_during_the_tool_check_is_judged_before_the_next_target(self):
        with self.after_tool_identity(2, self.expire):
            self.refused_outside_inputs(self.images)

    def lipo_of_the_last_target(self, action):
        current_product = BUILD.current_product

        def checking(snapshot, root):
            current_product(snapshot, root)
            if snapshot.path == BUILD.TARGETS[-1][0] + "_architectures.stdout":
                action()

        return patch.object(BUILD, "current_product", checking)

    def test_an_expiry_in_the_last_product_check_is_judged_right_after_it(self):
        with self.lipo_of_the_last_target(self.expire):
            self.refused_outside_inputs(self.images)

    def test_an_input_edited_in_the_last_product_check_is_refused(self):
        with self.lipo_of_the_last_target(self.edit_input):
            self.refused("source_identity", self.images, CHANGED_INPUT)


class CoordinatedCuts(Clocked, images.Coordinated):
    def test_a_tool_link_that_leads_nowhere_is_a_missing_file(self):
        tools = {name: str(self.tools[name]) for name in ("xcodegen", "xcodebuild")}
        with self.assertRaises(FileNotFoundError):
            self.images(tools=dict(tools, xcrun=str(self.dangling())))

    def test_an_input_edited_by_the_first_generator_stops_before_its_build(self):
        self.hooks["duktape_generate"] = self.edit_input
        self.refused("source_identity", self.images, CHANGED_INPUT)
        self.assertEqual(self.events, ["duktape_generate"])

    def test_a_project_changed_by_a_build_stops_before_lipo(self):
        recipe = BUILD.TARGETS[0][1]
        project = "Model_" + BUILD.TARGETS[0][0] + ".xcodeproj/project.pbxproj"
        self.hooks["duktape_build"] = lambda: (self.stage / recipe / project).write_bytes(b"x")
        self.refused("source_identity", self.images, CHANGED_PRODUCT)
        self.assertEqual(self.events, ["duktape_generate", "duktape_build"])

    def test_an_expiry_in_the_first_check_runs_no_command(self):
        with self.after_tool_identity(2, self.expire):
            self.refused("phase_deadline", self.images)
        self.assertEqual(self.events, [])

    def test_an_input_edited_after_the_tool_inventory_runs_no_command(self):
        with self.after_tool_identity(1, self.edit_input):
            self.refused("source_identity", self.images, CHANGED_INPUT)
        self.assertEqual(self.events, [])

    def test_a_recipe_edited_by_its_generator_is_named_before_it_is_parsed(self):
        recipe = lambda: self.stage / BUILD.TARGETS[0][1] / "project.yml"
        self.hooks["duktape_generate"] = lambda: recipe().write_bytes(b"name: a b\n")
        self.refused("source_identity", self.images, CHANGED_INPUT)

    def test_an_input_edited_by_the_first_capture_is_named_before_the_image_is_read(self):
        def edit():
            self.edit_input()
            self.product("duktape").write_bytes(b"")

        sink = Edits(self.events, "duktape", edit)
        self.refused("source_identity", lambda: self.images(sink), CHANGED_INPUT)

    def test_an_input_edited_as_the_image_is_retained_stops_before_lipo(self):
        snapshot, done = BUILD.product_snapshot, []

        def capturing(path, root):
            value = snapshot(path, root)
            if path == self.product("duktape") and not done:
                done.append(True)
                self.edit_input()
            return value

        with patch.object(BUILD, "product_snapshot", capturing):
            self.refused("source_identity", self.images, CHANGED_INPUT)
        self.assertTrue(done)
        self.assertNotIn("duktape_architectures", self.events)

    def test_an_input_edited_under_lipo_wins_over_its_bad_answer(self):
        self.lipo["duktape"] = b"arm64\n"
        self.hooks["duktape_architectures"] = self.edit_input
        self.refused("source_identity", self.images, CHANGED_INPUT)

    def during_core_plist(self, victim):
        """Change the core plist or image and an input while the plist is validated."""

        def change():
            victim.write_bytes(b"other")
            self.edit_input()

        self.hooks["plist_core"] = change
        self.refused("source_identity", self.images, CHANGED_PRODUCT)

    def test_a_plist_changed_during_its_validation_is_named_first(self):
        self.during_core_plist(self.product("core").parents[1] / "Info.plist")

    def test_an_image_changed_during_its_plist_validation_is_named_first(self):
        self.during_core_plist(self.product("core"))

    def test_an_earlier_product_changed_under_the_last_answer_stops_its_capture(self):
        real, read = BUILD.architectures, []

        def reading(data):
            read.append(data)
            if len(read) == len(BUILD.TARGETS):
                self.product("duktape").write_bytes(b"other")
            return real(data)

        with patch.object(BUILD, "architectures", reading):
            self.refused("source_identity", lambda: self.images(images.Sink(self.events)))
        self.assertIn("capture console", self.events)
        self.assertNotIn("capture cli", self.events)

    def test_an_input_edited_by_the_first_build_stops_before_its_capture(self):
        self.hooks["duktape_build"] = self.edit_input
        self.refused("source_identity", lambda: self.images(images.Sink(self.events)))
        self.assertNotIn("capture duktape", self.events)


if __name__ == "__main__":
    unittest.main()
