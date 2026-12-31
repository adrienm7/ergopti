# tools/build/remap-runtime/tests/build/survivors/remap_runtime_build_survivors_late_mutation_test.py
"""The later cuts of the owned build: each check stops before the next step.

Covers: CoordinatorChecks, ObservationCuts, MaterializationCuts, GeneratedCut,
CompileTail, ControlCuts, Pins.
"""

import contextlib
import io
import os
import re
import stat
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from remap_runtime_build_compile_mutation_support import CompileCase
from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, put
import remap_runtime_build_acquire_mutation_test as acquire
import remap_runtime_build_images_mutation_test as images
import remap_runtime_build_materialize_mutation_test as materialize
import remap_runtime_build_observe_mutation_test as observe

PENDING = ".owned-native-build-result.pending.json"


class Clock:
    """The real monotonic clock until a test lets every deadline expire."""

    def __init__(self):
        self.real = BUILD.time.monotonic
        self.late = 0

    def __call__(self):
        return self.real() + self.late

    def expire(self):
        self.late = 100000


def ticking(case):
    """Patch the module clock for the rest of one test and return it."""
    clock = Clock()
    patcher = patch.object(BUILD.time, "monotonic", clock)
    patcher.start()
    case.addCleanup(patcher.stop)
    return clock


class CoordinatorChecks(images.Coordinated):
    def test_the_shipping_owner_is_consulted_a_fixed_number_of_times(self):
        # Two checks in a row look redundant, but each one is a cut the
        # coordinator promises: dropping one must show up here.
        self.images(images.Sink(self.events))
        runs, count = [], 0
        for event in self.events:
            if event == "sink":
                count += 1
            else:
                runs.append((count, event))
                count = 0
        runs.append((count, "end"))
        self.assertEqual(
            runs,
            [
                (1, "duktape_generate"),
                (3, "duktape_build"),
                (1, "capture duktape"),
                (2, "duktape_architectures"),
                (3, "core_generate"),
                (3, "console_generate"),
                (3, "cli_generate"),
                (4, "core_build"),
                (3, "core_architectures"),
                (2, "capture core"),
                (3, "console_build"),
                (3, "console_architectures"),
                (2, "capture console"),
                (3, "cli_build"),
                (3, "cli_architectures"),
                (2, "capture cli"),
                (2, "end"),
            ],
        )

    def test_the_last_cut_checks_each_retained_row_between_two_deadlines(self):
        seen, depth = [], []

        def logged(kind, real):
            def call(*arguments):
                # Only the outermost call is the cut under test; the checks a
                # helper makes inside are its own.
                if not depth:
                    seen.append((kind, arguments[0] if kind == "product" else None))
                depth.append(kind)
                try:
                    return real(*arguments)
                finally:
                    depth.pop()

            return call

        with (
            patch.object(BUILD, "check_deadline", logged("time", BUILD.check_deadline)),
            patch.object(BUILD, "current_product", logged("product", BUILD.current_product)),
            patch.object(
                BUILD, "_current_build_inputs", logged("inputs", BUILD._current_build_inputs)
            ),
        ):
            _, _, retained = self.images()
        tail = []
        for previous, _ in retained:
            tail += [("time", None), ("product", previous), ("time", None)]
        tail.append(("inputs", None))
        self.assertEqual(seen[-len(tail) :], tail)
        self.assertEqual(len(retained), 14)


class ObservationCuts(observe.Case):
    def test_a_deadline_gone_when_it_is_set_runs_no_lipo(self):
        real, asked = BUILD.time.monotonic, []

        def clock():
            asked.append(True)
            return real() + (0 if len(asked) == 1 else 100)

        with patch.object(BUILD.time, "monotonic", clock):
            self.refused("phase_deadline", self.observe)
        self.assertEqual(self.calls, [])

    def test_a_deadline_gone_under_lipo_wins_over_a_changed_product(self):
        clock = ticking(self)

        def late_and_changed():
            clock.expire()
            self.image("duktape").write_bytes(b"other")

        self.hooks["duktape"] = late_and_changed
        self.refused("phase_deadline", self.observe)

    def test_a_plist_changed_during_its_validation_is_named_first(self):
        real = BUILD.validate_plist

        def rewriting(data, target, **options):
            real(data, target, **options)
            self.plist(target).write_bytes(b"other")
            self.image("duktape").write_bytes(b"other image")

        with contextlib.redirect_stderr(io.StringIO()) as screen:
            with patch.object(BUILD, "validate_plist", rewriting):
                self.refused("source_identity", self.observe)
        plist = self.plist("core").relative_to(self.source).as_posix()
        image = self.image("duktape").relative_to(self.source).as_posix()
        self.assertIn(plist, screen.getvalue())
        self.assertNotIn(image, screen.getvalue())

    def test_a_deadline_gone_after_the_last_answer_returns_nothing(self):
        clock, real, parsed = ticking(self), BUILD.architectures, []

        def parse(data):
            parsed.append(data)
            if len(parsed) == len(BUILD.TARGETS):
                clock.expire()
            return real(data)

        with patch.object(BUILD, "architectures", parse):
            self.refused("phase_deadline", self.observe)
        self.assertEqual(len(self.calls), len(BUILD.TARGETS))


class MaterializationCuts(materialize.Case):
    def staged(self):
        (staging,) = self.owner.glob(".owned-source-staging-*")
        return sorted(
            path.relative_to(staging).as_posix() for path in staging.rglob("*") if not path.is_dir()
        )

    def test_a_deadline_gone_before_the_inventory_copies_nothing(self):
        clock = ticking(self)
        self.factory.hooks["revalidate_owned_source"] = clock.expire
        self.unpublished("phase_deadline")
        self.assertEqual(self.staged(), [])

    def test_a_deadline_gone_before_the_overlays_writes_none(self):
        clock = ticking(self)
        self.inventory = []
        self.factory.hooks["revalidate_owned_source"] = clock.expire
        self.unpublished("phase_deadline")
        self.assertEqual(self.staged(), [])

    def test_a_deadline_gone_during_the_last_tracked_file_stops_before_the_factory(self):
        clock, real = ticking(self), BUILD.os.readlink
        self.replacements = []

        def late(path):
            clock.expire()
            return real(path)

        with patch.object(BUILD.os, "readlink", late):
            self.unpublished("phase_deadline")
        self.assertEqual(self.factory.names(), ["revalidate_owned_source"])

    def test_a_deadline_gone_during_the_last_overlay_stops_before_the_factory(self):
        clock, real = ticking(self), BUILD._WRITE_EXCLUSIVE

        def write(target, data):
            real(target, data)
            if target.name == "new.txt":
                clock.expire()

        with patch.object(BUILD, "_WRITE_EXCLUSIVE", write):
            self.unpublished("phase_deadline")
        self.assertEqual(self.factory.names(), ["revalidate_owned_source"])

    def test_the_reserved_destination_is_private_from_its_creation(self):
        real, modes = BUILD._directory_identity, []

        def watched(info):
            if self.destination.is_dir() and self.destination.lstat().st_ino == info.st_ino:
                modes.append(stat.S_IMODE(info.st_mode))
            return real(info)

        # A permissive mask keeps any bit the creation asks for.
        previous = os.umask(0o022)
        self.addCleanup(os.umask, previous)
        with patch.object(BUILD, "_directory_identity", watched):
            self.materialize()
        self.assertTrue(modes)
        self.assertEqual(set(modes), {0o700})

    def test_a_deadline_gone_at_publication_returns_no_image(self):
        clock, seen = ticking(self), []

        def second():
            seen.append(True)
            if len(seen) == 2:
                clock.expire()

        self.factory.hooks["revalidate_owned_source"] = second
        self.refused("phase_deadline", self.materialize)
        self.assertEqual(
            self.factory.names(),
            ["revalidate_owned_source", "validate_staged_source", "revalidate_owned_source"],
        )


class GeneratedCut(OwnedCase):
    def setUp(self):
        super().setUp()
        patcher = patch.object(BUILD, "_source_factory", lambda: self.factory)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.root = self.base / "image"
        put(self.root / "original", b"tracked", 0o644)
        outputs = []
        for number in range(12):
            name = "version/%02d.txt" % number
            put(self.root / name, b"version %d" % number, 0o644)
            outputs.append((name, b"version %d" % number))
        original = BUILD._ordinary(self.root / "original", self.root, 64)
        self.image = type(
            "Image",
            (),
            {
                "root": self.root,
                "root_identity": BUILD._directory_identity(self.root.lstat()),
                "files": [original],
            },
        )()
        self.factory.answers["expected_generated_outputs"] = lambda: list(outputs)

    def test_a_deadline_gone_with_the_template_list_reads_no_output(self):
        clock = ticking(self)
        self.factory.hooks["expected_generated_outputs"] = clock.expire
        self.refused(
            "phase_deadline",
            lambda: BUILD.capture_generated_inputs(self.image, BUILD.time.monotonic() + 60),
        )
        self.assertEqual(
            self.factory.names(), ["current_staged_source", "expected_generated_outputs"]
        )


class CompileTail(CompileCase):
    """What the owned compilation checks once the four images are built."""

    def after_images(self, change):
        real = BUILD._compile_product_images

        def built(*arguments, **options):
            value = real(*arguments, **options)
            change()
            return value

        return patch.object(BUILD, "_compile_product_images", built)

    @property
    def pending(self):
        return self.owner / PENDING

    def test_an_input_edited_as_the_images_return_is_refused_before_the_record(self):
        def edit():
            (self.stage / "generated-00").write_bytes(b"other\n")

        with self.after_images(edit):
            self.refused("source_identity", self.compile)
        self.assertFalse(self.pending.exists())

    def test_a_deadline_gone_in_the_last_image_check_writes_no_record(self):
        clock, armed = ticking(self), []
        self.factory.hooks["current_staged_source"] = lambda: armed and clock.expire()
        with self.after_images(lambda: armed.append(True)):
            self.refused("phase_deadline", self.compile)
        self.assertFalse(self.pending.exists())

    def test_a_deadline_gone_before_the_receipt_writes_none(self):
        clock, real = ticking(self), BUILD.current_product

        def product(previous, root):
            real(previous, root)
            if self.pending.exists() and not self.receipt.exists():
                clock.expire()

        with patch.object(BUILD, "current_product", product):
            self.refused("phase_deadline", self.compile)
        self.assertTrue(self.pending.exists())
        self.assertFalse(self.receipt.exists())

    def test_a_deadline_gone_after_the_receipt_returns_no_record(self):
        clock = ticking(self)
        self.factory.hooks["current_staged_source"] = lambda: (
            self.receipt.exists() and clock.expire()
        )
        self.refused("phase_deadline", self.compile)
        self.assertTrue(self.receipt.exists())


class ControlCuts(acquire.ControlCase):
    def test_a_deadline_gone_with_the_projection_revalidates_nothing(self):
        clock = ticking(self)
        self.factory.hooks["prepare_owned_source"] = clock.expire
        self.refused("phase_deadline", self.run_controls)
        self.assertEqual(self.factory.names(), ["capture_dependencies", "prepare_owned_source"])

    def test_a_deadline_gone_after_a_control_wins_over_its_bad_output(self):
        clock, real = ticking(self), BUILD.current_inputs
        self.outputs["auth_transport21"] = ("", acquire.SUMMARY.replace("OK", "FAILED"))

        def inputs(snapshot, deadline, **options):
            value = real(snapshot, deadline, **options)
            if self.calls and self.calls[-1][0] == "auth_transport21":
                clock.expire()
            return value

        with patch.object(BUILD, "current_inputs", inputs):
            self.refused("phase_deadline", self.run_controls)
        self.assertEqual(self.calls[-1][0], "auth_transport21")


class Pins(unittest.TestCase):
    def test_every_source_control_companion_is_pinned_by_a_full_digest(self):
        # The companions are not tracked yet, so no run compares these bytes:
        # a cut or blank digest would only show once they land.
        names = [relative for relative, _ in BUILD.SOURCE_CONTROL_INPUTS]
        self.assertEqual(len(set(names)), 5)
        for relative, digest in BUILD.SOURCE_CONTROL_INPUTS:
            with self.subTest(relative=relative):
                self.assertRegex(digest, re.compile(r"\A[0-9a-f]{64}\Z"))


if __name__ == "__main__":
    unittest.main()
