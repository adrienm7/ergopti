#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_engine_mutation_test.py
"""Pin where the embedded engine lives inside a built application."""

import importlib.util
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS

APP = PRODUCTS["app.file_stem"]

SPEC = importlib.util.spec_from_file_location(
    "macos_engine", Path(__file__).resolve().parents[1] / "macos_engine.py"
)
engine = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(engine)


class EnginePaths(unittest.TestCase):
    def test_bundle_and_executable_of_a_built_application(self):
        app = Path(f"/Applications/{APP}.app")
        bundle = f"/Applications/{APP}.app/Contents/Frameworks/{APP}Engine.app"
        self.assertEqual(engine.EXECUTABLE_NAME, f"{APP}Engine")
        self.assertEqual(engine.BUNDLE_RELATIVE, f"Contents/Frameworks/{APP}Engine.app")
        self.assertEqual(engine.engine_bundle(app), Path(bundle))
        self.assertEqual(
            engine.engine_executable(app), Path(bundle + f"/Contents/MacOS/{APP}Engine")
        )


if __name__ == "__main__":
    unittest.main()
