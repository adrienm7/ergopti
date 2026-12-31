# tools/build/remap-runtime/tests/build/remap_runtime_build_custody_mutation_test.py
"""Who the identities come from, which outputs are retained, what is ready.

Covers: ReviewedProvider, FactoryProvider, Generated, Ready.
"""

import unittest
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, Refusal, put
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import HERE, REPOSITORY

PROVIDER = (HERE / "remap-runtime/remap_runtime_patch.py").relative_to(REPOSITORY).as_posix()


class Case(OwnedCase):
    def setUp(self):
        super().setUp()
        patcher = patch.object(BUILD, "_source_factory", lambda: self.factory)
        patcher.start()
        self.addCleanup(patcher.stop)


class ReviewedProvider(OwnedCase):
    def test_the_reviewed_identifiers_are_a_private_copy(self):
        first = BUILD._identifiers()
        self.assertEqual(sorted(first)[:1], ["cli"])
        first["core"] = "changed"
        self.assertNotEqual(BUILD._identifiers()["core"], "changed")

    def test_other_provider_bytes_are_never_executed(self):
        with patch.object(BUILD, "_READ_REGULAR", lambda path: b"raise SystemExit(3)\n"):
            self.refused(
                "source_identity",
                BUILD._identifiers,
                "Reviewed single identity provider changed",
            )

    def test_a_provider_replaced_while_it_loads_is_refused(self):
        real = BUILD._READ_REGULAR
        reads = []

        def read(path):
            reads.append(path.name)
            return real(path) if len(reads) == 1 else real(path) + b"# edited\n"

        with patch.object(BUILD, "_READ_REGULAR", read):
            self.refused(
                "source_identity",
                BUILD._identifiers,
                "Identity provider changed during load",
            )
        self.assertEqual(reads, ["remap_runtime_patch.py"] * 2)


class FactoryProvider(Case):
    def setUp(self):
        super().setUp()
        self.row = SimpleNamespace(path=PROVIDER)
        self.rows = [SimpleNamespace(path=PROVIDER + ".other"), self.row]
        self.factory.answers["capture_dependencies"] = lambda: list(self.rows)
        provider = SimpleNamespace(OWNED_PRODUCT_IDENTIFIERS={"core": "owned.core"})
        self.factory.answers["load_fixed"] = provider

    def identifiers(self, seconds=60):
        return BUILD._identifiers(str(self.base), BUILD.time.monotonic() + seconds)

    def test_the_captured_provider_row_is_the_one_loaded(self):
        self.assertEqual(self.identifiers(), {"core": "owned.core"})
        self.assertEqual(
            self.factory.names(), ["capture_dependencies", "load_fixed", "capture_dependencies"]
        )
        self.assertEqual(self.factory.calls[0][1], self.base)
        self.assertEqual(self.factory.calls[1][1:], ("four_target_actual_owned_identity", self.row))

    def test_the_provider_must_be_listed_exactly_once(self):
        for rows in ([], [self.row, self.row]):
            with self.subTest(count=len(rows)):
                self.rows = rows
                self.refused(
                    "source_identity",
                    self.identifiers,
                    "Actual fixed identity provider is absent",
                )
        self.assertNotIn("load_fixed", self.factory.names())

    def test_dependencies_changed_while_loading_are_refused(self):
        self.factory.hooks["load_fixed"] = lambda: self.rows.pop(0)
        self.refused(
            "source_identity",
            self.identifiers,
            "Actual fixed identity provider changed across loading",
        )

    def test_an_expired_deadline_is_refused(self):
        self.refused("phase_deadline", lambda: self.identifiers(-1))


class Generated(Case):
    def setUp(self):
        super().setUp()
        self.root = self.base / "image"
        put(self.root / "original", b"tracked", 0o644)
        self.outputs = []
        for number in range(12):
            name = "version/%02d.txt" % number
            put(self.root / name, b"version %d" % number, 0o644)
            self.outputs.append((name, b"version %d" % number))
        original = BUILD._ordinary(self.root / "original", self.root, 64)
        self.image = SimpleNamespace(
            root=self.root,
            root_identity=BUILD._directory_identity(self.root.lstat()),
            files=[original],
        )
        self.factory.answers["expected_generated_outputs"] = lambda: list(self.outputs)

    def capture(self):
        return BUILD.capture_generated_inputs(self.image, BUILD.time.monotonic() + 60)

    def test_the_tracked_files_and_the_twelve_outputs_are_retained(self):
        snapshot = self.capture()
        self.assertEqual(
            [row.path for row in snapshot.files],
            ["original"] + [name for name, _ in self.outputs],
        )
        self.assertEqual([row.data for row in snapshot.files[1:]], [d for _, d in self.outputs])
        self.assertEqual(
            (snapshot.root, snapshot.root_identity), (self.root, self.image.root_identity)
        )
        self.assertEqual(snapshot.files[0], self.image.files[0])

    def test_an_output_that_is_not_its_template_is_refused(self):
        (self.root / "version/03.txt").write_bytes(b"version X")
        self.refused(
            "source_identity",
            self.capture,
            "An actual version output differs from its retained template",
        )

    def test_exactly_twelve_outputs_exist(self):
        for count in (11, 13):
            with self.subTest(count=count):
                self.outputs = (self.outputs + self.outputs)[:count]
                self.refused(
                    "source_identity", self.capture, "Actual version outputs are incomplete"
                )

    def test_a_staged_image_the_factory_refuses_keeps_its_code(self):
        def refuse():
            raise Refusal("source_changed")

        self.factory.hooks["current_staged_source"] = refuse
        self.refused("source_changed", self.capture, "The fixed actual source operation refused")

    def test_the_image_is_checked_before_and_after_the_reads(self):
        self.capture()
        self.assertEqual(
            self.factory.names(),
            ["current_staged_source", "expected_generated_outputs"] + ["current_staged_source"] * 2,
        )

    def test_a_tracked_file_changed_since_the_image_is_refused(self):
        (self.root / "original").write_bytes(b"other")
        self.refused("source_identity", self.capture, "Retained source changed")


class Ready(Case):
    def ready(self, seconds=300):
        return BUILD.dependency_ready(str(self.base), self.owner, seconds)

    def test_both_dependency_sets_are_captured_under_one_deadline(self):
        self.assertIs(self.ready(), self.factory)
        self.assertEqual(self.factory.names(), ["capture_dependencies", "capture_vhd_dependencies"])
        for _, repository, deadline in self.factory.calls:
            self.assertEqual(repository, self.base)
            self.near(deadline, 300)
        self.assertEqual(self.factory.calls[0][2], self.factory.calls[1][2])

    def test_only_the_calibration_budget_is_admitted(self):
        for seconds in (299, 301, 3600, 300.0, True, None):
            with self.subTest(seconds=seconds):
                self.refused(
                    "invalid_budget",
                    lambda: self.ready(seconds),
                    "Owned calibration requires 300 seconds",
                )
        self.assertEqual(self.factory.calls, [])

    def test_the_owner_is_private(self):
        self.owner.chmod(0o755)
        self.refused("owner_mode", self.ready)
        self.assertEqual(self.factory.calls, [])

    def test_a_capture_that_outlasts_the_deadline_is_refused(self):
        real = BUILD.time.monotonic
        late = []

        def later():
            return real() + (301 if late else 0)

        self.factory.hooks["capture_vhd_dependencies"] = lambda: late.append(True)
        with patch.object(BUILD.time, "monotonic", later):
            self.refused("phase_deadline", self.ready)


if __name__ == "__main__":
    unittest.main()
