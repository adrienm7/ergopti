#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_engine_paths_mutation_test.py
"""Load the engine paths from a temporary declaration, whatever the engine is named."""

import json
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS.parent / "lib" / "_generated"))
import repo_paths  # noqa: E402  (the generated path projection)

DECLARED = {"app": {"engine_bundle": "Fixture.app", "engine_executable": "FixtureRunner"}}


class DeclaredEngine(unittest.TestCase):
    def load(self):
        """Run the module against a repository holding only the declaration."""
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            declaration = root / repo_paths.rel(
                "ergoptia.shared", "core/text/data/identifiers.json"
            )
            declaration.parent.mkdir(parents=True)
            declaration.write_text(json.dumps(DECLARED), encoding="utf-8")
            with (
                mock.patch.object(repo_paths, "repo_root", lambda: root),
                mock.patch.object(sys, "path", list(sys.path)),
            ):
                return runpy.run_path(str(DIAGNOSTICS / "macos/launch/macos_engine.py"))

    def test_bundle_and_executable_follow_the_declaration(self):
        engine = self.load()
        app = Path("/Applications/Any.app")
        bundle = app / "Contents/Frameworks/Fixture.app"
        self.assertEqual(engine["EXECUTABLE_NAME"], "FixtureRunner")
        self.assertEqual(engine["BUNDLE_RELATIVE"], "Contents/Frameworks/Fixture.app")
        self.assertEqual(engine["engine_bundle"](app), bundle)
        self.assertEqual(engine["engine_executable"](app), bundle / "Contents/MacOS/FixtureRunner")

    def test_the_generated_projection_wins_over_a_same_named_module(self):
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, "repo_paths.py").write_text("raise RuntimeError('decoy')\n")
            with mock.patch.dict(sys.modules):
                del sys.modules["repo_paths"]
                # Imported afresh, the module name must resolve to the projection.
                with mock.patch.object(sys, "path", [folder, *sys.path]):
                    loaded = runpy.run_path(str(DIAGNOSTICS / "macos/launch/macos_engine.py"))
        self.assertTrue(loaded["EXECUTABLE_NAME"])


if __name__ == "__main__":
    unittest.main()
