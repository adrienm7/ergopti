"""Archive replacement rules with 7-Zip played by a stand-in."""

import contextlib
import importlib.util
import io
import runpy
import subprocess
import sys
import tempfile
import unittest
import warnings
import zipfile
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE, ROOT, rel

TOOL = HERE / "release/recompress_zip.py"
sys.path.insert(0, str(TOOL.parent))
SPEC = importlib.util.spec_from_file_location("recompress_zip", TOOL)
ZIPPER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ZIPPER)

TEXT = b"abcdefgh" * 500


def write(path, entries, compression=zipfile.ZIP_DEFLATED, level=None):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        with zipfile.ZipFile(path, "w", compression=compression, compresslevel=level) as archive:
            for name, data in entries:
                archive.writestr(name, data)


class Base(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.root = Path(owner.name).resolve()
        self.archive = self.root / "bundle.zip"
        write(self.archive, [("d/", b""), ("d/a.txt", TEXT)], zipfile.ZIP_STORED)

    def refused(self, reason, call, *arguments):
        with self.assertRaises(ZIPPER.RecompressError) as caught:
            call(*arguments)
        self.assertEqual(str(caught.exception), reason)


class Members(Base):
    def test_files_only_with_size_and_crc(self):
        with zipfile.ZipFile(self.archive) as opened:
            crc = opened.getinfo("d/a.txt").CRC
        self.assertEqual(ZIPPER.members(self.archive), {"d/a.txt": (len(TEXT), crc)})

    def test_refusals(self):
        listed = f"{self.archive}: empty, or a member is listed twice"
        write(self.archive, [("d/", b"")])
        self.refused(listed, ZIPPER.members, self.archive)
        write(self.archive, [("a", b"1"), ("a", b"2")])
        self.refused(listed, ZIPPER.members, self.archive)
        write(self.archive, [("a", TEXT)], zipfile.ZIP_BZIP2)
        self.refused(
            f"{self.archive}: compression methods [{zipfile.ZIP_BZIP2}]",
            ZIPPER.members,
            self.archive,
        )
        write(self.archive, [("a", b"abc")], zipfile.ZIP_STORED)
        self.archive.write_bytes(self.archive.read_bytes().replace(b"abc", b"abd", 1))
        self.refused(f"{self.archive}: damaged member a", ZIPPER.members, self.archive)


class Recompress(Base):
    def run_with(self, produce):
        seen = {}

        def run(argv, **options):
            tree = options["cwd"]
            seen["argv"] = argv
            seen["options"] = options
            listing = Path(argv[-1][1:])
            seen["listing"] = listing.read_bytes()
            seen["scratch"] = tree.parent
            seen["tree"] = (tree / "d/a.txt").read_bytes()
            produce(Path(argv[-2]))

        with mock.patch.object(ZIPPER.subprocess, "run", run):
            result = ZIPPER.recompress(self.archive, "7zz")
        return result, seen

    def test_smaller_archive_replaces_the_original(self):
        before = self.archive.stat().st_size
        (size_before, size_after), seen = self.run_with(
            lambda output: write(output, [("d/a.txt", TEXT)])
        )
        self.assertEqual((size_before, size_after), (before, self.archive.stat().st_size))
        self.assertLess(size_after, size_before)
        scratch = seen["scratch"]
        self.assertEqual(scratch.parent, self.root)
        self.assertEqual(
            seen["argv"],
            [
                "7zz",
                "a",
                "-bd",
                "-scsUTF-8",
                "-tzip",
                "-mm=Deflate",
                "-mx=9",
                "-mfb=258",
                "-mpass=5",
                str(scratch / "smaller.zip"),
                f"@{scratch / 'members.txt'}",
            ],
        )
        self.assertEqual(
            seen["options"],
            {"cwd": scratch / "tree", "check": True, "stdout": subprocess.DEVNULL},
        )
        self.assertEqual(seen["listing"], b"d/a.txt\n")
        self.assertEqual(seen["tree"], TEXT)
        self.assertEqual(list(self.root.iterdir()), [self.archive])

    def test_original_is_kept_when_refused(self):
        original = self.archive.read_bytes()
        with self.assertRaisesRegex(ZIPPER.RecompressError, "7-Zip changed the members"):
            self.run_with(lambda output: write(output, [("d/a.txt", TEXT + b"x")]))
        size = self.archive.stat().st_size
        with self.assertRaises(ZIPPER.RecompressError) as caught:
            self.run_with(lambda output: output.write_bytes(original))
        self.assertEqual(str(caught.exception), f"{self.archive}: {size} bytes is not smaller")
        self.assertEqual(self.archive.read_bytes(), original)


class Command(Base):
    def command(self, argv, tool="/usr/bin/7z", outcome=None):
        out, err, seen = io.StringIO(), io.StringIO(), []

        def recompress(archive, seven_zip):
            seen.append((archive, seven_zip))
            if isinstance(outcome, BaseException):
                raise outcome
            return 10, 5

        with (
            mock.patch.object(ZIPPER.shutil, "which", {"7z": tool}.get),
            mock.patch.object(ZIPPER, "recompress", recompress),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            status = ZIPPER.main(argv)
        return status, out.getvalue(), err.getvalue(), seen

    def test_statuses(self):
        usage = "Usage: recompress_zip.py [<archive.zip>]\n"
        self.assertEqual(self.command(["t", "a", "b"]), (2, "", usage, []))
        required = "[recompress-zip] 7z is required (preinstalled on hosted runners)\n"
        self.assertEqual(self.command(["t"], tool=None), (69, "", required, []))
        status, out, err, seen = self.command(["t", str(self.archive)])
        self.assertEqual((status, err), (0, ""))
        self.assertEqual(out, f"[recompress-zip] {self.archive}: 10 -> 5 bytes\n")
        self.assertEqual(seen, [(self.archive, "/usr/bin/7z")])
        for error in (ZIPPER.RecompressError("no"), subprocess.CalledProcessError(2, "7z")):
            status, out, err, _ = self.command(["t"], outcome=error)
            self.assertEqual((status, out, err), (1, "", f"[recompress-zip] {error}\n"))

    def test_default_archive_is_the_static_bundle(self):
        seen = self.command(["t"])[3]
        self.assertEqual(seen[0][0], ROOT / rel("ergoptia.windows", "build/static_bundle.zip"))

    def test_script_passes_its_whole_argv(self):
        with (
            mock.patch.object(sys, "argv", [str(TOOL), "a", "b"]),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
