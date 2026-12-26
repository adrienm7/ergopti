#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_tooltip_canvas_observer_mutation_test.py
"""Pin every attribute, pixel and contrast rule of the tooltip observer.

The captures are synthetic PNGs painted rectangle by rectangle, so each
threshold is exercised on both sides with values computed here by hand.
"""

import hashlib
import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from PIL import Image

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

SPEC = importlib.util.spec_from_file_location(
    "macos_tooltip_canvas_observer",
    Path(__file__).resolve().parents[1] / "macos_tooltip_canvas_observer.py",
)
probe = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(probe)

THIN = "\u2009"
SPARK = "\u2728 "
PREFIXES = {
    0: (SPARK, THIN),
    2: ("  " + SPARK, THIN),
    -1: (SPARK, " " + THIN),
    -3: (SPARK, SPARK),
}
YELLOW = {"red": 0.98, "green": 0.88, "blue": 0.22}
GRAY = {"white": 0.5}
GREEN = {"red": 0.25, "green": 0.90, "blue": 0.40}
ORANGE = {"red": 1.0, "green": 0.62, "blue": 0.10}


def styled_case(indent=0, selected=2):
    """Independent attributed text with UTF-8 byte ranges."""
    case = {"indent": indent, "selected": selected, "font_names": ["Regular", "Bold"]}
    text, runs, offset = [], [], 1
    for row in (1, 2, 3):
        chosen = row == selected
        prefix = PREFIXES[indent][0 if chosen else 1]
        pieces = [(prefix, {**YELLOW, "alpha": 1 if chosen else 0}, "Regular")]
        for piece, color, emphasised in (
            ("MMMM", GRAY, False),
            ("MMMM", GREEN, True),
            (" MMMM", ORANGE, True),
        ):
            tint = color if chosen else GRAY
            font = "Bold" if emphasised and not chosen else "Regular"
            pieces.append((piece, dict(tint), font))
        for piece, color, font in pieces:
            length = len(piece.encode("utf-8"))
            attributes = {"color": color, "font": {"name": font, "size": 14}}
            runs.append({"starts": offset, "ends": offset + length - 1, "attributes": attributes})
            offset += length
        offset += 1
        text.append("".join(piece for piece, _, _ in pieces))
    case["styled"] = ["\n".join(text), *runs]
    return case


class Attributes(unittest.TestCase):
    def refused(self, message, change, indent=0):
        case = styled_case(indent)
        change(case)
        with self.assertRaises(ValueError) as caught:
            probe.validate_attributes(case)
        self.assertEqual(str(caught.exception), message)

    def run_of(self, case, row, part):
        return case["styled"][1 + (row - 1) * 4 + part]["attributes"]

    def test_every_indent_and_selection_is_admitted(self):
        for indent in PREFIXES:
            for selected in (1, 2, 3):
                probe.validate_attributes(styled_case(indent, selected))

    def test_white_and_rgb_colors(self):
        self.assertEqual(probe.rgb({"color": {"white": 0.25}}), (0.25, 0.25, 0.25))
        self.assertEqual(probe.rgb({"color": {"red": 1, "green": 2, "blue": 3}}), (1, 2, 3))

    def test_ranges_are_inclusive_and_unique(self):
        styled = ["x", {"starts": 2, "ends": 3, "attributes": "a"}]
        self.assertEqual(probe.attribute_at(styled, 2), "a")
        self.assertEqual(probe.attribute_at(styled, 3), "a")
        for byte, table in ((1, styled), (4, styled), (2, styled + [styled[1]])):
            with self.assertRaisesRegex(ValueError, "^native attributed-text range missing"):
                probe.attribute_at(table, byte)

    def test_selected_prefix_color_and_opacity(self):
        color = "selected native prefix color differs"
        for channel, value in (("red", 0.98), ("green", 0.88), ("blue", 0.22)):
            self.refused(
                color, lambda c: self.run_of(c, 2, 0)["color"].update({channel: value - 0.016})
            )
            case = styled_case()
            self.run_of(case, 2, 0)["color"][channel] = value - 0.014
            probe.validate_attributes(case)
        invisible = "selected native prefix is invisible"
        for alpha in (0.98, 1.02):
            self.refused(invisible, lambda c: self.run_of(c, 2, 0)["color"].update(alpha=alpha))
        case = styled_case()
        del self.run_of(case, 2, 0)["color"]["alpha"]
        probe.validate_attributes(case)
        self.run_of(case, 2, 0)["color"]["alpha"] = 0.995
        probe.validate_attributes(case)

    def test_unselected_prefix_is_fully_transparent(self):
        message = "unselected compensating native prefix is visible"
        self.refused(message, lambda c: self.run_of(c, 1, 0)["color"].update(alpha=0.001))
        self.refused(message, lambda c: self.run_of(c, 3, 0)["color"].pop("alpha"))

    def test_role_color_font_size_and_opacity(self):
        for part in (1, 2, 3):
            self.refused(
                "native attributed-text role color differs",
                lambda c: self.run_of(c, 2, part).update(color={"white": 0.1}),
            )
            self.refused(
                "native attributed-text bold role differs",
                lambda c: self.run_of(c, 2, part)["font"].update(name="Bold"),
            )
            self.refused(
                "native attributed-text font size differs",
                lambda c: self.run_of(c, 1, part)["font"].update(size=14.02),
            )
            self.refused(
                "native role is not opaque",
                lambda c: self.run_of(c, 3, part)["color"].update(alpha=0.98),
            )
        for part in (2, 3):
            self.refused(
                "native attributed-text bold role differs",
                lambda c: self.run_of(c, 1, part)["font"].update(name="Regular"),
            )
        case = styled_case()
        self.run_of(case, 1, 1)["color"] = {"white": 0.514, "alpha": 0.995}
        self.run_of(case, 1, 1)["font"]["size"] = 13.995
        probe.validate_attributes(case)
        self.refused(
            "native attributed-text role color differs",
            lambda c: self.run_of(c, 1, 1).update(color={"white": 0.516}),
        )

    def test_text_must_match_the_independent_rows(self):
        self.refused(
            "independent text/prefix expectation differs",
            lambda c: c["styled"].__setitem__(0, c["styled"][0] + "x"),
        )


class Classes(unittest.TestCase):
    def test_boundaries(self):
        cases = (
            ((100, 100, 100, 199), None),
            ((100, 100, 100, 200), "gray"),
            ((40, 86, 50, 255), "green"),
            ((40, 85, 40, 255), None),
            ((41, 86, 40, 255), None),
            ((40, 86, 51, 255), None),
            ((101, 65, 29, 255), "orange"),
            ((100, 64, 20, 255), None),
            ((101, 66, 20, 255), None),
            ((101, 65, 30, 255), None),
            ((66, 66, 66, 255), None),
            ((67, 67, 67, 255), "gray"),
            ((145, 145, 145, 255), "gray"),
            ((146, 146, 146, 255), None),
            ((100, 105, 100, 255), "gray"),
            ((100, 106, 100, 255), None),
        )
        for pixel, expected in cases:
            self.assertEqual(probe.color_class(pixel), expected, pixel)


BACK = (30, 30, 30, 255)
REGULAR = (100, 100, 100, 255)
HEAVY = (130, 130, 130, 255)
GREEN_PIXEL = (40, 200, 80, 255)
ORANGE_PIXEL = (250, 150, 20, 255)


class Capture:
    """A scale-2 capture with three rows, the second one selected."""

    def __init__(self):
        self.image = Image.new("RGBA", (400, 200), BACK)
        self.case = {
            "image": "paint.png",
            "selected": 2,
            "frame": {"w": 200, "h": 100},
            "predictions_frame": {"x": 10, "y": 10, "w": 150, "h": 70},
            "glyph_widths": [40, 44],
            "prefix_advances": [10, 0],
        }

    def fill(self, x, y, width, height, color):
        self.image.paste(color, (x, y, x + width, y + height))

    def glyphs(self, x, y, color, width=14):
        for index in range(4):
            self.fill(x + index * 20, y, width, 10, color)

    def paint(self):
        for top in (40, 120):
            self.glyphs(40, top, REGULAR)
            self.glyphs(120, top, HEAVY, 16)
        self.glyphs(60, 80, REGULAR)
        self.fill(140, 80, 20, 10, GREEN_PIXEL)
        self.fill(170, 80, 20, 10, ORANGE_PIXEL)
        return self


class Pixels(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def validate(self, capture, kind="PNG"):
        capture.image.save(self.root / "paint.png", kind)
        return probe.validate_pixels(capture.case, self.root)

    def refused(self, message, change=None, capture=None, kind="PNG"):
        capture = capture or Capture().paint()
        if change:
            change(capture)
        with self.assertRaises(ValueError) as caught:
            self.validate(capture, kind)
        self.assertEqual(str(caught.exception), message)

    def test_measured_receipt(self):
        result = self.validate(Capture().paint())
        data = (self.root / "paint.png").read_bytes()
        unselected = {
            "counts": {"gray": 1200, "green": 0, "orange": 0},
            "typed_left": 40,
            "regular_ink": 560 * 70,
            "bold_ink": 640 * 100,
        }
        self.assertEqual(
            result,
            {
                "image": "paint.png",
                "sha256": hashlib.sha256(data).hexdigest(),
                "size": [400, 200],
                "scale": [2.0, 2.0],
                "rows": [
                    {"row": 1, "top": 40, "bottom": 49, **unselected},
                    {
                        "row": 2,
                        "counts": {"gray": 560, "green": 200, "orange": 200},
                        "typed_left": 60,
                        "top": 80,
                        "bottom": 89,
                    },
                    {"row": 3, "top": 120, "bottom": 129, **unselected},
                ],
            },
        )

    def test_container_and_geometry(self):
        self.refused("capture is not a native PNG", kind="TIFF")
        geometry = "native pixel/point geometry differs"
        for frame in ({"w": 900, "h": 450}, {"w": 80, "h": 40}, {"w": 200, "h": 103}):
            self.refused(geometry, lambda c: c.case.update(frame=frame))

    def test_scale_limits_are_inclusive(self):
        for frame in ({"w": 800, "h": 400}, {"w": 100, "h": 50}):
            capture = Capture().paint()
            capture.case["frame"] = frame
            capture.case["predictions_frame"] = {"x": 1, "y": 1, "w": 10, "h": 10}
            with self.assertRaises(ValueError) as caught:
                self.validate(capture)
            self.assertNotIn("geometry", str(caught.exception))

    def test_three_bands_of_at_least_four_pixels(self):
        bands = "native pixels do not contain three separate prediction rows"
        self.refused(bands, lambda c: c.fill(0, 120, 400, 10, BACK))
        self.refused(bands, lambda c: c.fill(40, 140, 4, 2, REGULAR))
        capture = Capture().paint()
        capture.fill(40, 140, 3, 2, REGULAR)
        self.validate(capture)
        capture = Capture().paint()
        capture.fill(40, 45, 200, 1, BACK)
        self.refused(bands, capture=capture)

    def test_role_pixel_minimums(self):
        def only(top, pixels, color):
            def change(c):
                c.fill(0, top, 400, 10, BACK)
                c.fill(40, top, pixels, 1, color)

            return change

        self.refused("typed/unselected gray pixels missing", only(40, 24, REGULAR))
        missing = "selected correction/continuation pixels missing"
        for left in (140, 170):

            def few(c, left=left):
                color = GREEN_PIXEL if left == 140 else ORANGE_PIXEL
                c.fill(left, 80, 20, 10, BACK)
                c.fill(left, 80, 14, 1, color)

            self.refused(missing, few)
        colored = "unselected row contains selected-role color"
        self.refused(colored, lambda c: c.fill(250, 40, 1, 1, GREEN_PIXEL))
        self.refused(colored, lambda c: c.fill(250, 120, 1, 1, ORANGE_PIXEL))

    def test_typed_body_shape(self):
        width = "native typed body width does not match independent regular glyphs"

        def bodiless(c):
            c.fill(60, 80, 80, 10, BACK)
            c.fill(30, 80, 14, 10, REGULAR)

        self.refused("native gray typed body missing", bodiless)
        self.refused(width, lambda c: c.fill(120, 80, 20, 10, BACK))
        self.refused(width, lambda c: c.fill(74, 80, 6, 10, REGULAR))

        def shifted(c):
            c.fill(80, 80, 20, 10, BACK)
            c.fill(87, 80, 7, 10, REGULAR)

        self.refused(width, shifted)

        def detached(c):
            c.fill(60, 80, 80, 10, BACK)
            c.glyphs(67, 80, REGULAR, 2)

        self.refused("native typed body is not adjacent to its correction", detached)

    def test_emoji_gray_far_left_of_the_body_is_ignored(self):
        capture = Capture().paint()
        capture.fill(30, 80, 2, 10, REGULAR)
        self.assertEqual(self.validate(capture)["rows"][1]["typed_left"], 60)

    def test_indent_follows_the_prefix_advances(self):
        message = "native row indentation does not match independent prefixes"
        self.refused(message, lambda c: c.case.update(prefix_advances=[13, 0]))
        self.refused(message, lambda c: c.case.update(prefix_advances=[7, 0]))
        capture = Capture().paint()
        capture.case["prefix_advances"] = [12, 0]
        self.validate(capture)

    def test_backplate_must_be_opaque_neutral_background(self):
        def classified(c):
            c.fill(20, 40, 1, 10, REGULAR)
            c.fill(20, 120, 1, 10, REGULAR)
            c.case["prefix_advances"] = [20, 0]

        # A classified backplate pixel is ink, so the row then starts on the plate.
        self.refused("native row backplate missing", classified)
        for color in ((30, 30, 30, 199), (30, 30, 36, 255)):
            self.refused(
                "native row backplate is not opaque neutral background",
                lambda c: c.fill(20, 40, 1, 10, color),
            )
        capture = Capture().paint()
        capture.fill(20, 40, 1, 10, (30, 30, 35, 200))
        self.validate(capture)
        self.refused(
            "native row backplate missing",
            lambda c: c.case["predictions_frame"].update(x=20, w=140),
        )

    def test_the_bold_run_must_be_three_percent_heavier(self):
        heavy = "native unselected correction is not visibly heavier"

        def regular(c):
            c.fill(120, 40, 88, 10, BACK)
            c.glyphs(120, 40, REGULAR)

        self.refused(heavy, regular)

        def weigh(level, alpha=255, extra=0):
            capture = Capture().paint()
            for top in (40, 120):
                capture.fill(120, top, 88, 10, BACK)
                capture.fill(120, top, 56, 10, (level, level, level, alpha))
            return capture

        # Regular mass is 560 pixels of 70; bold here is 560 pixels of (level - 30).
        self.refused(heavy, capture=weigh(102))
        self.validate(weigh(103))
        self.refused(heavy, capture=weigh(130, alpha=199))
        self.validate(weigh(130, alpha=200))

    def test_the_observer_may_not_rewrite_the_capture(self):
        capture = Capture().paint()
        real = Path.read_bytes
        reads = []

        def read(path):
            reads.append(path)
            return real(path) + (b"x" if len(reads) > 1 else b"")

        with mock.patch.object(Path, "read_bytes", read):
            self.refused("observer changed a native image", capture=capture)


if __name__ == "__main__":
    unittest.main()
