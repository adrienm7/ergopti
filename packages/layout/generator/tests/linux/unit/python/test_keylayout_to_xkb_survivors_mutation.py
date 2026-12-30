"""Boundary tests of the XKB converter: empty results, comments, shadowing.

Each test states one rule on a layout of a few keys. The last class runs the
bundle script beside modules of the same names, which must not replace its own.
"""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from xkb_layout_samples import (
    GENERATION_DIR,
    action,
    convert,
    converter,
    dead,
    keylayout,
    output,
)


class EmptyResultTests(unittest.TestCase):
    def test_a_fresh_result_holds_nothing_and_writes_empty_files(self):
        result = converter.Conversion()
        self.assertEqual(
            (result.borrowed, result.dead_triggers, result.dead_sequences, result.unplaced),
            ({}, {}, {}, []),
        )
        with tempfile.TemporaryDirectory() as folder:
            symbols, compose, _types = converter.write_package(result, Path(folder), "empty")
            self.assertEqual((symbols.read_bytes(), compose.read_bytes()), (b"", b""))


class CommentTests(unittest.TestCase):
    def test_a_comment_leaves_nothing_behind_even_inside_a_tag(self):
        result = convert([['output="a"<!-- note -->']])
        self.assertEqual(result.key_symbols["AC01"][0], "a")


class IntegerTests(unittest.TestCase):
    def test_a_key_code_may_be_written_in_hexadecimal(self):
        text = keylayout([[output("a")]])
        for written in ("0x1A", "0X1a", "26"):
            with self.subTest(written):
                layout = converter.parse_keylayout(text.replace('code="0"', 'code="%s"' % written))
                self.assertEqual(converter.unplaced_codes(layout, []), [26])


class TerminatorLessStateTests(unittest.TestCase):
    """A state without a terminator types nothing on its own, never a word."""

    WORDS = ("none", "state", "mutated")

    def test_its_dead_key_never_takes_the_keysym_of_a_typed_word(self):
        for word in self.WORDS:
            with self.subTest(word):
                hints = converter.XkbHints(keysym_overrides=[(word, "Find")])
                result = convert([[output(word), action("d")]], {"d": dead("x")}, hints=hints)
                self.assertNotEqual(result.dead_triggers["x"], "Find")

    def test_it_hides_no_compose_line_of_a_word_sharing_a_dead_keysym(self):
        for word in self.WORDS:
            with self.subTest(word):
                hints = converter.XkbHints(keysym_overrides=[(word, "dead_circumflex")])
                result = convert(
                    [[action("c"), action("d")]],
                    {"c": dead("circ"), "d": dead("x")},
                    {"circ": "^"},
                    hints=hints,
                )
                self.assertIn('<dead_circumflex> : "%s"' % word, result.compose_text)


class UnplacedActionTests(unittest.TestCase):
    def test_an_unplaced_action_key_is_reported_whatever_the_action_is_named(self):
        for name in ("", "&#9;"):
            with self.subTest(repr(name)):
                layout = converter.parse_keylayout(keylayout([[action(name)]]))
                self.assertEqual(converter.unplaced_codes(layout, []), [0])


class ShadowedSequenceTests(unittest.TestCase):
    def test_a_shadowed_sequence_ending_in_no_dead_trigger_is_avoided(self):
        # The locale extends <dead_acute> <dead_circumflex>, and here the second
        # keysym is what a plain key types: no dead key of the layout sends it.
        hints = converter.XkbHints(keysym_overrides=[("x", "dead_circumflex")])
        result = convert(
            [[action("d"), action("x")]],
            {"d": dead("s"), "x": {"none": ("x", None), "s": ("y", None)}},
            {"s": "´"},
            hints=hints,
        )
        self.assertNotEqual(result.dead_triggers["s"], "dead_acute")
        self.assertNotIn("<dead_acute>", result.compose_text)


# Runs a script with a folder of namesake modules first on the import path.
_RUN = (
    "import runpy, sys; sys.path.insert(0, sys.argv[1]); "
    "found = runpy.run_path(sys.argv[2]); "
    "print(found['keylayout_to_xkb'].ORIGIN); print(found['LINUX_DIR'])"
)


# The import contract of the script, rebuilt in a throwaway tree: the marker file
# that names a repository root and the package its path resolver is imported from.
MARKER_FOLDER, MARKER_NAME = "manifest", "paths.json"
PACKAGE = "tools"
SUBPACKAGE = "lib"


class ScriptImportTests(unittest.TestCase):
    def test_the_script_prefers_its_sibling_and_the_root_path_resolver(self):
        with tempfile.TemporaryDirectory() as folder:
            top = Path(folder).resolve()
            root = top / "root"
            scripts = root / "beside"
            self._write(root / MARKER_FOLDER / MARKER_NAME, "{}")
            for base, origin in ((root, "root"), (scripts, "beside")):
                package = base / PACKAGE
                library = package / SUBPACKAGE
                self._write(package / "__init__.py", "")
                self._write(library / "__init__.py", "")
                self._write(library / "paths.py", "def repo(*parts):\n    return %r\n" % origin)
            for base, origin in ((scripts, "sibling"), (top / "decoy", "decoy")):
                self._write(base / "keylayout_to_xkb.py", "ORIGIN = %r\n" % origin)
            script = scripts / "generate_xkb_files.py"
            shutil.copyfile(GENERATION_DIR / script.name, script)
            run = subprocess.run(
                [sys.executable, "-I", "-B", "-c", _RUN, str(top / "decoy"), str(script)],
                capture_output=True,
                text=True,
                check=True,
            )
            self.assertEqual(run.stdout.split(), ["sibling", "root"])

    @staticmethod
    def _write(path: Path, content: str) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")


if __name__ == "__main__":
    unittest.main()
