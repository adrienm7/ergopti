#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_tooltip_canvas_observer_edges_mutation_test.py
"""Admit each tooltip measurement exactly at its bound, and refuse one past it."""

import unittest
from unittest import mock

from PIL import Image

import macos_tooltip_canvas_observer_glyphs_mutation_test as glyphs
import macos_tooltip_canvas_observer_mutation_test as pixels

BACK, REGULAR = pixels.BACK, pixels.REGULAR
GREEN_PIXEL, ORANGE_PIXEL = pixels.GREEN_PIXEL, pixels.ORANGE_PIXEL
Capture, probe, styled_case = pixels.Capture, pixels.probe, pixels.styled_case

WHITE = (255, 255, 255, 255)
WIDTH = "native typed body width does not match independent regular glyphs"
GRAY_MISSING = "typed/unselected gray pixels missing"
ROLE_MISSING = "selected correction/continuation pixels missing"


class AttributeEdges(unittest.TestCase):
    def test_a_role_channel_a_full_tolerance_away_is_refused(self):
        case = styled_case(selected=2)
        case["styled"][1 + 4 + 3]["attributes"]["color"] = {
            "red": 1.0,
            "green": 0.62,
            "blue": 0.115,
        }
        with self.assertRaisesRegex(ValueError, "^native attributed-text role color differs$"):
            probe.validate_attributes(case)

    def test_the_last_byte_of_a_prefix_carries_its_color(self):
        case = styled_case(selected=2)
        run = case["styled"][1 + 4]
        tail = {"starts": run["ends"], "ends": run["ends"]}
        tail["attributes"] = {**run["attributes"], "color": {"white": 0.1, "alpha": 1}}
        run["ends"] -= 1
        case["styled"].insert(1 + 5, tail)
        with self.assertRaisesRegex(ValueError, "^selected native prefix color differs$"):
            probe.validate_attributes(case)


class PixelEdges(unittest.TestCase):
    setUp = pixels.Pixels.setUp
    validate = pixels.Pixels.validate

    def outcome(self, capture):
        """The refusal of one capture, or None when it is admitted."""
        try:
            self.validate(capture)
        except ValueError as error:
            return str(error)
        return None

    def painted(self, *fills):
        capture = Capture().paint()
        for x, y, width, height, color in fills:
            capture.fill(x, y, width, height, color)
        return capture

    def test_green_needs_more_than_its_floor(self):
        self.assertIsNone(probe.color_class((30, 85, 30, 255)))

    def test_twenty_five_gray_and_fifteen_role_pixels_are_enough(self):
        row = self.painted((0, 40, 400, 10, BACK), (40, 40, 25, 1, REGULAR))
        self.assertNotIn(self.outcome(row), (None, GRAY_MISSING))
        for left, color in ((140, GREEN_PIXEL), (170, ORANGE_PIXEL)):
            few = self.painted((left, 80, 20, 10, BACK), (left, 80, 15, 1, color))
            with self.subTest(left=left):
                self.assertNotEqual(self.outcome(few), ROLE_MISSING)

    def test_rows_are_only_searched_inside_the_predictions_frame(self):
        self.assertIsNone(self.outcome(self.painted((40, 8, 20, 6, REGULAR))))

    def test_colored_pixels_are_not_part_of_the_typed_body(self):
        self.assertIsNone(self.outcome(self.painted((75, 80, 4, 10, ORANGE_PIXEL))))
        self.assertIsNone(self.outcome(self.painted((140, 89, 1, 1, REGULAR))))

    def test_the_tolerance_scales_with_the_capture(self):
        shifted = self.painted((140, 80, 20, 10, BACK), (143, 80, 20, 10, GREEN_PIXEL))
        self.assertIsNone(self.outcome(shifted))
        adjacent = self.painted((140, 80, 20, 10, BACK), (145, 80, 20, 10, GREEN_PIXEL))
        self.assertIsNone(self.outcome(adjacent))

    def test_a_pixel_on_the_left_bound_belongs_to_the_body(self):
        self.assertEqual(self.outcome(self.painted((55, 89, 1, 1, REGULAR))), WIDTH)

    def body(self, *runs):
        fills = [(40, 80, 100, 10, BACK)]
        fills += [(x, 80, width, height, REGULAR) for x, width, height in runs]
        return self.painted(*fills)

    def test_a_body_of_twenty_five_pixels_is_enough(self):
        self.assertIsNone(self.outcome(self.body((60, 7, 1), (80, 6, 1), (100, 6, 1), (120, 6, 1))))

    def test_one_empty_column_separates_two_glyphs(self):
        runs = [(x, 19, 10) for x in (60, 80, 100, 120)]
        self.assertIsNone(self.outcome(self.body(*runs)))

    def test_a_glyph_advance_a_full_tolerance_off_is_admitted(self):
        runs = [(x, 14, 10) for x in (60, 85, 105, 125)]
        self.assertIsNone(self.outcome(self.body(*runs)))

    def test_an_indent_a_full_tolerance_off_is_admitted(self):
        capture = self.painted()
        capture.case["prefix_advances"] = [12.5, 0]
        self.assertIsNone(self.outcome(capture))

    def test_the_backplate_ignores_its_alpha_when_judging_neutrality(self):
        plate = (220, 220, 220, 200)
        capture = self.painted((20, 40, 1, 10, plate), (20, 120, 1, 10, plate))
        self.assertEqual(
            self.outcome(capture), "native unselected correction is not visibly heavier"
        )

    def emboldened(self, color):
        """Unselected rows whose bold run is one flat color."""
        fills = []
        for top in (40, 120):
            fills += [(120, top, 88, 10, BACK), (120, top, 56, 10, color)]
        return self.painted(*fills)

    def test_bold_ink_counts_neutral_pixels_up_to_a_spread_of_five(self):
        heavy = "native unselected correction is not visibly heavier"
        self.assertIsNone(self.outcome(self.emboldened((130, 130, 135, 255))))
        self.assertEqual(self.outcome(self.emboldened((130, 130, 136, 255))), heavy)
        self.assertIsNone(self.outcome(self.emboldened((230, 230, 230, 200))))

    def test_exactly_three_percent_heavier_is_not_heavier(self):
        # Regular mass is 560 pixels of 70; 553 pixels of 73 and one of 7 make 1.03 of it.
        fills = []
        for top in (40, 120):
            fills += [(120, top, 88, 10, BACK), (120, top, 55, 10, (103, 103, 103, 255))]
            fills += [(175, top, 1, 3, (103, 103, 103, 255)), (176, top, 1, 1, (37, 37, 37, 255))]
        self.assertEqual(
            self.outcome(self.painted(*fills)),
            "native unselected correction is not visibly heavier",
        )

    def test_a_capture_without_alpha_channel_is_read(self):
        capture = Capture().paint()
        capture.image = capture.image.convert("RGB")
        self.assertIsNone(self.outcome(capture))


class GlyphEdges(unittest.TestCase):
    setUp = glyphs.Glyphs.setUp
    paint = glyphs.Glyphs.paint
    refused = glyphs.Glyphs.refused
    LABEL = glyphs.Glyphs.LABEL

    def test_both_scale_limits_are_admitted(self):
        self.paint(ink=((10, 10, 10, 10, WHITE),))
        for side, chip in ((10, {"x": 1, "y": 1, "w": 7, "h": 7}), (80, None)):
            self.case["frame"] = {"w": side, "h": side}
            self.case["chip"] = chip or {"x": 8, "y": 8, "w": 56, "h": 56}
            with self.subTest(side=side):
                self.assertEqual(probe.validate_glyph(self.case, self.root)["ink"], 100)

    def test_a_chip_four_pixels_wide_is_measured(self):
        self.paint(ink=())
        for chip in ({"x": 2, "y": 2, "w": 3, "h": 14}, {"x": 2, "y": 2, "w": 14, "h": 3}):
            self.case["chip"] = chip
            self.refused(self.LABEL + ": the chip holds no glyph ink")

    def test_the_chip_gray_is_the_declared_white_level(self):
        self.case["chip_white"] = 1.0
        ink = ((10, 10, 6, 6, (0, 0, 0, 255)),)
        self.paint(ink=ink, chip=(231, 231, 231, 255))
        self.assertEqual(probe.validate_glyph(self.case, self.root)["ink"], 36)

    def test_contrast_is_measured_against_the_top_left_corner(self):
        self.paint(ink=((5, 5, 1, 1, (75, 75, 75, 255)), (10, 10, 6, 6, WHITE)))
        self.assertEqual(
            probe.validate_glyph(self.case, self.root)["contrast"],
            round(probe.contrast(WHITE, (75, 75, 75)), 2),
        )

    def test_a_capture_without_alpha_channel_is_read(self):
        image = Image.new("RGB", (40, 40), (51, 51, 51))
        image.paste((255, 255, 255), (10, 10, 16, 16))
        image.save(self.root / "g.png")
        self.assertEqual(probe.validate_glyph(self.case, self.root)["ink"], 36)

    def test_seven_to_one_is_enough(self):
        self.paint()
        with mock.patch.object(probe, "contrast", lambda first, second: 7.0):
            self.assertEqual(probe.validate_glyph(self.case, self.root)["contrast"], 7.0)


if __name__ == "__main__":
    unittest.main()
