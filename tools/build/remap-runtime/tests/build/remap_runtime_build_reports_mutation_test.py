# tools/build/remap-runtime/tests/build/remap_runtime_build_reports_mutation_test.py
"""Failure lines on the build log, the pinned backend load and the closed records.

Covers: Backend, Identity, MachO, Origin, Values.
"""

import contextlib
import dataclasses
import importlib.util
import io
import sys
import traceback
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, put

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import HERE


def screen(operation):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        value = operation()
    return value, out.getvalue(), err.getvalue()


class Backend(unittest.TestCase):
    NAME = "remap_runtime_build_backend_subject"

    def load(self):
        specification = importlib.util.spec_from_file_location(
            self.NAME, HERE / "remap-runtime/remap_runtime_build.py"
        )
        module = importlib.util.module_from_spec(specification)
        sys.modules[self.NAME] = module
        self.addCleanup(sys.modules.pop, self.NAME, None)
        specification.loader.exec_module(module)
        return module

    def test_the_reviewed_backend_is_registered_under_its_own_name(self):
        previous = sys.modules.pop("four_target_native_phase_owner", None)
        self.addCleanup(sys.modules.__setitem__, "four_target_native_phase_owner", previous)
        module = self.load()
        self.assertIs(sys.modules["four_target_native_phase_owner"], module.BASE)
        self.assertEqual(module.BASE.__name__, "four_target_native_phase_owner")

    def test_an_edited_backend_is_never_executed(self):
        real = Path.read_bytes

        def read(path):
            data = real(path)
            return b"raise SystemExit(9)\n" if path == BUILD.BASE_PATH else data

        with patch.object(Path, "read_bytes", read):
            with self.assertRaisesRegex(RuntimeError, "^Reviewed native phase controller changed$"):
                self.load()

    def test_only_the_loaded_production_copies_name_their_refusals(self):
        first, second = type("First", (Exception,), {}), type("Second", (Exception,), {})
        names = ("fixed_owned_product_native_backend", "fixed_live_product_backend")
        with patch.dict(sys.modules):
            for name in names:
                sys.modules.pop(name, None)
            self.assertEqual(BUILD._production_backend_errors(), ())
            sys.modules[names[1]] = SimpleNamespace(NativeBuildError=second)
            self.assertEqual(BUILD._production_backend_errors(), (second,))
            sys.modules[names[0]] = SimpleNamespace(NativeBuildError=first)
            self.assertEqual(BUILD._production_backend_errors(), (first, second))


class Identity(unittest.TestCase):
    ROW = (tuple(range(8)), b"data")

    def line(self, current):
        _, out, err = screen(
            lambda: BUILD._report_identity_change("kind", "a/b", self.ROW, current)
        )
        self.assertEqual(out, "")
        return err

    def test_every_changed_field_is_listed(self):
        changed = (tuple(range(10, 18)), b"other")
        self.assertEqual(
            self.line(changed),
            "[owned-build] kind changed: a/b (dev,ino,uid,mode,nlink,size,mtime,ctime,data)\n",
        )

    def test_a_change_of_the_ctime_alone_is_said_to_keep_the_incarnation(self):
        current = (self.ROW[0][:7] + (99,), b"data")
        self.assertEqual(
            self.line(current),
            "[owned-build] kind ctime changed, bytes and incarnation unchanged: a/b (ctime)\n",
        )

    def test_a_file_that_could_not_be_read_is_unavailable(self):
        self.assertEqual(self.line(None), "[owned-build] kind changed: a/b (unavailable)\n")


class MachO(unittest.TestCase):
    def test_equal_buffers_and_a_longer_tail_do_not_differ(self):
        self.assertEqual(BUILD._differing_ranges(b"abc", b"abc"), [])
        self.assertEqual(BUILD._differing_ranges(b"abc", b"abcdef"), [])

    def test_adjacent_bytes_merge_into_one_range(self):
        left = bytearray(9000)
        right = bytearray(9000)
        for offset in (1, 2, 3, 4095, 4096, 8999):
            right[offset] = 1
        self.assertEqual(
            BUILD._differing_ranges(bytes(left), bytes(right)),
            [[1, 4], [4095, 4097], [8999, 9000]],
        )

    def test_at_most_sixteen_ranges_are_reported(self):
        right = bytearray(200)
        for offset in range(0, 200, 2):
            right[offset] = 1
        ranges = BUILD._differing_ranges(bytes(200), bytes(right))
        self.assertEqual(ranges, [[at, at + 1] for at in range(0, 32, 2)])

    def image(self, cpu, data, number):
        return SimpleNamespace(
            cpu=cpu,
            data=data,
            commands_end=number,
            commands=[0] * number,
            signature=None,
            link_size=number + 1,
            link_vm=number + 2,
            payload_end=number + 3,
        )

    def report(self, images):
        def inner():
            raise BUILD.BASE.NativeBuildError("macho_refused", "no")

        def outer():
            inner()

        try:
            outer()
        except BUILD.BASE.NativeBuildError as error:
            refusal = error
        frames = traceback.extract_tb(refusal.__traceback__)[-2:]
        macho = SimpleNamespace(_images=lambda data, deadline: images[data])
        _, out, err = screen(
            lambda: BUILD._report_macho_difference(macho, "a/b", "old", "new", refusal, 0)
        )
        self.assertEqual(out, "")
        return frames, err.splitlines()

    def test_the_comparator_line_and_each_slice_are_described(self):
        images = {
            "old": [self.image(7, b"abcd", 1)],
            "new": [self.image(7, b"abXdef", 2)],
        }
        frames, lines = self.report(images)
        name = Path(__file__).name
        self.assertEqual(
            lines[0],
            "[owned-build] Mach-O comparison of a/b refused macho_refused at "
            "%s:%d (inner) <- %s:%d (outer)" % (name, frames[1].lineno, name, frames[0].lineno),
        )
        self.assertEqual(
            lines[1:],
            [
                "[owned-build]   slice cpu=0x7 bytes 4 -> 6, commands_end 1 -> 2, commands 1 -> 2,"
                " signature None -> None, linkedit size 2 -> 3 vm 3 -> 4, payload_end 4 -> 5,"
                " differing ranges [[2, 3]]"
            ],
        )

    def test_a_report_that_fails_keeps_quiet_about_the_payload(self):
        _, lines = self.report({})
        self.assertEqual(lines[-1], "[owned-build] Mach-O difference report failed: KeyError")


class Origin(unittest.TestCase):
    def report(self, error):
        _, out, err = screen(lambda: BUILD._report_refusal_origin("signing", error))
        self.assertEqual(out, "")
        return err

    def test_a_refusal_outside_the_builder_names_no_builder_line(self):
        self.assertEqual(
            self.report(OSError()),
            "[owned-build] signing refused by OSError  at unknown line\n",
        )

    def test_the_deepest_builder_line_and_the_deeper_origin_are_named(self):
        try:
            BUILD._relative(5)
        except BUILD.BASE.NativeBuildError as error:
            frames = traceback.extract_tb(error.__traceback__)
            line = self.report(error)
        builder = [f for f in frames if f.filename.endswith("remap_runtime_build.py")][-1]
        self.assertEqual(
            line,
            "[owned-build] signing refused by NativeBuildError unsafe_path at line %d (%s)"
            " via hs274_native_build.py:%d (require): Invalid relative input path\n"
            % (builder.lineno, builder.name, frames[-1].lineno),
        )

    def test_a_refusal_raised_by_the_builder_has_no_other_origin(self):
        try:
            BUILD.parse_json("{")
        except BUILD.BASE.NativeBuildError as error:
            frames = traceback.extract_tb(error.__traceback__)
            line = self.report(error)
        self.assertEqual(
            line,
            "[owned-build] signing refused by NativeBuildError source_identity at line %d"
            " (parse_json): Receipt is not strict JSON\n" % frames[-1].lineno,
        )


class Values(OwnedCase):
    def test_the_records_of_an_outcome_cannot_be_rewritten(self):
        records = (
            BUILD.InputFile("p", (), b""),
            BUILD.InputSnapshot(Path("/r"), (), ()),
            BUILD.PreparationFailure("c"),
            BUILD.CompilationPreparation({}, None),
            BUILD.DistributionFailure("c"),
            BUILD.CompilationDistribution({}, None, None, None),
        )
        for record in records:
            with self.subTest(record=type(record).__name__):
                name = dataclasses.fields(record)[0].name
                with self.assertRaises(dataclasses.FrozenInstanceError):
                    setattr(record, name, None)
                self.assertFalse(hasattr(record, "__dict__"))
        self.assertEqual(BUILD.PreparationFailure("c").status, "refused")
        self.assertEqual(BUILD.DistributionFailure("c").status, "refused")

    def test_the_product_bound_is_128_mebibytes(self):
        row = {
            "target": "duktape",
            "path": BUILD.TARGETS[0][1] + "/" + BUILD.TARGETS[0][2],
            "sha256": "a" * 64,
            "architectures": ["arm64", "x86_64"],
        }
        others = [
            dict(row, target=label, path=recipe + "/" + relative, bytes=1)
            for label, recipe, relative in BUILD.TARGETS[1:]
        ]
        for size, admitted in (
            (1, True),
            (128 * 1024 * 1024, True),
            (128 * 1024 * 1024 + 1, False),
            (0, False),
        ):
            products = [dict(row, bytes=size), *others]
            with self.subTest(size=size):
                if admitted:
                    self.assertEqual(BUILD.validate_products(products), products)
                else:
                    self.refused(
                        "product_identity",
                        lambda: BUILD.validate_products(products),
                        "Product metadata inventory is not closed or current",
                    )
        self.refused(
            "product_identity",
            lambda: BUILD.validate_products(others),
            "Four actual products are required",
        )

    def test_architecture_output_is_bounded_ascii_naming_both(self):
        padded = b"arm64 x86_64".ljust(1024)
        self.assertEqual(BUILD.architectures(padded), ("arm64", "x86_64"))
        for output, message in (
            (padded + b" ", "Architecture output is not bounded bytes"),
            (b"arm64 x86_64 \xff", "Architecture output is not ASCII"),
            (b"arm64 arm64", "Actual native product lacks exactly two unique architectures"),
        ):
            self.refused("product_architecture", lambda: BUILD.architectures(output), message)

    def test_an_empty_product_is_named(self):
        put(self.base / "empty", b"", 0o755)
        self.refused(
            "product_identity",
            lambda: BUILD.product_snapshot(self.base / "empty", self.base),
            "Native product is empty",
        )


class Staged(OwnedCase):
    """Which bound and which factory check apply to a staged image's inputs."""

    def setUp(self):
        super().setUp()
        self.root = self.base / "root"
        put(self.root / "big", b"x" * (2 * 1024 * 1024 + 1), 0o644)
        self.row = BUILD._ordinary(self.root / "big", self.root, 8 * 1024 * 1024)
        identity = BUILD._directory_identity(self.root.lstat())
        self.snapshot = BUILD.InputSnapshot(self.root, identity, (self.row,))

    def current(self, image):
        with patch.object(BUILD, "_source_factory", lambda: self.factory):
            BUILD._current_build_inputs(self.snapshot, BUILD.time.monotonic() + 60, image)

    def test_only_a_staged_image_admits_its_larger_files(self):
        self.refused("unsafe_path", lambda: self.current(None))
        self.assertEqual(self.factory.calls, [])
        image = object()
        self.current(image)
        self.assertEqual(self.factory.names(), ["current_staged_source"])
        self.assertIs(self.factory.calls[0][1], image)

    def test_the_staged_bound_is_eight_mebibytes(self):
        for size, admitted in ((8 * 1024 * 1024, True), (8 * 1024 * 1024 + 1, False)):
            (self.root / "big").write_bytes(b"x" * size)
            row = BUILD._ordinary(self.root / "big", self.root, 16 * 1024 * 1024)
            self.snapshot = dataclasses.replace(self.snapshot, files=(row,))
            if admitted:
                self.current(object())
            else:
                self.refused("unsafe_path", lambda: self.current(object()))


class SinkCurrency(unittest.TestCase):
    def test_every_retained_product_and_the_sink_are_checked_in_turn(self):
        seen = []
        sink = SimpleNamespace(current=lambda deadline: seen.append(("sink", deadline)))
        with patch.object(BUILD, "current_product", lambda row, root: seen.append((row, root))):
            with patch.object(BUILD, "check_deadline", lambda d: seen.append(("time", d))):
                BUILD._preparation_current(sink, [("a", 1), ("b", 2)], 9)
                BUILD._preparation_current(None, [("c", 3)], 9)
        self.assertEqual(seen, [("a", 1), ("time", 9), ("b", 2), ("time", 9), ("sink", 9)])


if __name__ == "__main__":
    unittest.main()
