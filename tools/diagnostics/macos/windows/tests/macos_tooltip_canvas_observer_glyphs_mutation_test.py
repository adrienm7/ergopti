#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_tooltip_canvas_observer_glyphs_mutation_test.py
"""Pin the glyph contrast measurements and the capture matrix."""

import tempfile
import unittest
from pathlib import Path
from unittest import mock

from PIL import Image

from macos_tooltip_canvas_observer_mutation_test import (
    probe,
)


class Glyphs(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.case = {
            "image": "g.png",
            "frame": {"w": 20, "h": 20},
            "chip": {"x": 2, "y": 2, "w": 14, "h": 14},
            "chip_white": 0.2,
            "name": "personal",
            "glyph": "*",
            "tint": "plain panel",
        }

    def paint(self, ink=((10, 10, 6, 6, (255, 255, 255, 255)),), chip=(51, 51, 51, 255)):
        image = Image.new("RGBA", (40, 40), (0, 0, 0, 255))
        image.paste(chip, (4, 4, 32, 32))
        for x, y, width, height, color in ink:
            image.paste(color, (x, y, x + width, y + height))
        image.save(self.root / "g.png")

    def refused(self, message):
        with self.assertRaises(ValueError) as caught:
            probe.validate_glyph(self.case, self.root)
        self.assertEqual(str(caught.exception), message)

    LABEL = "personal * on the plain panel"

    def test_measured_receipt(self):
        self.paint()
        self.assertEqual(
            probe.validate_glyph(self.case, self.root),
            {"image": "g.png", "glyph": self.LABEL, "ink": 36, "contrast": 12.63},
        )

    def test_container_and_geometry(self):
        self.paint()
        for frame in ({"w": 90, "h": 90}, {"w": 8, "h": 8}, {"w": 20, "h": 21}):
            self.case["frame"] = frame
            self.refused("native glyph pixel/point geometry differs")
        Image.new("RGB", (40, 40)).save(self.root / "g.png", "TIFF")
        self.refused("glyph capture is not a native PNG")

    def test_chip_size(self):
        self.paint()
        self.case["chip"] = {"x": 2, "y": 2, "w": 2.5, "h": 14}
        self.refused("glyph chip too small to measure")
        self.case["chip"] = {"x": 2, "y": 2, "w": 14, "h": 2.5}
        self.refused("glyph chip too small to measure")

    def test_every_corner_is_the_chip_grey(self):
        message = "glyph chip corners are not the chip grey: personal on the plain panel"
        for x, y in ((5, 5), (30, 5), (5, 30), (30, 30)):
            for color in ((76, 51, 51, 255), (51, 51, 51, 249)):
                self.paint(ink=((x, y, 1, 1, color),))
                self.refused(message)
        self.paint(ink=((5, 5, 1, 1, (75, 51, 51, 250)), (10, 10, 6, 6, (255,) * 4)))
        probe.validate_glyph(self.case, self.root)

    def test_ink_amount_edges_and_contrast(self):
        white = (255, 255, 255, 255)
        self.paint(ink=((10, 10, 6, 4, white),))
        probe.validate_glyph(self.case, self.root)
        self.paint(ink=((8, 10, 20, 1, white), (8, 12, 3, 1, white)))
        self.refused(self.LABEL + ": the chip holds no glyph ink")
        self.paint(ink=((10, 10, 6, 6, (75, 51, 51, 255)),))
        self.refused(self.LABEL + ": the chip holds no glyph ink")
        for x, y in ((5, 15), (30, 15), (15, 5), (15, 30)):
            self.paint(ink=((10, 10, 6, 6, white), (x, y, 1, 1, white)))
            self.refused(self.LABEL + ": the glyph reaches its chip's edge")
        # Pixels outside the measured chip are not read.
        for x, y in ((4, 15), (31, 15), (15, 4), (15, 31)):
            self.paint(ink=((10, 10, 6, 6, white), (x, y, 1, 1, white)))
            probe.validate_glyph(self.case, self.root)
        self.paint(ink=((10, 10, 6, 6, (170, 170, 170, 255)),))
        self.refused(self.LABEL + ": glyph ink reads 5.44:1 on its chip, under 7:1")

    def test_wcag_luminance_and_contrast(self):
        self.assertEqual(probe.GLYPH_AAA, 7.0)
        self.assertAlmostEqual(probe.luminance((255, 0, 0)), 0.2126)
        self.assertAlmostEqual(probe.luminance((0, 255, 0)), 0.7152)
        self.assertAlmostEqual(probe.luminance((0, 0, 255)), 0.0722)
        self.assertAlmostEqual(probe.luminance((10, 10, 10)), 10 / 255 / 12.92)
        self.assertAlmostEqual(probe.luminance((128, 128, 128)), 0.21586, places=5)
        self.assertAlmostEqual(probe.contrast((0, 0, 0), (255, 255, 255)), 21.0)
        self.assertAlmostEqual(probe.contrast((255, 255, 255), (0, 0, 0)), 21.0)

    def test_the_observer_may_not_rewrite_the_capture(self):
        self.paint()
        real = Path.read_bytes
        reads = []

        def read(path):
            reads.append(path)
            return real(path) + (b"x" if len(reads) > 1 else b"")

        with mock.patch.object(Path, "read_bytes", read):
            self.refused("observer changed a native image")


NAMES = ("autocorrection", "magic key", "personal", "other")


TINTS = (
    "plain panel",
    *(f"{d}\u00b0 tint" for d in (0, 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 330)),
)


class Matrix(unittest.TestCase):
    def result(self):
        cases = []
        for indent in (0, 2, -1, -3):
            for selected in (1, 2, 3):
                ordinal = len(cases) + 1
                cases.append(
                    {
                        "ordinal": ordinal,
                        "indent": indent,
                        "selected": selected,
                        "image": "paint-%02d.png" % ordinal,
                        "showing": True,
                        "hidden_after": True,
                    }
                )
        return {
            "status": "ok",
            "runtime": "native Hammerspoon",
            "canvas_cleanup": True,
            "production_errors": [],
            "physical_input": "unmeasured",
            "watcher_orchestration": "unmeasured",
            "isolation": {
                "logger": True,
                "locale": True,
                "input_tag_storage": "strict in-memory reservation",
                "storage_reads": 1,
                "storage_writes": 1,
            },
            "cases": cases,
            "glyphs": [{"name": n, "tint": t} for n in NAMES for t in TINTS],
        }

    def observe(self, value):
        with (
            mock.patch.object(probe, "validate_attributes") as attributes,
            mock.patch.object(probe, "validate_pixels", lambda case, d: (case["ordinal"], d)),
            mock.patch.object(probe, "validate_glyph", lambda case, d: (case["name"], d)),
        ):
            outcome = probe.observe(value, "dir")
        self.assertEqual(attributes.call_count, 12)
        return outcome

    def test_complete_matrix(self):
        outcome = self.observe(self.result())
        self.assertEqual(outcome["tooltips"], [(n, "dir") for n in range(1, 13)])
        self.assertEqual(len(outcome["glyphs"]), 52)

    def test_refusals(self):
        def refused(message, change):
            value = self.result()
            change(value)
            with self.assertRaises(ValueError) as caught:
                self.observe(value)
            self.assertEqual(str(caught.exception), message)

        for change in ({"status": "no"}, {"runtime": "lua"}):
            refused("native producer did not succeed", lambda v: v.update(change))
        for change in ({"canvas_cleanup": 1}, {"production_errors": ["x"]}):
            refused("native producer retained canvas/error debt", lambda v: v.update(change))
        for key in ("physical_input", "watcher_orchestration"):
            refused("diagnostic scope was overstated", lambda v: v.update({key: "measured"}))
        refused("configuration isolation receipt differs", lambda v: v.update(isolation={}))
        matrix = "native capture matrix incomplete"
        refused(matrix, lambda v: v.update(cases=tuple(v["cases"])))
        refused(matrix, lambda v: v["cases"].pop())
        for key in ("ordinal", "indent", "selected", "image"):
            refused("capture identities differ", lambda v: v["cases"][4].update({key: 99}))
        for key in ("showing", "hidden_after"):
            refused("actual showing/hidden state missing", lambda v: v["cases"][0].update({key: 1}))
        glyphs = "native glyph capture matrix incomplete"
        refused(glyphs, lambda v: v["glyphs"].pop())
        refused(glyphs, lambda v: v.update(glyphs=None))
        refused(
            "native glyph capture identities differ",
            lambda v: v["glyphs"].reverse(),
        )


if __name__ == "__main__":
    unittest.main()
