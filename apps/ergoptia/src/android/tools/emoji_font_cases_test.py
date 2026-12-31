# apps/ergoptia/src/android/tools/emoji_font_cases_test.py
"""
==============================================================================
MODULE: Emoji Font Cases
DESCRIPTION:
Runs emoji_font.py over stand-ins of fontTools and HarfBuzz, which no computer of
the project needs otherwise: which drawing a sequence gets, which ones share it, and
what the tables of a font made here hold.

ROOT CAUSE ENCODED:
A phone draws an empty square for a sequence the font does not join, and nothing
of the build says it. The rules and the index of the drawings are held here.
==============================================================================
"""

from __future__ import annotations

import contextlib
import importlib.util
import io
from pathlib import Path
import runpy
import sys
import tempfile
from types import ModuleType, SimpleNamespace
from typing import ClassVar
import unittest
from unittest.mock import patch

SOURCE = Path(__file__).with_name("emoji_font.py")
WAVE, LIGHT, HEART = 0x1F44B, 0x1F3FB, 0x2764
DRAWN, JOINER, SPACE = 0xFE0F, 0x200D, 0x20


class Font(dict):
    """A font: its tables, the order of its glyphs, and what it was saved as."""

    recalcTimestamp = True

    def __init__(self, order=(), tables=None, letters=()):
        super().__init__(tables or {})
        self.order, self.letters = list(order), letters

    def getGlyphOrder(self):
        return self.order

    def getReverseGlyphMap(self):
        return {name: number for number, name in enumerate(self.order)}

    def getBestCmap(self):
        return self.letters

    def save(self, target):
        assert not self.recalcTimestamp, "a date would change the digest of the font"
        Path(target).write_text("saved", encoding="utf8")


class Builder:
    """What a font is built from, by the name of each step."""

    made: ClassVar[list[Builder]] = []

    def __init__(self, units, isTTF):
        self.units, self.isTTF, self.steps = units, isTTF, {}
        self.font = Font(tables={"head": SimpleNamespace(created=9, modified=9)})
        Builder.made.append(self)

    def setupGlyphOrder(self, order):
        self.font.order = order

    def __getattr__(self, name):
        return lambda *given, **named: self.steps.__setitem__(name, named or given[0])

    def setupCharacterMap(self, letters, uvs):
        self.steps["letters"], self.steps["uvs"] = letters, uvs


class Buffer:
    """A text to shape, and the glyphs it became."""

    def add_str(self, text):
        self.text = text

    def guess_segment_properties(self):
        self.guessed = True


def shape(font, buffer):
    """Shape a text as a font of the test says: each glyph with its width."""
    assert buffer.guessed
    glyphs = font.get(buffer.text, [(0, 10)])
    buffer.glyph_infos = [SimpleNamespace(codepoint=glyph) for glyph, _ in glyphs]
    buffer.glyph_positions = [SimpleNamespace(x_advance=width) for _, width in glyphs]


def stand_ins(fonts, shapes):
    """Return the modules the tool imports; fonts and shapes are found by their path."""

    def module(name, **content):
        made = ModuleType(name)
        vars(made).update(content)
        return made

    table = SimpleNamespace
    hb = module(
        "uharfbuzz",
        Font=lambda face: face,
        Face=lambda blob: blob,
        Buffer=Buffer,
        shape=shape,
        Blob=SimpleNamespace(from_file_path=lambda path: shapes[Path(path).name]),
    )
    eblc = module(
        "E_B_L_C_",
        SbitLineMetrics=table,
        Strike=lambda: table(bitmapSizeTable=table(), indexSubTables=[]),
        eblc_index_sub_table_1=lambda data, font: table(),
    )
    cbdt = module("C_B_D_T_", cbdt_bitmap_format_17=lambda data, font: table())
    tables = module("fontTools.ttLib.tables", C_B_D_T_=cbdt, E_B_L_C_=eblc)
    metrics = module("BitmapGlyphMetrics", SmallGlyphMetrics=table)
    lib = module(
        "fontTools.ttLib",
        TTFont=lambda path: fonts[Path(path).name],
        newTable=lambda name: table(name=name),
    )
    return {
        "fontTools": module("fontTools"),
        "fontTools.fontBuilder": module("fontTools.fontBuilder", FontBuilder=Builder),
        "fontTools.ttLib": lib,
        "fontTools.ttLib.tables": tables,
        "fontTools.ttLib.tables.BitmapGlyphMetrics": metrics,
        "uharfbuzz": hb,
    }


def glyphs(**drawings):
    """Return the drawings of a table, by the name of their glyph."""
    return {name: SimpleNamespace(imageData=data) for name, data in drawings.items()}


class EmojiFontCases(unittest.TestCase):
    """The commands of the tool, in a folder of the test."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.fonts, self.shapes = {}, {}
        modules = patch.dict(sys.modules, stand_ins(self.fonts, self.shapes))
        modules.start()
        self.addCleanup(modules.stop)
        Builder.made.clear()
        spec = importlib.util.spec_from_file_location("emoji_font_under_test", SOURCE)
        self.owner = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.owner)

    def sequences(self, *names):
        """Write a list of sequences; its path."""
        file = self.folder / "sequences.txt"
        file.write_text("\n".join(names), encoding="utf8")
        return str(file)

    def drawn(self, **images):
        """Return the pictures a folder of drawings holds, and write these there."""
        folder = self.folder / "drawn"
        folder.mkdir(exist_ok=True)
        for name, image in images.items():
            (folder / f"{name}.png").write_bytes(image)
        return folder

    def test_a_drawing_is_taken_only_when_the_whole_sequence_is_one_glyph(self):
        """A sequence drawn in several pieces, or not at all, has no drawing."""
        wave, light, heart = chr(WAVE), chr(LIGHT), chr(HEART)
        self.fonts["a.ttf"] = Font(
            [".notdef", "wave", "toned", "bare"],
            {"CBDT": SimpleNamespace(strikeData=[glyphs(wave=b"WAVE", toned=b"TONED")])},
        )
        self.shapes["a.ttf"] = {
            # The sign that asks for a drawing takes no room, and counts for nothing.
            wave: [(1, 10), (9, 0)],
            wave + light: [(2, 10)],
            heart + heart: [(1, 10), (1, 10)],
            light: [(3, 10)],
        }
        out = self.drawn()
        names = self.sequences("1f44b", "1f44b-1f3fb", "2764", "2764-2764", "1f3fb")
        self.owner.extract(str(out), names, "a.ttf")
        self.assertEqual(
            {file.name: file.read_bytes() for file in out.iterdir()},
            {"1f44b.png": b"WAVE", "1f44b-1f3fb.png": b"TONED"},
        )

    def test_the_largest_drawings_are_those_of_the_fullest_strike(self):
        """Of several sizes, the one with most glyphs is taken, then the largest."""
        strikes = {
            20: SimpleNamespace(ppem=20, glyphs=glyphs(a=b"small", b=b"small")),
            96: SimpleNamespace(ppem=96, glyphs=glyphs(a=b"large", b=None)),
            160: SimpleNamespace(ppem=160, glyphs=glyphs(a=b"alone")),
        }
        font = Font(tables={"sbix": SimpleNamespace(strikes=strikes)})
        self.assertEqual(self.owner.bitmaps(font), {"a": b"large"})

    def test_coverage_counts_the_sequences_drawn_whole_for_each_font(self):
        """The share the app shows comes from this number."""
        self.shapes["one.ttf"] = {chr(WAVE): [(1, 10)], chr(HEART): [(2, 10)]}
        self.shapes["two.ttf"] = {chr(HEART): [(2, 10)]}
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            names = self.sequences("1f44b", "2764", "1f600")
            self.owner.coverage(names, "one.ttf", "two.ttf")
        self.assertEqual(said.getvalue(), "2\n1\n")

    def test_the_longest_sequences_are_joined_first(self):
        """A short rule before a longer one would leave its end alone on the screen."""
        images = {(WAVE,): b"w", (WAVE, LIGHT): b"t", (WAVE, JOINER, HEART): b"h"}
        singles = [SPACE, JOINER, HEART, LIGHT, WAVE, DRAWN]
        text = self.owner.joins(images, singles)
        rules = [line for line in text.splitlines() if line.startswith("sub ")]
        self.assertEqual(
            rules,
            [
                "sub u2764 uFE0F by u2764;",
                "sub u1F3FB uFE0F by u1F3FB;",
                "sub u1F44B uFE0F by u1F44B;",
                "sub u1F44B u200D u2764 by u1F44B_200D_2764;",
                "sub u1F44B u1F3FB by u1F44B_1F3FB;",
            ],
        )
        self.assertLess(text.index("lookup forms"), text.index("lookup whole"))
        self.assertTrue(text.startswith("languagesystem DFLT dflt;\nfeature ccmp {"))

    def assembled(self):
        """Assemble a font of three drawings; how it was built."""
        side = (96).to_bytes(4, "big")
        head = b"\x89PNG" + bytes(12) + side
        folder = self.drawn(
            **{"2764": head + b"h", "1f44b": head + b"w", "1f44b-1f3fb": head + b"t"}
        )
        target = self.folder / "made.ttf"
        self.owner.assemble(str(folder), str(target), "A style", "A license")
        self.assertEqual(target.read_text(encoding="utf8"), "saved")
        (builder,) = Builder.made
        return builder

    def test_a_font_knows_each_emoji_alone_and_with_the_sign_that_draws_it(self):
        """Android gives an emoji followed by the sign to a font that knows both."""
        builder = self.assembled()
        singles = ["u20", "u200D", "u2764", "uFE0F", "u1F3FB", "u1F44B"]
        self.assertEqual(builder.font.order, [".notdef", *singles, "u1F44B_1F3FB"])
        self.assertEqual(builder.steps["letters"][WAVE], "u1F44B")
        self.assertEqual(
            builder.steps["uvs"], [(point, DRAWN, None) for point in (HEART, LIGHT, WAVE)]
        )
        widths = builder.steps["setupHorizontalMetrics"]
        self.assertEqual([widths["uFE0F"], widths["u200D"]], [(0, 0), (0, 0)])
        self.assertEqual(widths["u1F44B"], (2550, 0))
        names = builder.steps["setupNameTable"]
        self.assertEqual(
            (names["familyName"], names["licenseDescription"]), ("A style", "A license")
        )
        self.assertIn("u1F44B u1F3FB by", builder.steps["addOpenTypeFeatures"])
        head = builder.font["head"]
        self.assertEqual((head.created, head.modified), (0, 0), "the same bytes at any date")

    def test_the_drawings_are_found_by_runs_of_glyphs_that_follow_each_other(self):
        """An index over a gap would give a glyph the drawing of another."""
        font = self.assembled().font
        ((strike,), (data,)) = font["CBLC"].strikes, font["CBDT"].strikeData
        runs = [
            (run.names, run.firstGlyphIndex, run.lastGlyphIndex, run.imageFormat)
            for run in strike.indexSubTables
        ]
        self.assertEqual(runs, [(["u2764"], 3, 3, 17), (["u1F44B", "u1F44B_1F3FB"], 6, 7, 17)])
        size = strike.bitmapSizeTable
        self.assertEqual((size.startGlyphIndex, size.endGlyphIndex, size.bitDepth), (3, 7, 32))
        # 96 points for a width of 2550 in an em of 2048.
        self.assertEqual((size.ppemX, size.ppemY), (77, 77))
        self.assertEqual(
            (size.hori.ascender, size.hori.descender, size.hori.widthMax), (71, -19, 96)
        )
        self.assertEqual(size.vert.minOriginSB, 0)
        self.assertEqual(
            {name: glyph.imageData[-1:] for name, glyph in data.items()},
            {
                "u2764": b"h",
                "u1F44B": b"w",
                "u1F44B_1F3FB": b"t",
            },
        )
        metrics = data["u2764"].metrics
        self.assertEqual((metrics.width, metrics.Advance, metrics.BearingY), (96, 96, 74))
        self.assertEqual((font["CBDT"].version, font["CBLC"].version), (3.0, 3.0))

    def test_a_drawing_of_several_sequences_is_held_once(self):
        """The rule of each still names it; a code point alone keeps its own glyph, which the rules read."""
        wave, toned, hearted = (WAVE,), (WAVE, LIGHT), (WAVE, JOINER, HEART)
        images = {hearted: b"same", toned: b"same", wave: b"wave", (HEART,): b"wave"}
        self.assertEqual(
            self.owner.twins(images),
            {hearted: toned, toned: toned, wave: wave, (HEART,): (HEART,)},
        )
        rules = self.owner.joins(images, [HEART, LIGHT, WAVE])
        self.assertIn("sub u1F44B u200D u2764 by u1F44B_1F3FB;", rules)
        self.assertIn("sub u1F44B u1F3FB by u1F44B_1F3FB;", rules)
        head = b"\x89PNG" + bytes(12) + (96).to_bytes(4, "big")
        same = {"1f44b-1f3fb": head + b"s", "1f44b-200d-2764": head + b"s"}
        folder = self.drawn(**{"1f44b": head + b"w", "2764": head + b"w", **same})
        self.owner.assemble(str(folder), str(self.folder / "made.ttf"), "A style", "A license")
        (builder,) = Builder.made
        (data,) = builder.font["CBDT"].strikeData
        self.assertEqual(sorted(data), ["u1F44B", "u1F44B_1F3FB", "u2764"])
        self.assertNotIn("u1F44B_200D_2764", builder.font.order)

    def test_the_command_gives_its_arguments_to_the_one_it_names(self):
        """make-emoji-fonts.mjs reads what this prints."""
        self.shapes["one.ttf"] = {chr(WAVE): [(1, 10)]}
        said = io.StringIO()
        arguments = [str(SOURCE), "coverage", self.sequences("1f44b"), "one.ttf"]
        with patch.object(sys, "argv", arguments), contextlib.redirect_stdout(said):
            runpy.run_path(str(SOURCE), run_name="__main__")
        self.assertEqual(said.getvalue(), "1\n")
        with patch.object(sys, "argv", [str(SOURCE), "other"]), self.assertRaises(KeyError):
            runpy.run_path(str(SOURCE), run_name="__main__")


if __name__ == "__main__":
    unittest.main()
