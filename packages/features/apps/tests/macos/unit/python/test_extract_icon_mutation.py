# packages/features/apps/tests/macos/unit/python/test_extract_icon_mutation.py

"""
==============================================================================
MODULE: Icon Extractor — Behaviour Tests
DESCRIPTION:
Runs extract_icon.py on any host: PlistBuddy and iconutil are answered by a
fake subprocess.run, AppKit and Foundation by recording modules, and every
bundle lives in a temporary directory.
==============================================================================
"""

import contextlib
import io
import os
import runpy
import subprocess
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
    / "App Cloner.app/Contents/Resources/extract_icon.py"
)
SIZES = (
    "icon_512x512@2x",
    "icon_512x512",
    "icon_256x256@2x",
    "icon_256x256",
    "icon_128x128@2x",
    "icon_128x128",
)


class Tools:
    """Stands for PlistBuddy and iconutil."""

    def __init__(self, name="", plist_status=0, pngs=(), status=0, unpack=True):
        self.name, self.plist_status = name, plist_status
        self.pngs, self.status, self.unpack = pngs, status, unpack
        self.calls = []
        self.iconset = None

    def run(self, argv, capture_output=False, text=False):
        self.calls.append(list(argv))
        if argv[0] == "/usr/libexec/PlistBuddy":
            if isinstance(self.name, Exception):
                raise self.name
            stdout = f"{self.name}\n"
            status = self.plist_status
        else:
            self.iconset = argv[-1]
            if self.unpack:
                os.mkdir(self.iconset)
                for size in self.pngs:
                    Path(self.iconset, f"{size}.png").write_text(size)
            stdout, status = "", self.status
        if not capture_output:
            print("tool noise")
            stdout = None
        elif not text:
            stdout = stdout.encode()
        return types.SimpleNamespace(returncode=status, stdout=stdout)


class FakeCocoa:
    """Recording AppKit and Foundation modules."""

    def __init__(self, widths=(), icon=True, png=True, written=1):
        self.log = []
        fake = self

        class Png:
            def writeToFile_atomically_(self, path, atomically):
                fake.log.append(("write", path, atomically))
                if written:
                    Path(path).write_text("rendered")
                return written

        class Bitmap:
            def representationUsingType_properties_(self, kind, properties):
                fake.log.append(("encode", kind, properties))
                return Png() if png else None

        class BitmapRep:
            @staticmethod
            def alloc():
                return BitmapRep()

            def initWithBitmapDataPlanes_pixelsWide_pixelsHigh_bitsPerSample_samplesPerPixel_hasAlpha_isPlanar_colorSpaceName_bytesPerRow_bitsPerPixel_(
                self, *args
            ):
                fake.log.append(("bitmap", *args))
                fake.bitmap = Bitmap()
                return fake.bitmap

        class Image:
            def representations(self):
                return [types.SimpleNamespace(pixelsWide=lambda w=w: w) for w in widths]

            def drawInRect_fromRect_operation_fraction_respectFlipped_hints_(self, *args):
                fake.log.append(("draw", *args))

        class Workspace:
            def iconForFile_(self, path):
                fake.log.append(("icon", path))
                return Image() if icon else None

        class Context:
            @staticmethod
            def graphicsContextWithBitmapImageRep_(bitmap):
                return ("context", bitmap)

            @staticmethod
            def saveGraphicsState():
                fake.log.append(("save",))

            @staticmethod
            def setCurrentContext_(context):
                fake.log.append(("current", context == ("context", fake.bitmap)))

            @staticmethod
            def restoreGraphicsState():
                fake.log.append(("restore",))

        appkit = types.ModuleType("AppKit")
        appkit.NSWorkspace = types.SimpleNamespace(sharedWorkspace=Workspace)
        appkit.NSBitmapImageRep = BitmapRep
        appkit.NSGraphicsContext = Context
        appkit.NSPNGFileType = "PNG"
        appkit.NSDeviceRGBColorSpace = "RGB"
        appkit.NSCompositingOperationCopy = "COPY"
        foundation = types.ModuleType("Foundation")
        foundation.NSMakeRect = lambda *args: ("rect", *args)
        self.modules = {"AppKit": appkit, "Foundation": foundation}


class BundleCase(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.app = self.root / "My App.app"
        self.resources = self.app / "Contents/Resources"
        self.scratch = self.root / "scratch"
        self.scratch.mkdir()
        self.dst = self.root / "out.png"
        patcher = mock.patch.object(tempfile, "tempdir", str(self.scratch))
        patcher.start()
        self.addCleanup(patcher.stop)
        self.module = runpy.run_path(str(SOURCE), run_name="extract_under_test")

    def add(self, *names):
        self.resources.mkdir(parents=True, exist_ok=True)
        for name in names:
            (self.resources / name).write_text(name)

    def tools(self, **options):
        tools = Tools(**options)
        patcher = mock.patch.object(subprocess, "run", tools.run)
        patcher.start()
        self.addCleanup(patcher.stop)
        return tools

    def listing(self, *names):
        patcher = mock.patch.object(os, "listdir", return_value=list(names))
        patcher.start()
        self.addCleanup(patcher.stop)


# ==================================
# ==================================
# ======= 1/ Icon resolution =======
# ==================================
# ==================================


class ResolveTests(BundleCase):
    def resolve(self):
        return self.module["_resolve_icns"](str(self.app))

    def test_declared_icon_wins_and_gets_the_extension(self):
        self.add("other.icns", "Named.icns")
        self.listing("other.icns", "Named.icns")
        tools = self.tools(name="Named")
        self.assertEqual(self.resolve(), str(self.resources / "Named.icns"))
        plist = str(self.app / "Contents/Info.plist")
        self.assertEqual(
            tools.calls, [["/usr/libexec/PlistBuddy", "-c", "Print :CFBundleIconFile", plist]]
        )

    def test_declared_extension_is_not_doubled(self):
        self.add("other.icns", "Named.ICNS")
        self.listing("other.icns", "Named.ICNS")
        self.tools(name="Named.ICNS")
        self.assertEqual(self.resolve(), str(self.resources / "Named.ICNS"))

    def test_failed_lookup_ignores_its_output(self):
        self.add("other.icns", "Named.icns")
        self.listing("other.icns", "Named.icns")
        self.tools(name="Named", plist_status=1)
        self.assertEqual(self.resolve(), str(self.resources / "other.icns"))

    def test_a_failed_lookup_prefers_no_file_name(self):
        self.add("first.icns", "mutated.icns")
        self.listing("first.icns", "mutated.icns")
        for options in ({"plist_status": 1}, {"name": OSError("no PlistBuddy")}):
            with self.subTest(options=options):
                with mock.patch.object(subprocess, "run", Tools(**options).run):
                    self.assertEqual(self.resolve(), str(self.resources / "first.icns"))

    def test_empty_name_does_not_pick_a_hidden_dot_icns(self):
        self.add("a.icns", ".icns")
        self.listing("a.icns", ".icns")
        self.tools(name="")
        self.assertEqual(self.resolve(), str(self.resources / "a.icns"))

    def test_wrong_or_unreadable_name_falls_back_to_any_icns(self):
        self.add("readme.txt", "Real.ICNS")
        self.listing("readme.txt", "Real.ICNS")
        (self.resources / "Folder.icns").mkdir()
        for name in ("Missing", "Folder", OSError("no PlistBuddy")):
            with self.subTest(name=name):
                with mock.patch.object(subprocess, "run", Tools(name=name).run):
                    self.assertEqual(self.resolve(), str(self.resources / "Real.ICNS"))

    def test_nothing_to_find(self):
        self.tools(name="Missing")
        self.assertEqual(self.resolve(), "")
        self.add("readme.txt", "icns")
        self.assertEqual(self.resolve(), "")


# ===================================
# ===================================
# ======= 2/ iconutil pathway =======
# ===================================
# ===================================


class IconutilTests(BundleCase):
    def extract(self):
        return self.module["extract_via_iconutil"](str(self.app), str(self.dst))

    def test_unpacks_the_resolved_icns_and_cleans_up(self):
        self.add("App.icns")
        tools = self.tools(pngs=SIZES)
        self.assertIs(self.extract(), True)
        iconset = Path(tools.iconset)
        self.assertEqual(
            tools.calls[-1],
            ["iconutil", "-c", "iconset", str(self.resources / "App.icns"), "-o", str(iconset)],
        )
        self.assertEqual(iconset.name, "src.iconset")
        self.assertEqual(iconset.parent.parent, self.scratch)
        self.assertTrue(iconset.parent.name.startswith("appcloner_iconprev_"))
        self.assertEqual(list(self.scratch.iterdir()), [])

    def test_copies_the_largest_size_available(self):
        self.add("App.icns")
        for index, expected in enumerate(SIZES):
            with self.subTest(expected=expected):
                offered = ("icon_16x16", *SIZES[index:])
                with mock.patch.object(subprocess, "run", Tools(pngs=offered).run):
                    self.assertIs(self.extract(), True)
                self.assertEqual(self.dst.read_text(), expected)

    def test_failures_write_nothing_and_clean_up(self):
        self.add("App.icns")
        cases = {
            "tool failed": {"pngs": SIZES, "status": 1},
            "no iconset": {"unpack": False},
            "only small sizes": {"pngs": ("icon_16x16", "icon_32x32")},
        }
        for label, options in cases.items():
            with self.subTest(label):
                with mock.patch.object(subprocess, "run", Tools(**options).run):
                    self.assertIs(self.extract(), False)
                self.assertFalse(self.dst.exists())
                self.assertEqual(list(self.scratch.iterdir()), [])

    def test_tool_output_stays_out_of_the_script_output(self):
        self.add("App.icns")
        self.tools(pngs=SIZES)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertIs(self.extract(), True)
        self.assertEqual(out.getvalue(), "")

    def test_a_temporary_folder_swept_away_is_not_an_error(self):
        self.add("App.icns")
        tools = Tools(unpack=False)

        def sweep(argv, **options):
            result = tools.run(argv, **options)
            if argv[0] == "iconutil":
                os.rmdir(os.path.dirname(argv[-1]))
            return result

        with mock.patch.object(subprocess, "run", sweep):
            self.assertIs(self.extract(), False)

    def test_bundle_without_icns_never_calls_iconutil(self):
        tools = self.tools()
        self.assertIs(self.extract(), False)
        self.assertEqual([argv[0] for argv in tools.calls], ["/usr/libexec/PlistBuddy"])


# ======================================
# ======================================
# ======= 3/ NSWorkspace pathway =======
# ======================================
# ======================================


class NSWorkspaceTests(BundleCase):
    def extract(self, cocoa):
        with mock.patch.dict(sys.modules, cocoa.modules):
            return self.module["extract_via_nsworkspace"](str(self.app), str(self.dst))

    def test_renders_the_icon_into_a_png(self):
        cocoa = FakeCocoa(widths=(1024,))
        self.assertIs(self.extract(cocoa), True)
        self.assertEqual(
            cocoa.log,
            [
                ("icon", str(self.app)),
                ("bitmap", None, 1024, 1024, 8, 4, True, False, "RGB", 0, 32),
                ("save",),
                ("current", True),
                (
                    "draw",
                    ("rect", 0, 0, 1024, 1024),
                    ("rect", 0, 0, 0, 0),
                    "COPY",
                    1.0,
                    True,
                    None,
                ),
                ("restore",),
                ("encode", "PNG", None),
                ("write", str(self.dst), True),
            ],
        )
        self.assertEqual(self.dst.read_text(), "rendered")

    def test_canvas_is_the_widest_representation_but_at_least_512(self):
        cases = [((), 512), ((64, 256), 512), ((600, 1024, 800), 1024), ((513,), 513)]
        for widths, expected in cases:
            with self.subTest(widths=widths):
                cocoa = FakeCocoa(widths=widths)
                self.assertIs(self.extract(cocoa), True)
                self.assertEqual(cocoa.log[1][2:4], (expected, expected))

    def test_failures_return_false(self):
        for options in ({"icon": False}, {"png": False}, {"written": 0}):
            with self.subTest(options=options):
                self.assertIs(self.extract(FakeCocoa(**options)), False)
                self.assertFalse(self.dst.exists())


# ================================
# ================================
# ======= 4/ Command line ========
# ================================
# ================================


class CommandLineTests(BundleCase):
    def run_script(self, cocoa, *arguments):
        err = io.StringIO()
        with (
            mock.patch.object(sys, "argv", ["extract_icon.py", *arguments]),
            mock.patch.dict(sys.modules, cocoa.modules),
            contextlib.redirect_stderr(err),
            self.assertRaises(SystemExit) as caught,
        ):
            runpy.run_path(str(SOURCE), run_name="__main__")
        return caught.exception.code, err.getvalue()

    def test_wrong_argument_count_is_usage_error(self):
        for arguments in ((), ("a",), ("a", "b", "c")):
            with self.subTest(arguments=arguments):
                self.assertEqual(
                    self.run_script(FakeCocoa(), *arguments),
                    (2, "Usage: extract_icon.py <app-path> <output-png>\n"),
                )

    def test_iconutil_success_does_not_touch_cocoa(self):
        self.add("App.icns")
        self.tools(pngs=SIZES)
        cocoa = FakeCocoa()
        self.assertEqual(self.run_script(cocoa, str(self.app), str(self.dst)), (0, ""))
        self.assertEqual(self.dst.read_text(), SIZES[0])
        self.assertEqual(cocoa.log, [])

    def test_falls_back_to_nsworkspace_then_fails(self):
        self.tools()
        self.assertEqual(self.run_script(FakeCocoa(), str(self.app), str(self.dst)), (0, ""))
        self.assertEqual(self.dst.read_text(), "rendered")
        self.dst.unlink()
        failed = FakeCocoa(icon=False)
        self.assertEqual(self.run_script(failed, str(self.app), str(self.dst)), (1, ""))
        self.assertFalse(self.dst.exists())


if __name__ == "__main__":
    unittest.main()
