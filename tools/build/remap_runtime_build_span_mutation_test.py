# tools/build/remap_runtime_build_span_mutation_test.py
"""What a span may say: closed stages, phases and codes, never a payload.

Covers: Vocabulary, Spans, FactorySpans, Differences.
"""

import contextlib
import io
import json
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, put

STAGES = (
    "inputs products product_capture staged_source pristine_source source_prepare "
    "source_dependencies source_materialize native_dispatch artifact_capture tool_acquisition"
).split()
CODES = (
    "source_identity source_changed dependency_changed inventory unsafe_path owner_path "
    "owner_mode owner_identity tool_unavailable invalid_budget deadline phase_deadline "
    "phase_failed phase_log_limit phase_exit product_identity product_architectures "
    "product_metadata"
).split()
SIGNING = "_sign _verify _x86_64_requirement _arm64_requirement _x86_64_leaf _arm64_leaf".split()
MESSAGES = {
    "Native product changed across a foreign phase": "held_product_changed",
    "Actually opened input differs from selected filesystem incarnation": "opened_incarnation",
    "Retained descriptor or selected input changed during read": "read_currentness",
}


def error(code, message="m"):
    return BUILD.BASE.NativeBuildError(code, message)


class Case(OwnedCase):
    def rows(self):
        text = (self.owner / "owned-compilation-boundaries.jsonl").read_text()
        return [json.loads(line) for line in text.splitlines()]

    def events(self):
        return [
            (row["event"], row["span"], row["parent"], row["stage"], row["phase"], row["code"])
            for row in self.rows()
            if not row["event"].startswith("writer_")
        ]

    def observed(self, body):
        with patch.object(BUILD.os, "fsync", lambda descriptor: None):
            with BUILD._observe_compilation(self.owner) as journal:
                body()
        return journal


class Vocabulary(Case):
    def test_each_known_code_is_repeated_and_nothing_else(self):
        for code in CODES:
            self.assertEqual(BUILD._boundary_code(error(code)), code)
        self.assertEqual(BUILD._boundary_code(error("secret/path")), "other_refusal")
        self.assertEqual(BUILD._boundary_code(error(("source_identity",))), "other_refusal")
        self.assertEqual(BUILD._boundary_code(ValueError("source_identity")), "unexpected")

    def test_every_stage_is_known_and_no_other(self):
        def body():
            for stage in STAGES:
                with BUILD._observe_span(stage):
                    pass

        self.observed(body)
        self.assertEqual([row[3] for row in self.events() if row[0] == "enter"], STAGES)
        for stage in ("compilation", "", None, 1):
            with self.subTest(stage=stage), self.assertRaisesRegex(ValueError, "^stage$"):
                with BUILD._observe_span(stage):
                    pass

    def test_every_native_phase_is_named_and_no_other(self):
        phases = list(BUILD.BASELINE_PHASES)
        phases += [
            label + "_" + step
            for label in ("duktape", "core", "console", "cli")
            for step in ("generate", "build", "architectures")
        ]
        phases += ["signing_identity"]
        phases += [
            "signing_%d_%d%s" % (index, level, suffix)
            for index in range(3)
            for level in range(2)
            for suffix in SIGNING
        ]

        def body():
            for name in phases + ["signing_3_0_sign", "signing_0_2_sign", "rm -rf", None]:
                with BUILD._observe_span("native_dispatch", name):
                    pass

        with patch.object(BUILD._BoundaryJournal, "MAX_EVENTS", 4096):
            self.observed(body)
        seen = [row[4] for row in self.events() if row[0] == "enter"]
        self.assertEqual(seen, phases + ["unclassified"] * 4)

    def test_only_the_three_reviewed_refusals_have_a_cut(self):
        for message, cut in MESSAGES.items():
            self.assertEqual(BUILD._product_refusal_cut(error("source_identity", message)), cut)
        known = next(iter(MESSAGES))

        class Derived(BUILD.BASE.NativeBuildError):
            pass

        two = error("source_identity", known)
        two.args = (known, known)
        for refusal in (
            error("unsafe_path", known),
            error(1, known),
            error("source_identity", "another"),
            error("source_identity", b"bytes"),
            two,
            Derived("source_identity", known),
            ValueError(known),
        ):
            with self.subTest(refusal=refusal):
                self.assertEqual(BUILD._product_refusal_cut(refusal), "")

    def test_the_diagnostic_clock_stays_in_its_range(self):
        for value, admitted in ((0, True), (10**20 - 1, True), (-1, False), (10**20, False)):
            with patch.object(BUILD.time, "perf_counter_ns", lambda: value):
                if admitted:
                    self.assertEqual(BUILD._boundary_clock(), value)
                else:
                    self.assertRaises(BUILD._BoundaryStopped, BUILD._boundary_clock)
        with patch.object(BUILD.time, "perf_counter_ns", lambda: 1.0):
            self.assertRaises(BUILD._BoundaryStopped, BUILD._boundary_clock)


class Spans(Case):
    def test_spans_nest_and_complete_under_their_parent(self):
        def body():
            with BUILD._observe_span("inputs", "version"):
                with BUILD._observe_span("native_dispatch", "version"):
                    pass
            with BUILD._observe_span("inputs"):
                pass

        self.observed(body)
        self.assertEqual(
            self.events(),
            [
                ("enter", 1, 0, "inputs", "", ""),
                ("enter", 2, 1, "native_dispatch", "version", ""),
                ("complete", 2, 1, "native_dispatch", "version", ""),
                ("complete", 1, 0, "inputs", "", ""),
                ("enter", 3, 0, "inputs", "", ""),
                ("complete", 3, 0, "inputs", "", ""),
            ],
        )

    def test_a_refusal_is_recorded_by_code_and_raised_unchanged(self):
        refusal = error("source_identity", "Native product changed across a foreign phase")

        def body():
            for stage in ("products", "inputs"):
                with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
                    with BUILD._observe_span(stage):
                        raise refusal
                self.assertIs(caught.exception, refusal)
            with self.assertRaises(KeyError), BUILD._observe_span("products"):
                raise KeyError("secret")

        journal = self.observed(body)
        self.assertEqual(journal.stack, [])
        self.assertEqual(
            [(row[0], row[1], row[3], row[5]) for row in self.events() if row[0] == "refused"],
            [
                ("refused", 1, "products", "source_identity"),
                ("refused", 1, "products", "held_product_changed"),
                ("refused", 2, "inputs", "source_identity"),
                ("refused", 3, "products", "unexpected"),
            ],
        )

    def test_a_capture_inside_a_product_check_adds_no_span(self):
        def body():
            with BUILD._observe_span("products"):
                with BUILD._observe_span("product_capture"):
                    pass
            with BUILD._observe_span("product_capture"):
                with BUILD._observe_span("products"):
                    pass

        self.observed(body)
        self.assertEqual(
            [row[3] for row in self.events() if row[0] == "enter"],
            ["products", "product_capture", "products"],
        )

    def test_without_a_usable_journal_the_work_runs_unobserved(self):
        ran = []
        with BUILD._observe_span("inputs"):
            ran.append(1)
        self.owner.chmod(0o755)
        with BUILD._observe_compilation(self.owner) as journal:
            with BUILD._observe_span("inputs"):
                ran.append(2)
        self.assertEqual((journal, ran), (None, [1, 2]))
        self.assertEqual(list(self.owner.iterdir()), [])

    def test_the_journal_is_closed_and_released_after_the_compilation(self):
        journal = self.observed(lambda: None)
        self.assertTrue(journal.closed)
        self.assertIsNone(BUILD._BOUNDARY_OBSERVER.get())

    def test_a_clock_lost_on_entry_stops_the_journal_without_stacking(self):
        def body():
            journal = BUILD._BOUNDARY_OBSERVER.get()
            ticks = iter([5, 6, 7, -1])
            with patch.object(BUILD.time, "perf_counter_ns", lambda: next(ticks)):
                with BUILD._observe_span("inputs"):
                    self.assertEqual(journal.stack, [])
            self.assertTrue(journal.disabled)
            with BUILD._observe_span("inputs"):
                pass

        self.observed(body)
        self.assertEqual([row[0] for row in self.events()], ["enter"])

    def test_a_dispatch_span_finishes_exactly_once(self):
        def body():
            with BUILD._observe_span("inputs"):
                first = BUILD._begin_dispatch_span("version")
            second = BUILD._begin_dispatch_span("sdk_path")
            BUILD._finish_dispatch_span(first)
            BUILD._finish_dispatch_span(second, error("phase_exit"))
            for token in (first, object()):
                with self.assertRaisesRegex(ValueError, "^dispatch_span$"):
                    BUILD._finish_dispatch_span(token)

        self.observed(body)
        self.assertEqual(
            [row for row in self.events() if row[3] == "native_dispatch"],
            [
                ("enter", 2, 1, "native_dispatch", "version", ""),
                ("enter", 3, 0, "native_dispatch", "sdk_path", ""),
                ("complete", 2, 1, "native_dispatch", "version", ""),
                ("refused", 3, 0, "native_dispatch", "sdk_path", "phase_exit"),
            ],
        )

    def test_a_dispatch_span_needs_a_known_phase(self):
        for phase in ("other", None):
            with self.assertRaisesRegex(ValueError, "^phase$"):
                BUILD._begin_dispatch_span(phase)
        token = BUILD._begin_dispatch_span("version")
        self.assertFalse(token.entered)
        BUILD._finish_dispatch_span(token)


class FactorySpans(Case):
    OPERATIONS = {
        "current_staged_source": "staged_source",
        "capture_virtual_hid_driver_payload": "staged_source",
        "current_virtual_hid_driver_payload": "staged_source",
        "revalidate_owned_source": "pristine_source",
        "prepare_owned_source": "source_prepare",
        "prepare_sdk_owned_source": "source_prepare",
        "capture_dependencies": "source_dependencies",
    }

    def test_each_factory_operation_is_timed_under_its_stage(self):
        operations = {name: (lambda name=name: name) for name in self.OPERATIONS}
        factory = SimpleNamespace(SourceRefusal=KeyError, **operations, other=lambda: "other")

        def body():
            for name in list(self.OPERATIONS) + ["other"]:
                operation = getattr(factory, name)
                self.assertEqual(BUILD._factory_operation(factory, operation), name)

        with patch.object(BUILD, "_SOURCE_FACTORY", factory):
            self.observed(body)
        self.assertEqual(
            [row[3] for row in self.events() if row[0] == "enter"], list(self.OPERATIONS.values())
        )

    def test_a_stand_in_factory_is_not_timed(self):
        factory = SimpleNamespace(SourceRefusal=KeyError, capture_dependencies=lambda: 1)
        self.observed(lambda: BUILD._factory_operation(factory, factory.capture_dependencies))
        self.assertEqual(self.events(), [])


class Differences(Case):
    def row(self, identity=(1, 2, 3, 4, 5, 6, 7, 8), data=b"d", path="p"):
        return BUILD.InputFile(path, identity, data)

    def test_each_changed_field_is_named_and_only_it(self):
        names = ("dev", "ino", "uid", "mode", "nlink", "size", "mtime", "ctime")
        for index, name in enumerate(names):
            identity = tuple(0 if at == index else at + 1 for at in range(8))
            axes = BUILD._product_difference_axes(self.row(), self.row(identity))
            self.assertEqual(axes, (name,))
        self.assertEqual(BUILD._product_difference_axes(self.row(), self.row()), ())
        self.assertEqual(
            BUILD._product_difference_axes(self.row(), self.row(data=b"e", path="q")),
            ("data", "path"),
        )

    def test_a_row_that_is_not_a_captured_file_names_nothing(self):
        good = self.row((0,) * 8, b"other", "q")
        for bad in (
            None,
            SimpleNamespace(path="p", identity=(1,) * 8, data=b"d"),
            self.row(path=1),
            self.row(identity=[1] * 8),
            self.row(identity=(1,) * 7),
            self.row(identity=(1,) * 9),
            self.row(identity=(1,) * 7 + (True,)),
            self.row(data="d"),
        ):
            with self.subTest(bad=bad):
                self.assertEqual(BUILD._product_difference_axes(bad, good), ())
                self.assertEqual(BUILD._product_difference_axes(good, bad), ())

    def test_the_changed_fields_of_a_replaced_product_join_the_journal(self):
        put(self.base / "root" / "image", b"first", 0o755)
        root = self.base / "root"
        held = BUILD.product_snapshot(root / "image", root)

        def body():
            (root / "image").write_bytes(b"second")
            with contextlib.redirect_stderr(io.StringIO()) as screen:
                self.refused(
                    "source_identity",
                    lambda: BUILD.current_product(held, root),
                    "Native product changed across a foreign phase",
                )
            self.assertIn("retained product changed: image (", screen.getvalue())

        self.observed(body)
        rows = [row for row in self.events() if row[0] == "product_difference"]
        self.assertEqual({(row[1], row[3]) for row in rows}, {(0, "products")})
        self.assertIn("data", [row[5] for row in rows])
        self.assertIn("size", [row[5] for row in rows])

    def test_a_failing_journal_never_adds_a_failure_to_a_changed_product(self):
        root = self.base / "root"
        put(root / "image", b"first", 0o755)
        held = BUILD.product_snapshot(root / "image", root)
        asked = []

        def fail(event, **facts):
            asked.append((event, facts["code"]))
            raise ValueError("the journal failed")

        journal = SimpleNamespace(disabled=False, closed=False, _append=fail)
        (root / "image").write_bytes(b"other")
        changed = BUILD.product_snapshot(root / "image", root)
        token = BUILD._BOUNDARY_OBSERVER.set(journal)
        self.addCleanup(BUILD._BOUNDARY_OBSERVER.reset, token)
        BUILD._observe_product_difference(held, changed)
        self.assertEqual([event for event, _ in asked], ["product_difference"], "it stops there")

    def test_a_replaced_product_is_refused_the_same_without_a_journal(self):
        root = self.base / "root"
        put(root / "image", b"first", 0o755)
        held = BUILD.product_snapshot(root / "image", root)
        (root / "image").write_bytes(b"second")
        with contextlib.redirect_stderr(io.StringIO()) as screen:
            self.refused(
                "source_identity",
                lambda: BUILD.current_product(held, root),
                "Native product changed across a foreign phase",
            )
        self.assertIn("retained product changed: image (", screen.getvalue())
        self.assertFalse((self.owner / "owned-compilation-boundaries.jsonl").exists())

    def test_another_refusal_of_a_held_product_reports_no_change(self):
        root = self.base / "root"
        put(root / "image", b"first", 0o755)
        held = BUILD.product_snapshot(root / "image", root)
        (root / "image").unlink()
        with contextlib.redirect_stderr(io.StringIO()) as screen:
            self.refused(
                "unsafe_path",
                lambda: BUILD.current_product(held, root),
                "Input is unavailable",
            )
        self.assertEqual(screen.getvalue(), "")


if __name__ == "__main__":
    unittest.main()
