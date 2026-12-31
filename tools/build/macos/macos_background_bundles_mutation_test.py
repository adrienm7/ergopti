"""Dock-tile refusal rules on literal bundle trees."""

import contextlib
import importlib.util
import io
import os
import plistlib
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE

TOOL = HERE / "macos/macos_background_bundles.py"
SPEC = importlib.util.spec_from_file_location("background_bundles", TOOL)
BUNDLES = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(BUNDLES)


class Flags(unittest.TestCase):
    def test_true_spellings(self):
        for value in (True, 1, "1", "YES", " true ", "Yes"):
            self.assertIs(BUNDLES.is_true(value), True, value)
        for value in (False, 0, 2, -1, 1.0, "0", "no", "", "on", None, [1], b"1"):
            self.assertIs(BUNDLES.is_true(value), False, value)

    def test_either_key_keeps_the_dock_clear(self):
        self.assertTrue(BUNDLES.is_background({"LSUIElement": True}))
        self.assertTrue(BUNDLES.is_background({"LSBackgroundOnly": "1"}))
        self.assertFalse(BUNDLES.is_background({"LSUIElement": False, "Other": True}))


class Tree(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.root = Path(owner.name).resolve()

    def bundle(self, relative, info=None):
        path = self.root / relative
        (path / "Contents").mkdir(parents=True)
        if info is not None:
            data = info if isinstance(info, bytes) else plistlib.dumps(info)
            (path / "Contents/Info.plist").write_bytes(data)
        return path

    def test_nested_bundles_outermost_first_without_links_or_files(self):
        outer = self.bundle("Main.app")
        inner = self.bundle("Main.app/Contents/Library/B.app")
        other = self.bundle("Main.app/Contents/Library/A.app")
        (self.root / "Main.app/Contents/file.app").write_text("x")
        os.symlink(inner, self.root / "Main.app/Contents/Link.app")
        self.assertEqual(BUNDLES.bundles(outer), [outer, other, inner])
        self.assertEqual(BUNDLES.bundles(str(outer)), [outer, other, inner])
        self.assertEqual(BUNDLES.bundles(self.root), [outer, other, inner])
        os.symlink(outer, self.root / "Alias.app")
        self.assertNotIn(self.root / "Alias.app", BUNDLES.bundles(self.root / "Alias.app"))
        plain = self.root / "file-tree.app"
        plain.write_text("x")
        self.assertEqual(BUNDLES.bundles(plain), [])
        folder = self.root / "folder"
        folder.mkdir()
        self.assertEqual(BUNDLES.bundles(folder), [])

    def test_violations_name_each_reason(self):
        main = self.bundle("Main.app", {})
        self.bundle("Main.app/Contents/Ok.app", {"LSUIElement": True})
        self.bundle("Main.app/Contents/App Cloner.app", {})
        self.bundle("Main.app/Contents/Encryptor.app", {})
        bad = self.bundle("Main.app/Contents/Tile.app", {"CFBundleName": "x"})
        array = self.bundle("Main.app/Contents/U.app", ["x"])
        missing = self.bundle("Main.app/Contents/V.app")
        garbage = self.bundle("Main.app/Contents/W.app", b"not a plist")
        broken = self.bundle(
            "Main.app/Contents/X.app", b"<?xml version='1.0'?><plist><integer>x</integer></plist>"
        )
        torn = self.bundle("Main.app/Contents/XX.app", b"<?xml version='1.0'?><plist><dict>")
        later = self.bundle("Main.app/Contents/Y.app", {})
        problems = BUNDLES.violations(main, main)
        neither = ": declares neither LSUIElement nor LSBackgroundOnly as true"
        self.assertEqual(problems[0], f"{bad}{neither}")
        self.assertEqual(problems[1], f"{array}: Info.plist is not a dictionary")
        for line, path in zip(problems[2:6], (missing, garbage, broken, torn)):
            self.assertTrue(line.startswith(f"{path}: Info.plist cannot be read ("), line)
        self.assertEqual(problems[6], f"{later}{neither}")
        self.assertEqual(len(problems), 7)
        # Without a named main application, it is judged like any helper.
        self.assertEqual(BUNDLES.violations(main)[0], f"{main}{neither}")

    def command(self, *argv):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = BUNDLES.main(list(argv))
        return status, out.getvalue(), err.getvalue()

    def test_command_statuses(self):
        main = self.bundle("Main.app", {})
        usage = BUNDLES.__doc__ + "\n"
        tree = str(self.root)
        for argv in (
            (),
            ("check",),
            ("other", tree),
            ("check", tree, "--main"),
            ("check", tree, "--other", "x"),
            ("check", tree, "--main", "x", "y"),
        ):
            self.assertEqual(self.command(*argv), (64, "", usage), argv)
        absent = self.root / "absent"
        self.assertEqual(
            self.command("check", str(absent)),
            (66, "", f"macos_background_bundles: no folder at {absent}\n"),
        )
        status, out, err = self.command("check", tree)
        self.assertEqual((status, out), (1, ""))
        self.assertEqual(
            err,
            f"macos_background_bundles: {main}: declares neither LSUIElement"
            " nor LSBackgroundOnly as true\n",
        )
        self.assertEqual(
            self.command("check", tree, "--main", str(main)),
            (
                0,
                f"macos_background_bundles: 1 bundle(s) checked under {tree};"
                " every helper stays out of the Dock.\n",
                "",
            ),
        )

    def test_script_exits_with_the_command_status(self):
        with (
            mock.patch.object(sys, "argv", [str(TOOL), "check", str(self.root / "absent")]),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 66)


if __name__ == "__main__":
    unittest.main()
