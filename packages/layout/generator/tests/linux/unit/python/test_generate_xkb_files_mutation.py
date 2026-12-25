"""Boundary tests of the generator of the shipped XKB files of the layout.

Small bundles in a temporary folder stand for the shipped ones, so the versions,
the names, the files written and what --check compares are pinned without the
real layouts, which the golden test beside the generator replays.
"""

from __future__ import annotations

import json
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Dict, List, Tuple
from unittest import mock

from xkb_layout_samples import GENERATION_DIR, load_generation_module, run_captured

generator = load_generation_module("generate_xkb_files")
MANIFEST_DIR = next(
    parent / "manifest"
    for parent in GENERATION_DIR.parents
    if (parent / "manifest" / "paths.json").is_file()
)
# The layout's own names, defined once with every product name.
LAYOUT_NAMES = json.loads((MANIFEST_DIR / "products.json").read_text(encoding="utf-8"))["products"][
    "layout"
]["current"]
PLAIN = LAYOUT_NAMES["display"]
PLUS = LAYOUT_NAMES["display_plus"]

# The key typing the text of each file is ISO's 10 and ANSI's 50.
KEYLAYOUT = (
    '<keyboard><layout first="0" mapSet="s" modifiers="m"/><modifierMap id="m"/>'
    '<keyMapSet id="s"><keyMap index="0"><key code="10" output="★"/><key code="50" output="%s"/>'
    "</keyMap></keyMapSet></keyboard>"
)


class GeneratorCase(unittest.TestCase):
    """Two bundles, a foreign folder, and the tables the generator reads."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.linux = self.folder / "linux"
        self.bundles = self.folder / "bundles"
        keycodes = self.folder / "keycodes.json"
        keycodes.write_text(
            json.dumps(
                {
                    "conventions": ["iso", "ansi"],
                    "keys": [{"xkb": "TLDE", "mac": {"iso": 10, "ansi": 50}}],
                }
            ),
            encoding="utf-8",
        )
        index = self.folder / "index.json"
        hinted = {"id": "ergopti", "xkb": {"keysym_overrides": [["★", "Find"]]}}
        index.write_text(json.dumps({"layouts": [{"id": "x"}, hinted]}), encoding="utf-8")
        self.add_bundle("Ergopti_v10.0.3.bundle", "Ergopti_v10.0.3")
        self.add_bundle(
            "Ergopti_v2.12.0.bundle",
            "Ergopti_v2.12.0_plus",
            "Ergopti_v2.12.0",
            "Ergopti_v2.12.0_plus_plus",
            "Ergopti_v2.12.0_plus_plus_ansi",
        )
        self.add_bundle("Other_v1.0.0.bundle", "Other")
        for name, value in (
            ("LINUX_DIR", self.linux),
            ("BUNDLES_DIR", self.bundles),
            ("KEYCODES_PATH", keycodes),
            ("REGISTRY_INDEX_PATH", index),
        ):
            patcher = mock.patch.object(generator, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def add_bundle(self, name: str, *stems: str) -> None:
        resources = self.bundles / name / "Contents" / "Resources"
        resources.mkdir(parents=True)
        (resources / "notes.txt").write_text("not a layout", encoding="utf-8")
        for stem in stems:
            path = resources / (stem + ".keylayout")
            path.write_text(KEYLAYOUT % "é", encoding="utf-8")

    def run_main(self, *arguments: str) -> Tuple[int, str, str]:
        return run_captured(generator.main, list(arguments))

    def files(self) -> Dict[str, str]:
        return {
            path.relative_to(self.linux).as_posix(): path.read_text(encoding="utf-8")
            for path in self.linux.rglob("*")
            if path.is_file()
        }


# ==============================
# ===== Names and versions =====
# ==============================


class NameTests(GeneratorCase):
    def test_a_version_is_read_from_the_whole_bundle_name(self):
        self.assertEqual(
            generator.bundle_version(Path("/x/Ergopti_v12.34.56.bundle")), (12, 34, 56)
        )
        for name in (
            "Ergopti_v1.2.bundle",
            "Ergopti_v1.2.3.bundle.zip",
            "My_Ergopti_v1.2.3.bundle",
            "Ergopti_v1.2.3_bundle",
            "Ergopti_v1x2.3.bundle",
            "Ergopti_v1.2x3.bundle",
        ):
            with self.subTest(name):
                with self.assertRaises(ValueError) as caught:
                    generator.bundle_version(Path("/x") / name)
                self.assertEqual(str(caught.exception), "not an %s bundle: %s" % (PLAIN, name))

    def test_only_ergopti_bundles_are_listed_oldest_first(self):
        self.assertEqual(
            generator.list_bundles(),
            [self.bundles / "Ergopti_v2.12.0.bundle", self.bundles / "Ergopti_v10.0.3.bundle"],
            "versions compare as numbers: 2 is older than 10",
        )

    def test_each_variant_has_its_label(self):
        cases = {
            "Ergopti_v2_2_1": "Français — %s v1.20.3" % PLAIN,
            "Ergopti_ansi": "Français — %s v1.20.3" % PLAIN,
            "Ergopti_plus": "Français — %s v1.20.3" % PLUS,
            "Ergopti_PLUS_ansi": "Français — %s v1.20.3" % PLUS,
            "Ergopti_plus_plus": "Français — %s+ v1.20.3" % PLUS,
            "Ergopti_Plus_Plus": "Français — %s+ v1.20.3" % PLUS,
            "Ergopti_plus_plus_ansi": "Français — %s v1.20.3" % PLUS,
        }
        for stem, name in cases.items():
            with self.subTest(stem):
                self.assertEqual(generator.display_name(stem, (1, 20, 3)), name)

    def test_a_version_has_its_folder(self):
        self.assertEqual(
            generator.output_dir(self.bundles / "Ergopti_v2.12.0.bundle"), self.linux / "v2_12_0"
        )


# ================================
# ===== Conversion and check =====
# ================================


class ConversionTests(GeneratorCase):
    def test_a_bundle_gives_its_variants_without_the_frozen_ones(self):
        results = generator.convert_bundle(self.bundles / "Ergopti_v2.12.0.bundle")
        self.assertEqual(list(results), ["Ergopti_v2_12_0", "Ergopti_v2_12_0_plus"])
        plus = results["Ergopti_v2_12_0_plus"]
        self.assertIn('xkb_symbols "Ergopti_v2_12_0_plus" {', plus.symbols_text)
        self.assertIn('name[Group1] = "Français — %s v2.12.0";' % PLUS, plus.symbols_text)
        self.assertEqual(
            plus.key_symbols, {"TLDE": ["Find"] * 7}, "ISO numbering, with the registry's keysym"
        )

    def test_a_frozen_file_does_not_hide_the_variants_after_it(self):
        self.add_bundle(
            "Ergopti_v3.0.0.bundle", "Ergopti_v3.0.0_plus_plus", "Ergopti_v3.0.0_standard"
        )
        results = generator.convert_bundle(self.bundles / "Ergopti_v3.0.0.bundle")
        self.assertEqual(list(results), ["Ergopti_v3_0_0_standard"])

    def test_the_help_says_what_the_script_and_its_option_do(self):
        # argparse wraps its help at the width of the terminal.
        with mock.patch.dict("os.environ", {"COLUMNS": "200"}):
            code, stdout, _stderr = self.run_main("--help")
        self.assertEqual(code, 0)
        self.assertIn("\nRegenerate the shipped %s XKB files" % PLAIN, stdout)
        self.assertRegex(stdout, r"--check\s+compare instead of writing\n")

    def test_writing_prints_every_file_and_leaves_them_in_their_version_folder(self):
        code, stdout, stderr = self.run_main()
        self.assertEqual((code, stderr), (0, ""))
        expected: List[str] = []
        for folder, stems in (
            ("v2_12_0", ["Ergopti_v2_12_0", "Ergopti_v2_12_0_plus"]),
            ("v10_0_3", ["Ergopti_v10_0_3"]),
        ):
            for stem in stems:
                for name in (stem + ".xkb", stem + ".XCompose", "xkb_types.txt"):
                    expected.append("%s/%s" % (folder, name))
        self.assertEqual(stdout.splitlines(), [str(self.linux / name) for name in expected])
        written = self.files()
        self.assertEqual(sorted(written), sorted(set(expected)))
        self.assertIn('"Ergopti_v10_0_3"', written["v10_0_3/Ergopti_v10_0_3.xkb"])
        self.assertIn('<Find> : "★"', written["v10_0_3/Ergopti_v10_0_3.XCompose"])

    def test_check_accepts_what_was_written_and_changes_nothing(self):
        self.run_main()
        before = self.files()
        self.assertEqual(self.run_main("--check"), (0, "", ""))
        self.assertEqual(self.files(), before)

    def test_check_names_each_changed_or_missing_file(self):
        self.run_main()
        folder = self.linux / "v2_12_0"
        changed = folder / "Ergopti_v2_12_0.XCompose"
        changed.write_text("other", encoding="utf-8")
        missing = folder / "Ergopti_v2_12_0_plus.xkb"
        missing.unlink()
        expected = "out of date: %s\nout of date: %s\n" % (changed, missing)
        self.assertEqual(self.run_main("--check"), (1, "", expected))
        self.assertEqual(changed.read_text(encoding="utf-8"), "other")
        self.assertFalse(missing.exists())

    def test_check_skips_a_version_that_ships_no_folder(self):
        self.run_main()
        folder = self.linux / "v2_12_0"
        for path in folder.iterdir():
            path.unlink()
        folder.rmdir()
        broken = self.linux / "v10_0_3" / "Ergopti_v10_0_3.xkb"
        broken.unlink()
        code, stdout, stderr = self.run_main("--check")
        self.assertEqual((code, stdout), (1, ""), "the next version is still compared")
        self.assertEqual(stderr, "out of date: %s\n" % broken)
        self.assertFalse(folder.exists())


class ShippedBundleTests(unittest.TestCase):
    def test_the_repository_bundles_convert_with_the_repository_tables(self):
        bundles = generator.list_bundles()
        self.assertGreaterEqual(len(bundles), 2)
        for stem, result in generator.convert_bundle(bundles[-1]).items():
            with self.subTest(stem):
                shipped = generator.output_dir(bundles[-1]) / (stem + ".xkb")
                self.assertEqual(shipped.read_text(encoding="utf-8"), result.symbols_text)

    def test_the_script_run_from_anywhere_finds_its_modules_and_checks_the_repository(self):
        # Only the interpreter's own folders stay importable, as from another cwd.
        root = MANIFEST_DIR.parent
        outside = [
            entry
            for entry in sys.path
            if entry and Path(entry).resolve() != root and root not in Path(entry).resolve().parents
        ]
        loaded = {
            name: module
            for name, module in sys.modules.items()
            if name != "keylayout_to_xkb" and name.split(".")[0] != "tools"
        }
        script = str(GENERATION_DIR / "generate_xkb_files.py")
        with (
            mock.patch.object(sys, "path", outside),
            mock.patch.object(sys, "argv", [script, "--check"]),
            mock.patch.dict(sys.modules, loaded, clear=True),
        ):
            found = run_captured(runpy.run_path, script, None, "__main__")
        self.assertEqual(found, (0, "", ""))


if __name__ == "__main__":
    unittest.main()
