# apps/ergoptia/src/android/tools/emoji_font_tables_test.py
"""
==============================================================================
MODULE: Emoji Font Tables
DESCRIPTION:
Runs emoji_font.py over the stand-ins of emoji_font_cases_test.py and holds what no
drawing shows: the measures of a line, the form of each table and its rules, and the
command each word of make-emoji-fonts.mjs starts.

ROOT CAUSE ENCODED:
Android refuses a font with one wrong number and draws its own emojis: the style the
user chose is not there, and nothing says why. A line higher than that of the phone's
own font moves the text at each emoji.
==============================================================================
"""

from __future__ import annotations

import contextlib
import io
from pathlib import Path
import runpy
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import emoji_font_cases_test as cases  # noqa: E402

WAVE, LIGHT = cases.WAVE, cases.LIGHT
SIDE = 96


class Made:
    """An object of a stand-in, with what it was made from."""

    def __init__(self, data, font):
        self.data, self.font = data, font


class EmojiFontTables(unittest.TestCase):
    """The tables of a font of two drawings."""

    setUp = cases.EmojiFontCases.setUp
    sequences = cases.EmojiFontCases.sequences
    drawn = cases.EmojiFontCases.drawn

    def picture(self, end):
        """A drawing, as the head of its PNG says its side."""
        return b"\x89PNG" + bytes(12) + SIDE.to_bytes(4, "big") + end

    def assembled(self):
        """The font of a hand and of its skin tone; how it was built."""
        self.owner.eblc.eblc_index_sub_table_1 = Made
        self.owner.cbdt.cbdt_bitmap_format_17 = Made
        folder = self.drawn(**{"1f44b": self.picture(b"w"), "1f44b-1f3fb": self.picture(b"t")})
        self.owner.assemble(str(folder), str(self.folder / "made.ttf"), "A style", "A license")
        (builder,) = cases.Builder.made
        return builder

    def test_a_line_is_as_high_as_that_of_the_font_of_android(self):
        """The measures are those of Noto Color Emoji, in each table that says them."""
        builder = self.assembled()
        self.assertEqual((builder.units, builder.isTTF), (2048, True))
        self.assertEqual(builder.steps["setupHorizontalHeader"], {"ascent": 1900, "descent": -500})
        self.assertEqual(
            builder.steps["setupOS2"],
            {
                "sTypoAscender": 1900,
                "sTypoDescender": -500,
                "sTypoLineGap": 0,
                "usWinAscent": 1900,
                "usWinDescent": 500,
                "fsType": 0,
            },
        )

    def test_a_font_names_its_style_and_keeps_no_name_of_glyph(self):
        """The names of the glyphs would weigh more than their rules."""
        builder = self.assembled()
        self.assertEqual(
            builder.steps["setupNameTable"],
            {"familyName": "A style", "styleName": "Regular", "licenseDescription": "A license"},
        )
        self.assertEqual(builder.steps["setupPost"], {"keepGlyphNames": False})

    def test_the_drawings_are_in_the_one_form_android_reads(self):
        """Colors of 32 bits, small measures across, and PNG as they are."""
        font = self.assembled().font
        self.assertEqual((font["CBDT"].name, font["CBLC"].name), ("CBDT", "CBLC"))
        ((strike,), (data,)) = font["CBLC"].strikes, font["CBDT"].strikeData
        size = strike.bitmapSizeTable
        self.assertEqual((size.bitDepth, size.flags, size.colorRef), (32, 1, 0))
        (run,) = strike.indexSubTables
        self.assertEqual((run.data, run.indexFormat, run.imageFormat), (b"", 1, 17))
        for drawing in data.values():
            self.assertEqual((drawing.data, drawing.metrics.BearingX), (b"", 0))

    def test_the_rules_are_written_as_the_compiler_reads_them(self):
        """Each rule has its line, and each group its name at both ends."""
        self.assertEqual(
            self.owner.joins({(WAVE, LIGHT): b""}, [LIGHT, WAVE]).split("\n"),
            [
                "languagesystem DFLT dflt;",
                "feature ccmp {",
                "lookup forms {",
                "sub u1F3FB uFE0F by u1F3FB;",
                "sub u1F44B uFE0F by u1F44B;",
                "} forms;",
                "lookup whole {",
                "sub u1F44B u1F3FB by u1F44B_1F3FB;",
                "} whole;",
                "} ccmp;",
            ],
        )

    def test_a_glyph_of_the_least_width_is_still_a_drawing(self):
        """Only what takes no room at all is left out."""
        self.shapes["one.ttf"] = {chr(WAVE): [(1, 1)]}
        self.assertEqual(self.owner.shaped(self.owner.opened("one.ttf"), chr(WAVE)), 1)

    def run_as(self, *arguments):
        """Start the tool as make-emoji-fonts.mjs does."""
        with patch.object(sys, "argv", [str(cases.SOURCE), *map(str, arguments)]):
            runpy.run_path(str(cases.SOURCE), run_name="__main__")

    def test_each_word_of_the_command_starts_its_own_part(self):
        """A sequence of two signs is asked whole of the font."""
        pair = chr(WAVE) + chr(LIGHT)
        self.shapes["a.ttf"] = {pair: [(1, 10)]}
        self.fonts["a.ttf"] = cases.Font(
            [".notdef", "toned"],
            {"CBDT": SimpleNamespace(strikeData=[cases.glyphs(toned=self.picture(b"t"))])},
        )
        out = self.drawn()
        names = self.sequences("1f44b-1f3fb")
        self.owner.extract(str(out), names, "a.ttf")
        self.assertEqual((out / "1f44b-1f3fb.png").read_bytes(), self.picture(b"t"))
        (out / "1f44b-1f3fb.png").unlink()
        self.run_as("extract", out, names, "a.ttf")
        self.assertEqual([file.name for file in out.iterdir()], ["1f44b-1f3fb.png"])
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            self.owner.coverage(names, "a.ttf")
        self.assertEqual(said.getvalue(), "1\n", "both signs are one drawing")
        made = self.folder / "made.ttf"
        self.run_as("assemble", out, made, "A style", "A license")
        self.assertEqual(made.read_text(encoding="utf8"), "saved")
        known = SimpleNamespace(format=14, uvsDict={1: []})
        self.fonts["made.ttf"] = cases.Font(tables={"cmap": SimpleNamespace(tables=[known])})
        copy = self.folder / "copy.ttf"
        self.run_as("complete", made, copy)
        self.assertEqual(copy.read_text(encoding="utf8"), "saved")


if __name__ == "__main__":
    unittest.main()
