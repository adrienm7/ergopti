"""The keylayout entry point imports its own modules before any namesake."""

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from generator_macos_loader import MACOS_ROOT

# Module (below the copied tree) -> the names the entry point takes from it.
OWN_MODULES = {
    "macos/keylayout_generation/bundle_creation": ("create_bundle",),
    "macos/keylayout_generation/keylayout_ansi_creation": ("create_keylayout_ansi",),
    "macos/keylayout_generation/keylayout_correction": ("correct_keylayout",),
    "macos/keylayout_generation/keylayout_plus_creation": ("create_keylayout_plus",),
    "common/utilities/keylayout_extraction": ("extract_version_from_file",),
    "common/utilities/logger": ("get_error_count", "logger", "reset_error_count"),
}
# Namesakes: one folder first on the import path, one inside the generator.
NAMESAKES = {
    "decoy/bundle_creation": ("create_bundle",),
    "macos/keylayout_generation/utilities/keylayout_extraction": ("extract_version_from_file",),
    "macos/keylayout_generation/utilities/logger": (
        "get_error_count",
        "logger",
        "reset_error_count",
    ),
}
RUN = (
    "import runpy, sys; sys.path.insert(0, sys.argv[1]); "
    "found = runpy.run_path(sys.argv[2]); "
    "print(found['create_bundle'], found['extract_version_from_file'], found['logger'])"
)


class ImportPrecedenceTest(unittest.TestCase):
    def test_every_import_comes_from_the_generator_folders(self):
        with tempfile.TemporaryDirectory() as folder:
            top = Path(folder).resolve()
            for modules, origin in ((OWN_MODULES, "own"), (NAMESAKES, "namesake")):
                for module, names in modules.items():
                    path = top / f"{module}.py"
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text(
                        "".join(f"{name} = {origin!r}\n" for name in names), encoding="utf-8"
                    )
                    if path.parent.name == "utilities":
                        (path.parent / "__init__.py").write_text("", encoding="utf-8")
            script = top / "macos" / "generate_keylayouts.py"
            shutil.copyfile(MACOS_ROOT / script.name, script)
            run = subprocess.run(
                [sys.executable, "-I", "-B", "-c", RUN, str(top / "decoy"), str(script)],
                capture_output=True,
                text=True,
                check=True,
            )
            self.assertEqual(run.stdout.split(), ["own", "own", "own"])


if __name__ == "__main__":
    unittest.main()
