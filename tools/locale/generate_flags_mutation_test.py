#!/usr/bin/env python3
# tools/locale/generate_flags_mutation_test.py

"""
==============================================================================
MODULE: Flag Icon Generator Mutation Tests
DESCRIPTION:
Behavioural controls of the flag generator. The committed flags of
the site images are the oracle for the drawings and the native bitmaps; every
output goes to a temporary directory.
==============================================================================
"""

from __future__ import annotations

import contextlib
import io
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import generate_flags as owner  # noqa: E402

SHIPPED = owner.OUT_DIR
LOCALES = "ar cs da de en es fr he hi it ja ko nl no pl pt ru sv tr uk zh".split()


def pixels(path):
    with Image.open(path) as image:
        return image.mode, image.size, image.tobytes()


class Sandbox(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="flags-mutation-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        # Missing parents: the tool has to create the whole chain.
        self.out = self.root / "site" / "img" / "flags"
        patcher = patch.object(owner, "OUT_DIR", self.out)
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_main(self, *argv):
        stdout = io.StringIO()
        with (
            patch.object(sys, "argv", ["generate_flags.py", *argv]),
            contextlib.redirect_stdout(stdout),
        ):
            owner.main()
        return stdout.getvalue()


class Drawings(Sandbox):
    def test_every_locale_is_redrawn_as_its_committed_png_and_bitmap(self):
        saves = []
        native_save = Image.Image.save

        def save(image, path, *args, **kwargs):
            saves.append((args, kwargs))
            return native_save(image, path, *args, **kwargs)

        with patch.object(Image.Image, "save", save):
            output = self.run_main()
        self.assertEqual(saves, [(("PNG",), {"optimize": True})] * len(LOCALES))
        for locale in LOCALES:
            with self.subTest(locale=locale):
                self.assertEqual(
                    pixels(self.out / f"{locale}.png"), pixels(SHIPPED / f"{locale}.png")
                )
                self.assertEqual(
                    (self.out / f"{locale}.bmp").read_bytes(),
                    (SHIPPED / f"{locale}.bmp").read_bytes(),
                )
        self.assertEqual(
            sorted(path.name for path in self.out.iterdir()),
            sorted(f"{locale}.{ext}" for locale in LOCALES for ext in ("png", "bmp")),
        )
        expected = [
            f"  wrote {Path('site/img/flags') / (code + '.bmp')} (32x24)" for code in LOCALES
        ]
        self.assertEqual(
            output.splitlines(),
            expected + ["", f"21 flag(s) regenerated under {self.out}."],
        )

    def test_a_second_run_reuses_the_existing_directory(self):
        self.run_main()
        self.run_main()


class NativeOnly(Sandbox):
    def seed(self, **overrides):
        self.out.mkdir(parents=True)
        for index, locale in enumerate(LOCALES):
            image = Image.new("RGB", (32, 24), (index, 2, 3))
            image.save(self.out / f"{locale}.png")
        for locale, image in overrides.items():
            image.save(self.out / f"{locale}.png")

    def test_existing_pngs_are_converted_without_being_redrawn(self):
        self.seed()
        before = {code: (self.out / f"{code}.png").read_bytes() for code in LOCALES}
        self.run_main("--native-only")
        for index, locale in enumerate(LOCALES):
            self.assertEqual((self.out / f"{locale}.png").read_bytes(), before[locale])
            data = (self.out / f"{locale}.bmp").read_bytes()
            self.assertEqual(data[54:58], bytes((3, 2, index, 255)))

    def test_a_png_of_the_wrong_mode_or_size_is_refused(self):
        for label, image in (
            ("mode", Image.new("RGBA", (32, 24))),
            ("size", Image.new("RGB", (31, 24))),
        ):
            with self.subTest(label=label):
                if self.out.exists():
                    image.save(self.out / "ar.png")
                else:
                    self.seed(ar=image)
                with self.assertRaises(ValueError) as caught:
                    self.run_main("--native-only")
                self.assertEqual(
                    str(caught.exception),
                    f"Native menu flags require opaque RGB 32x24: {self.out / 'ar.png'}",
                )
                self.assertFalse((self.out / "ar.bmp").exists())


class Bitmap(unittest.TestCase):
    def test_the_header_is_a_top_down_32_bit_bitmap_followed_by_bgra_rows(self):
        image = Image.new("RGB", (32, 24), (0, 0, 0))
        image.putpixel((1, 0), (10, 20, 30))
        image.putpixel((31, 23), (40, 50, 60))
        with tempfile.TemporaryDirectory(prefix="flags-mutation-") as folder:
            path = Path(folder) / "x.bmp"
            owner.write_native_bitmap(image, path)
            data = path.read_bytes()
        self.assertEqual(len(data), 54 + 32 * 24 * 4)
        self.assertEqual(struct.unpack("<2sIHHI", data[:14]), (b"BM", 3126, 0, 0, 54))
        self.assertEqual(
            struct.unpack("<IiiHHIIiiII", data[14:54]),
            (40, 32, -24, 1, 32, 0, 3072, 0, 0, 0, 0),
        )
        self.assertEqual(data[58:62], bytes((30, 20, 10, 255)))
        self.assertEqual(data[-4:], bytes((60, 50, 40, 255)))


class CommandLine(unittest.TestCase):
    def test_help_describes_the_tool_and_runs_nothing(self):
        result = subprocess.run(
            [sys.executable, str(HERE / "generate_flags.py"), "--help"],
            capture_output=True,
            text=True,
            check=True,
        )
        text = " ".join(result.stdout.split())
        self.assertIn("Generate shared flags and native Windows bitmaps.", text)
        self.assertIn("Convert existing authoritative PNGs without redrawing them.", text)
        self.assertNotIn("wrote", text)
        self.assertNotIn("XX", text)


if __name__ == "__main__":
    unittest.main()
