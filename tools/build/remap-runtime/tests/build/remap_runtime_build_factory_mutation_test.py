# tools/build/remap-runtime/tests/build/remap_runtime_build_factory_mutation_test.py
"""The pinned source factory and artifact consumer: only captured bytes run.

Covers: SourceFactory, Artifact.
"""

import sys
import unittest
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, put
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import HERE, REPOSITORY

FACTORY = "four_target_owned_source_factory"
ARTIFACT = "four_target_unsigned_artifact"


class SourceFactory(OwnedCase):
    def setUp(self):
        super().setUp()
        patcher = patch.object(BUILD, "_SOURCE_FACTORY", None)
        patcher.start()
        self.addCleanup(patcher.stop)
        previous = sys.modules.pop(FACTORY, None)
        if previous:
            self.addCleanup(sys.modules.__setitem__, FACTORY, previous)

    def test_the_reviewed_factory_is_loaded_once_from_its_own_file(self):
        factory = BUILD._source_factory()
        self.assertIs(sys.modules[FACTORY], factory)
        self.assertEqual(factory.__name__, FACTORY)
        self.assertEqual(
            factory.__file__, str(HERE / "remap-runtime/source/remap_runtime_source.py")
        )
        self.assertTrue(callable(factory.capture_dependencies))
        self.assertIs(BUILD._source_factory(), factory)

    def test_an_unreleased_factory_is_never_loaded(self):
        for pin in (None, "", "g" * 64, "0" * 63):
            with self.subTest(pin=pin), patch.object(BUILD, "SOURCE_FACTORY_SHA256", pin):
                self.refused(
                    "dependency_unreleased",
                    BUILD._source_factory,
                    "The actual complete source factory release is unavailable",
                )
        self.assertNotIn(FACTORY, sys.modules)

    def test_other_bytes_than_the_reviewed_ones_are_never_executed(self):
        with patch.object(BUILD, "SOURCE_FACTORY_SHA256", "0" * 64):
            self.refused(
                "source_identity",
                BUILD._source_factory,
                "The fixed current source factory changed",
            )
        self.assertNotIn(FACTORY, sys.modules)

    def test_a_factory_replaced_while_it_loads_is_not_handed_out(self):
        real = BUILD._ordinary
        reads = []

        def read(path, root, maximum):
            reads.append(path.name)
            row = real(path, root, maximum)
            return row if len(reads) == 1 else BUILD.InputFile(row.path, row.identity, b"other")

        with patch.object(BUILD, "_ordinary", read):
            self.refused(
                "source_identity",
                BUILD._source_factory,
                "The actual source factory changed during loading",
            )
        self.assertEqual(reads, ["remap_runtime_source.py"] * 2)


class Artifact(OwnedCase):
    def setUp(self):
        super().setUp()
        self.root = self.base / "root"
        relative = BUILD.ARTIFACT_RELATIVE
        put(self.root / relative, (REPOSITORY / relative).read_bytes(), 0o644)
        self.expected = {relative: BUILD.ARTIFACT_SHA256}
        previous = sys.modules.get(ARTIFACT)
        sys.modules.pop(ARTIFACT, None)
        if previous:
            self.addCleanup(sys.modules.__setitem__, ARTIFACT, previous)

    def load(self, expected=None):
        deadline = BUILD.time.monotonic() + 60
        snapshot = BUILD.snapshot_inputs(self.root, expected or self.expected, deadline)
        return BUILD._load_artifact(snapshot, deadline)

    def test_the_captured_consumer_is_registered_and_names_its_file(self):
        module = self.load()
        self.assertIs(sys.modules[ARTIFACT], module)
        self.assertEqual(module.__name__, ARTIFACT)
        self.assertEqual(module.__file__, str(self.root / BUILD.ARTIFACT_RELATIVE))

    def test_another_inventory_is_refused_before_it_runs(self):
        put(self.root / "other.py", b"raise SystemExit(5)\n", 0o644)
        digest = BUILD.BASE.digest(b"raise SystemExit(5)\n")
        for expected in ({"other.py": digest}, {**self.expected, "other.py": digest}):
            with self.subTest(count=len(expected)):
                self.refused(
                    "source_identity",
                    lambda: self.load(expected),
                    "The fixed artifact consumer inventory changed",
                )
        self.assertNotIn(ARTIFACT, sys.modules)

    def test_a_consumer_changed_after_its_capture_never_runs(self):
        deadline = BUILD.time.monotonic() + 60
        snapshot = BUILD.snapshot_inputs(self.root, self.expected, deadline)
        (self.root / BUILD.ARTIFACT_RELATIVE).write_bytes(b"raise SystemExit(5)\n")
        with patch("sys.stderr"):
            self.refused("source_identity", lambda: BUILD._load_artifact(snapshot, deadline))
        self.assertNotIn(ARTIFACT, sys.modules)

    def test_a_consumer_changed_while_it_loads_is_refused(self):
        deadline = BUILD.time.monotonic() + 60
        snapshot = BUILD.snapshot_inputs(self.root, self.expected, deadline)
        real = BUILD.importlib.util.module_from_spec

        def changing(specification):
            (self.root / BUILD.ARTIFACT_RELATIVE).write_bytes(b"other")
            return real(specification)

        with patch.object(BUILD.importlib.util, "module_from_spec", changing):
            with patch("sys.stderr"):
                self.refused("source_identity", lambda: BUILD._load_artifact(snapshot, deadline))


if __name__ == "__main__":
    unittest.main()
