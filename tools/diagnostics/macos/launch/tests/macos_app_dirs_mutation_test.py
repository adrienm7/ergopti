#!/usr/bin/env python3
# tools/diagnostics/macos/launch/tests/macos_app_dirs_mutation_test.py
"""Pin every macOS folder the launch diagnostics derive from app_dirs.toml.

The expected values follow the maintainer's declared layout, so a reader that
takes the wrong table, key or name fails here.
"""

import importlib.util
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS

APP = PRODUCTS["app.file_stem"]
SLUG = PRODUCTS["app.folder"]

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

SPEC = importlib.util.spec_from_file_location(
    "macos_app_dirs", Path(__file__).resolve().parents[1] / "macos_app_dirs.py"
)
app_dirs = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(app_dirs)


class AppDirs(unittest.TestCase):
    def test_declared_macos_folders_and_files(self):
        expected = {
            "FOLDER_NAME": APP,
            "XDG_FOLDER_NAME": SLUG,
            "LOGS_RELATIVE": f"Library/Logs/{APP}",
            "LAUNCHER_LOG_NAME": "launcher.log",
            "BOOT_JOURNAL_NAME": "boot_journal.log",
            "CONFIG_RELATIVE": f".config/{SLUG}",
            "PATHS_FILE_RELATIVE": f"Library/Application Support/{APP}/paths.toml",
            "SUPPORT_RELATIVE": f"Library/Application Support/{APP}",
            "CACHE_RELATIVE": f"Library/Caches/{APP}",
        }
        for name, value in expected.items():
            self.assertEqual(getattr(app_dirs, name, None), value, name)

    def test_placeholders_are_replaced_and_empty_folders_refused(self):
        self.assertEqual(
            app_dirs.home_relative(["a", "{app}", "{xdg_app}", "{other}"]),
            f"a/{APP}/{SLUG}/{{other}}",
        )
        with self.assertRaisesRegex(
            ValueError, "^an app_dirs.toml folder needs at least one segment$"
        ):
            app_dirs.home_relative([])


if __name__ == "__main__":
    unittest.main()
