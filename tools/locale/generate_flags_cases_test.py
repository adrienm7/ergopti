#!/usr/bin/env python3
# tools/locale/generate_flags_cases_test.py

"""
==============================================================================
MODULE: Flag Icon Generator Cases
DESCRIPTION:
The palette is valid 8-bit color, an unpainted canvas is black, and the script
draws only when it is run, with the repository's own path resolver. The script
runs from a copy in a temporary tree, so nothing shipped is written.
==============================================================================
"""

from __future__ import annotations

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import generate_flags as owner  # noqa: E402
import paths  # noqa: E402

# Where the generator and its path resolver stand in a checkout.
TOOL = HERE.relative_to(paths.REPO_ROOT)
LIB = TOOL.parent / "lib"


class Palette(unittest.TestCase):
    def test_every_color_is_three_bytes(self):
        # Pillow clamps an out-of-range channel, so a typo would draw unnoticed.
        for name, color in owner.COLORS.items():
            with self.subTest(name=name):
                self.assertEqual(len(color), 3)
                self.assertTrue(all(0 <= channel <= 255 for channel in color), color)

    def test_an_unpainted_canvas_is_opaque_black(self):
        image, _draw = owner._new_canvas()
        self.assertEqual((image.mode, image.size), ("RGB", (32, 24)))
        self.assertEqual(image.getcolors(), [(32 * 24, (0, 0, 0))])


class Script(unittest.TestCase):
    """The generator beside a stand-in resolver that points into the sandbox."""

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="flags-script-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.tool = self.root / TOOL
        self.tool.mkdir(parents=True)
        (self.root / LIB).mkdir()
        shutil.copyfile(HERE / "generate_flags.py", self.tool / "generate_flags.py")
        (self.root / LIB / "paths.py").write_text(
            "from pathlib import Path\n"
            "def repo(path_id, *parts):\n"
            f"    return Path({str(self.root / 'out')!r}).joinpath(path_id, *parts)\n",
            encoding="utf-8",
        )
        self.out = self.root / "out" / "site_img" / "flags"

    def python(self, *argv, cwd=None):
        return subprocess.run(
            [sys.executable, *argv],
            cwd=cwd or self.tool,
            capture_output=True,
            text=True,
            check=False,
        )

    def test_running_the_script_writes_the_flags(self):
        result = self.python(str(self.tool / "generate_flags.py"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(list(self.out.glob("*.png"))), len(owner.REGISTRY))
        self.assertEqual(len(list(self.out.glob("*.bmp"))), len(owner.REGISTRY))

    def test_importing_the_module_writes_nothing(self):
        result = self.python("-c", "import generate_flags")
        self.assertEqual((result.returncode, result.stdout), (0, ""), result.stderr)
        self.assertFalse(self.out.exists())

    def test_a_foreign_paths_module_does_not_replace_the_repository_resolver(self):
        elsewhere = self.root / "elsewhere"
        elsewhere.mkdir()
        (elsewhere / "paths.py").write_text("raise SystemExit(7)\n", encoding="utf-8")
        launch = "import runpy, sys; runpy.run_path(sys.argv[1])"
        result = self.python("-c", launch, str(self.tool / "generate_flags.py"), cwd=elsewhere)
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
