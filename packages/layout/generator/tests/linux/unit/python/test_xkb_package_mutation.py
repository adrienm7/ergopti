"""The published Python package: its two functions and the ``ergopti-xkb`` command.

The package is put together here as pyproject.toml lists it, since its module
imports the converter as a sibling and exists nowhere in that shape.
"""

from __future__ import annotations

import importlib
import os
import shutil
import sys
import tempfile
import tomllib
import unittest
from pathlib import Path

from xkb_layout_samples import dead, keylayout, load_generation_module, output, run_captured

PACKAGE_DIR = Path(__file__).resolve().parents[4]
SHARED_DIR = load_generation_module("generate_xkb_files").repo("ergoptia.shared")


class PackageTestCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        owner = tempfile.TemporaryDirectory()
        cls.addClassCleanup(owner.cleanup)
        folder = Path(owner.name)
        listed = tomllib.loads((PACKAGE_DIR / "pyproject.toml").read_text(encoding="utf-8"))
        for name, source in listed["tool"]["ergopti"]["files"].items():
            source = source.replace("{generator}", str(PACKAGE_DIR))
            target = folder / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source.replace("{ergoptia.shared}", str(SHARED_DIR)), target)
        sys.path.insert(0, str(folder))
        try:
            cls.package = importlib.import_module("ergopti.xkb")
        finally:
            sys.path.remove(str(folder))
            for name in [key for key in sys.modules if key.split(".")[0] == "ergopti"]:
                cls.addClassCleanup(sys.modules.pop, name, None)

    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.folder = Path(owner.name)


class FunctionTests(PackageTestCase):
    def test_it_offers_exactly_the_documented_names(self):
        names = {}
        exec("from ergopti.xkb import *", names)
        offered = {"Conversion", "KeylayoutError", "convert", "main", "write"}
        self.assertEqual(set(names) - {"__builtins__"}, offered)

    def test_the_two_swapped_keys_follow_the_convention(self):
        # Code 10 is the key left of 1 on an ISO keyboard and is swapped with 50 by Apple.
        text = keylayout([[output(chr(ord("a") + code % 26)) for code in range(51)]])
        iso = self.package.convert(text, "sample")
        self.assertEqual(
            iso.key_symbols, self.package.convert(text, "sample", None, "iso").key_symbols
        )
        self.assertNotEqual(
            iso.key_symbols, self.package.convert(text, "sample", None, "ansi").key_symbols
        )

    def test_the_shown_name_is_the_id_unless_given(self):
        text = keylayout([[output("a")]])
        self.assertIn('"sample"', self.package.convert(text, "sample").symbols_text)
        named = self.package.convert(text, "sample", "My Layout").symbols_text
        self.assertIn('"My Layout"', named)

    def test_the_written_files_are_the_paths_returned(self):
        result = self.package.convert(keylayout([[output("a")]]), "sample")
        paths = self.package.write(result, str(self.folder), "sample")
        self.assertEqual(sorted(paths), sorted(self.folder.iterdir()))
        self.assertEqual(len(paths), 3)


class CommandTests(PackageTestCase):
    def source(self, name="My-Layout 2.keylayout", text=None):
        path = self.folder / name
        path.write_text(text or keylayout([[output("é")]]), encoding="utf-8")
        return path

    def command(self, *arguments):
        return run_captured(self.package.main, [str(argument) for argument in arguments])

    def test_the_id_comes_from_the_file_name(self):
        out = self.folder / "out"
        code, said, error = self.command(self.source(), "--out", out)
        self.assertEqual((code, error), (0, ""))
        self.assertEqual(sorted(said.splitlines()), sorted(str(path) for path in out.iterdir()))
        symbols = "".join(path.read_text(encoding="utf-8") for path in out.iterdir())
        self.assertIn('"my_layout_2"', symbols)
        self.assertIn("eacute", symbols)

    def test_each_option_reaches_the_conversion(self):
        out = self.folder / "out"
        source = self.source(text=keylayout([[output(chr(97 + code % 26)) for code in range(51)]]))
        written = {}
        for convention in ("iso", "ansi"):
            options = ("--id", "own", "--name", "Shown", "--convention", convention, "--out", out)
            self.assertEqual(self.command(source, *options)[0], 0)
            written[convention] = "".join(
                path.read_text(encoding="utf-8") for path in sorted(out.iterdir())
            )
            self.assertIn('"own"', written[convention])
            self.assertIn('"Shown"', written[convention])
        self.assertNotEqual(written["iso"], written["ansi"])
        self.assertEqual(self.command(source, "--id", "own", "--name", "Shown", "--out", out)[0], 0)
        default = "".join(path.read_text(encoding="utf-8") for path in sorted(out.iterdir()))
        self.assertEqual(default, written["iso"])
        self.assertEqual(self.command(source, "--convention", "other")[0], 2)

    def test_a_refusal_is_one_line_and_an_exit_code(self):
        absent = self.folder / "absent.keylayout"
        code, said, error = self.command(absent, "--out", self.folder)
        self.assertEqual((code, said), (1, ""))
        self.assertRegex(error, r"\Aergopti-xkb: .*absent\.keylayout.*\n\Z")
        code, said, error = self.command(self.source(text="<nothing/>"), "--out", self.folder)
        self.assertEqual((code, said), (1, ""))
        self.assertRegex(error, r"\Aergopti-xkb: \S.*\n\Z")

    def test_the_dead_keys_linux_cannot_hold_are_named(self):
        actions = {
            "one": dead("first"),
            "two": dead("second"),
            "a": {"none": ("a", None), "first": ("1", "first"), "second": ("2", "second")},
        }
        text = keylayout(
            [['action="one"', 'action="two"', 'action="a"']], actions, {"first": "^", "second": "~"}
        )
        code, _, error = self.command(self.source(text=text), "--out", self.folder / "out")
        self.assertEqual(code, 0)
        self.assertEqual(error, "ergopti-xkb: Linux types these dead keys once: first, second\n")

    def test_its_help_describes_each_argument(self):
        code, said, _ = self.command("--help")
        words = " ".join(said.split())
        self.assertEqual(code, 0)
        for text in (
            "usage: ergopti-xkb ",
            "Convert a macOS .keylayout into XKB and XCompose files.",
            "letters, digits and _ (default: from the file's name)",
            "what a desktop shows (default: the id)",
            "folder (default: this one)",
            "[--convention {iso,ansi}]",
        ):
            self.assertIn(text, words)
        self.assertRegex(words, r"keylayout options:")

    def test_without_a_folder_it_writes_here(self):
        source = self.source()
        here = Path.cwd()
        work = self.folder / "work"
        work.mkdir()
        try:
            os.chdir(work)
            code, said, _ = self.command(source)
        finally:
            os.chdir(here)
        self.assertEqual(code, 0)
        self.assertEqual(sorted(said.splitlines()), sorted(path.name for path in work.iterdir()))


if __name__ == "__main__":
    unittest.main()
