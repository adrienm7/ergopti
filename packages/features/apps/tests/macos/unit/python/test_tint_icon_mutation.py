# packages/features/apps/tests/macos/unit/python/test_tint_icon_mutation.py

"""
==============================================================================
MODULE: Icon Tinter — Behaviour Tests
DESCRIPTION:
Runs tint_icon.py on any host with recording AppKit and Foundation modules.
The drawing calls are the script's output, so their order and values are
compared as a whole.
==============================================================================
"""

import contextlib
import io
import runpy
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

SOURCE = (
    Path(__file__).resolve().parents[4]
    / "src"
    / "macos"
    / "App Cloner.app/Contents/Resources/tint_icon.py"
)
USAGE = "Usage: tint_icon.py <src.png> <dst.png> <#RRGGBB> <tint|bw> <alpha-int>\n"
RECT = ("rect", 0, 0, 128, 128)
BITMAP_ARGS = (None, 128, 128, 8, 4, True, False, "NSDeviceRGBColorSpace", 0, 32)


class FakeCocoa:
    """Recording AppKit and Foundation modules."""

    def __init__(self, source=True, context=True, png=True, written=True):
        self.log = []
        log = self.log.append
        bitmaps = []

        class Png:
            def writeToFile_atomically_(self, path, atomically):
                log(("write", path, atomically))
                if written:
                    Path(path).write_text("tinted")
                return written

        class Bitmap:
            def __init__(self):
                self.name = None

            @staticmethod
            def alloc():
                return Bitmap()

            def initWithBitmapDataPlanes_pixelsWide_pixelsHigh_bitsPerSample_samplesPerPixel_hasAlpha_isPlanar_colorSpaceName_bytesPerRow_bitsPerPixel_(
                self, *args
            ):
                self.name = ("canvas", "tint")[len(bitmaps)]
                bitmaps.append(self)
                log(("bitmap", self.name, *args))
                return self

            def representationUsingType_properties_(self, kind, properties):
                log(("encode", self.name, kind, properties))
                return Png() if png else None

        class Image:
            def __init__(self, name=None):
                self.name = name

            @staticmethod
            def alloc():
                return Image()

            def initWithContentsOfFile_(self, path):
                log(("load", path))
                self.name = "source"
                return self if source else None

            def initWithSize_(self, size):
                self.name = "tint"
                log(("image", size))
                return self

            def addRepresentation_(self, bitmap):
                log(("representation", self.name, bitmap.name))

            def drawInRect_fromRect_operation_fraction_respectFlipped_hints_(self, *args):
                log(("draw", self.name, *args))

        class Context:
            def __init__(self, name):
                self.name = name

            def setCompositingOperation_(self, operation):
                log(("operation", self.name, operation))

            @staticmethod
            def graphicsContextWithBitmapImageRep_(bitmap):
                return Context(bitmap.name) if context else None

            @staticmethod
            def saveGraphicsState():
                log(("save",))

            @staticmethod
            def setCurrentContext_(current):
                log(("current", current.name))

            @staticmethod
            def restoreGraphicsState():
                log(("restore",))

        def color(*values):
            return types.SimpleNamespace(setFill=lambda: log(("fill color", *values)))

        appkit = types.ModuleType("AppKit")
        appkit.NSImage = Image
        appkit.NSBitmapImageRep = Bitmap
        appkit.NSGraphicsContext = Context
        appkit.NSColor = types.SimpleNamespace(
            colorWithWhite_alpha_=lambda w, a: color("white", w, a),
            colorWithRed_green_blue_alpha_=lambda r, g, b, a: color("rgb", r, g, b, a),
        )
        appkit.NSBezierPath = types.SimpleNamespace(fillRect_=lambda r: log(("fill", r)))
        appkit.NSCompositingOperationSourceOver = "OVER"
        appkit.NSCompositingOperationDestinationIn = "DEST_IN"
        appkit.NSCompositingOperationHue = "HUE"
        appkit.NSCompositingOperationSaturation = "SATURATION"
        appkit.NSPNGFileType = "PNG"
        foundation = types.ModuleType("Foundation")
        foundation.NSMakeRect = lambda *args: ("rect", *args)
        foundation.NSZeroRect = "ZERO"
        self.modules = {"AppKit": appkit, "Foundation": foundation}


def draw(name, operation, fraction):
    return ("draw", name, RECT, "ZERO", operation, fraction, True, None)


class TintCase(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dst = str(Path(temp.name) / "out.png")

    def run_script(self, cocoa, *arguments, run_name="tint_under_test"):
        err = io.StringIO()
        with (
            mock.patch.object(sys, "argv", ["tint_icon.py", *arguments]),
            mock.patch.dict(sys.modules, cocoa.modules),
            contextlib.redirect_stderr(err),
        ):
            namespace = runpy.run_path(str(SOURCE), run_name=run_name)
            code = namespace["main"]()
        return code, err.getvalue()

    def tint(self, cocoa, color="#FF8000", mode="tint", alpha="5000"):
        return self.run_script(cocoa, "in.png", self.dst, color, mode, alpha)

    def assert_drawing(self, cocoa, middle):
        self.assertEqual(
            cocoa.log,
            [
                ("load", "in.png"),
                ("bitmap", "canvas", *BITMAP_ARGS),
                ("save",),
                ("current", "canvas"),
                draw("source", "OVER", 1.0),
                *middle,
                draw("source", "DEST_IN", 1.0),
                ("restore",),
                ("encode", "canvas", "PNG", None),
                ("write", self.dst, True),
            ],
        )


class DrawingTests(TintCase):
    def test_tint_blends_the_hue_then_restores_the_alpha(self):
        for color in ("#FF8A33", "FF8A33"):
            with self.subTest(color=color):
                cocoa = FakeCocoa()
                self.assertEqual(self.tint(cocoa, color=color), (0, ""))
                self.assert_drawing(
                    cocoa,
                    [
                        ("bitmap", "tint", *BITMAP_ARGS),
                        ("save",),
                        ("current", "tint"),
                        ("fill color", "rgb", 1.0, 138 / 255, 51 / 255, 1.0),
                        ("fill", RECT),
                        ("restore",),
                        ("current", "canvas"),
                        ("image", (128, 128)),
                        ("representation", "tint", "tint"),
                        ("operation", "canvas", "HUE"),
                        draw("tint", "HUE", 0.5),
                    ],
                )
                self.assertEqual(Path(self.dst).read_text(), "tinted")

    def test_digits_past_the_colour_do_not_change_it(self):
        cocoa = FakeCocoa()
        self.assertEqual(self.tint(cocoa, color="#FF8A33CC"), (0, ""))
        self.assertIn(("fill color", "rgb", 1.0, 138 / 255, 51 / 255, 1.0), cocoa.log)

    def test_bw_drains_the_saturation(self):
        cocoa = FakeCocoa()
        self.assertEqual(self.tint(cocoa, mode="bw"), (0, ""))
        self.assert_drawing(
            cocoa,
            [
                ("operation", "canvas", "SATURATION"),
                ("fill color", "white", 0.0, 1.0),
                ("fill", RECT),
            ],
        )

    def test_alpha_is_scaled_and_clamped(self):
        cases = [("0", 0.0), ("2500", 0.25), ("10000", 1.0), ("20000", 1.0), ("-5000", 0.0)]
        for alpha, expected in cases:
            with self.subTest(alpha=alpha):
                cocoa = FakeCocoa()
                self.assertEqual(self.tint(cocoa, alpha=alpha)[0], 0)
                self.assertIn(draw("tint", "HUE", expected), cocoa.log)


class FailureTests(TintCase):
    def test_wrong_argument_count_prints_the_usage(self):
        for arguments in ((), ("a", "b", "c", "d"), ("a", "b", "c", "d", "1", "x")):
            with self.subTest(arguments=arguments):
                cocoa = FakeCocoa()
                self.assertEqual(self.run_script(cocoa, *arguments), (1, USAGE))
                self.assertEqual(cocoa.log, [])

    def test_bad_alpha_is_refused_before_drawing(self):
        cocoa = FakeCocoa()
        self.assertEqual(self.tint(cocoa, alpha="0,5"), (1, "Invalid alpha-int value: 0,5\n"))
        self.assertEqual(cocoa.log, [])

    def test_each_cocoa_failure_returns_1_with_its_message(self):
        cases = [
            ({"source": False}, "Failed to load source: in.png\n"),
            ({"context": False}, "Failed to create graphics context\n"),
            ({"png": False}, "Failed to encode PNG\n"),
            ({"written": False}, f"Failed to write: {self.dst}\n"),
        ]
        for options, message in cases:
            with self.subTest(options=options):
                self.assertEqual(self.tint(FakeCocoa(**options)), (1, message))
                self.assertFalse(Path(self.dst).exists())


class CommandLineTests(TintCase):
    def exit_code(self, *arguments):
        with (
            mock.patch.object(sys, "argv", ["tint_icon.py", *arguments]),
            mock.patch.dict(sys.modules, FakeCocoa().modules),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as caught,
        ):
            runpy.run_path(str(SOURCE), run_name="__main__")
        return caught.exception.code

    def test_exit_status_is_the_result(self):
        self.assertEqual(self.exit_code(), 1)
        self.assertEqual(self.exit_code("in.png", self.dst, "#000000", "bw", "1"), 0)
        self.assertEqual(Path(self.dst).read_text(), "tinted")


if __name__ == "__main__":
    unittest.main()
