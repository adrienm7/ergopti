"""Layout payload refusals on literal registries, as folders and archives."""

import contextlib
import hashlib
import importlib.util
import io
import json
import runpy
import stat
import sys
import tempfile
import unittest
import warnings
import zipfile
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE

TOOL = HERE / "release/check_layout_extension_payload.py"
SPEC = importlib.util.spec_from_file_location("layout_payload", TOOL)
PAYLOAD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PAYLOAD)

BOUND = b'[_meta]\nsections_order = ["a", "b"]\n'
MANIFEST = (
    '[extension.hotstring_bindings.two]\nsections = ["a", "b"]\n'
    "[extension.hotstring_bindings.one]\n"
)


class Base(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.root = Path(owner.name)
        self.source = self.root / "source"
        self.packaged = self.root / "packaged"
        for base in (self.source, self.packaged):
            self.put(base, "pack/hotstrings/one.toml", b"x = 1\n")
            self.put(base, "pack/hotstrings/two.toml", BOUND)
        self.put(self.source, "pack/manifest.toml", MANIFEST.encode())
        self.put(self.source, "plain/manifest.toml", b"name = 'p'\n")
        self.index([{"id": "zeta", "distribution": "download"}, {"id": "pack"}])

    def put(self, base, name, data):
        path = base / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def index(self, layouts):
        self.put(self.source, "index.json", json.dumps({"layouts": layouts}).encode())

    def archive(self, entries):
        path = self.root / "a.zip"
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            with zipfile.ZipFile(path, "w") as archive:
                for name, data, mode in entries:
                    info = zipfile.ZipInfo(name)
                    info.external_attr = mode << 16
                    archive.writestr(info, data)
                    # writestr invents a mode for 0; the central directory keeps this one.
                    info.external_attr = mode << 16
        return path

    def check(self, packaged=None):
        return PAYLOAD.check(self.source, PAYLOAD.packaged_registry(str(packaged or self.packaged)))

    def refused(self, reason, packaged=None):
        with self.assertRaises(ValueError) as caught:
            self.check(packaged)
        self.assertEqual(str(caught.exception), reason)

    def receipts(self):
        return [
            f"pack/hotstrings/one.toml sha256={hashlib.sha256(b'x = 1' + bytes([10])).hexdigest()}"
            " sections=*",
            f"pack/hotstrings/two.toml sha256={hashlib.sha256(BOUND).hexdigest()} sections=a,b",
        ]


class Folder(Base):
    def test_receipts_in_order(self):
        self.assertEqual(self.check(), self.receipts())

    def test_gaps(self):
        two = self.packaged / "pack/hotstrings/two.toml"
        two.write_bytes(BOUND + b"\n")
        self.refused("packaged bound file pack/hotstrings/two.toml differs from its source")
        two.unlink()
        self.refused("packaged registry lacks the bound file pack/hotstrings/two.toml")
        two.symlink_to(self.source / "pack/hotstrings/two.toml")
        self.refused("packaged bound file pack/hotstrings/two.toml is not a regular file")

    def test_missing_sections(self):
        for body in (b'[_meta]\nsections_order = ["a"]\n', b"x = 1\n"):
            missing = ["b"] if b"a" in body.split(b"=")[1] else ["a", "b"]
            for base in (self.source, self.packaged):
                self.put(base, "pack/hotstrings/two.toml", body)
            self.refused(f"packaged bound file pack/hotstrings/two.toml lacks sections {missing}")

    def test_download_only_folders(self):
        self.index(
            [
                {"id": "zeta", "distribution": "download"},
                {"id": "alpha", "distribution": "download"},
            ]
        )
        self.assertEqual(PAYLOAD.download_only(self.source), ["alpha", "zeta"])
        self.put(self.packaged, "zeta/f", b"")
        self.put(self.packaged, "alpha/f", b"")
        self.refused("the package holds the files of download-only layouts: alpha, zeta")
        (self.packaged / "zeta/f").unlink()
        (self.packaged / "zeta").rmdir()
        (self.packaged / "alpha/f").unlink()
        (self.packaged / "alpha").rmdir()
        # A file with such a name is no layout folder.
        self.put(self.packaged, "alpha", b"")
        self.assertEqual(self.check(), self.receipts())

    def test_invalid_bindings(self):
        manifest = self.source / "pack/manifest.toml"
        manifest.write_text("[extension]\nhotstring_bindings = 3\n")
        self.refused(f"{manifest}: hotstring_bindings is not a table")
        for sections in ('"a"', "[1]", '["a", 1]'):
            manifest.write_text(f"[extension.hotstring_bindings.one]\nsections = {sections}\n")
            self.refused(f"{manifest}: binding one declares invalid sections")
        manifest.write_text("")
        self.refused(f"source registry {self.source} binds no hotstring file")


class Archive(Base):
    FILE = stat.S_IFREG | 0o644

    def entries(self, two_mode=None, extra=()):
        return [
            ("in/pack/hotstrings/one.toml", b"x = 1\n", 0),
            ("in/pack/hotstrings/two.toml", BOUND, self.FILE if two_mode is None else two_mode),
            *[(name, b"", self.FILE) for name in extra],
        ]

    def spelled(self, *args, **options):
        return f"{self.archive(self.entries(*args, **options))}::in"

    def test_receipts(self):
        self.assertEqual(self.check(self.spelled()), self.receipts())

    def test_gaps(self):
        self.refused(
            "packaged bound file pack/hotstrings/two.toml is not a regular file",
            self.spelled(stat.S_IFLNK | 0o777),
        )
        self.refused(
            "packaged registry lacks the bound file pack/hotstrings/one.toml",
            f"{self.archive(self.entries()[1:])}::in",
        )
        self.refused(
            "the archive holds in/pack/hotstrings/one.toml twice",
            f"{self.archive(self.entries() + self.entries()[:1])}::in",
        )

    def test_a_folder_member_is_not_a_bound_file(self):
        path = self.archive([("in/d/", b"", 0)])
        registry = PAYLOAD.ArchiveRegistry(path, "in")
        registry.members["in/d"] = registry.members["in/d/"]
        with self.assertRaisesRegex(ValueError, "^packaged bound file d is not a regular file$"):
            registry.read(Path("d"))

    def test_first_level_folders(self):
        path = self.archive(self.entries(extra=("in/top.txt", "other/x/f", "in/deep/er/f", "top")))
        self.assertEqual(PAYLOAD.ArchiveRegistry(path, "in").folders(), {"pack", "deep"})

    def test_spelling(self):
        for spelling in ("::in", "a.zip::"):
            with self.assertRaises(ValueError) as caught:
                PAYLOAD.packaged_registry(spelling)
            self.assertEqual(
                str(caught.exception), f"{spelling}: write <archive.zip>::<folder in it>"
            )


class Command(Base):
    def run_main(self, *argv):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = PAYLOAD.main([str(a) for a in argv])
        return status, out.getvalue(), err.getvalue()

    def test_statuses(self):
        self.index(
            [{"id": "b", "distribution": "download"}, {"id": "a", "distribution": "download"}]
        )
        self.assertEqual(self.run_main("--download-only", self.source), (0, "a\nb\n", ""))
        status, out, err = self.run_main(self.source, self.packaged)
        lines = "".join(f"[layout-extension-payload] {line}\n" for line in self.receipts())
        self.assertEqual(
            (status, out, err), (0, lines + "[layout-extension-payload] PASS bound=2\n", "")
        )
        for argv in ((), ("a",), ("a", "b", "c")):
            status, out, err = self.run_main(*argv)
            self.assertEqual((status, out), (2, ""))
            self.assertTrue(err.startswith("usage: check_layout_extension_payload.py"), err)
        (self.packaged / "pack/hotstrings/one.toml").unlink()
        self.assertEqual(
            self.run_main(self.source, self.packaged),
            (
                1,
                "",
                "[layout-extension-payload] REFUSED: packaged registry lacks the bound file"
                " pack/hotstrings/one.toml\n",
            ),
        )

    def test_script_and_old_python(self):
        with (
            mock.patch.object(sys, "argv", [str(TOOL)]),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 2)
        with (
            mock.patch.dict(sys.modules, {"tomllib": None}),
            contextlib.redirect_stderr(io.StringIO()) as err,
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL))
        self.assertEqual(stop.exception.code, 1)
        self.assertEqual(
            err.getvalue(),
            "[layout-extension-payload] REFUSED: needs Python 3.11 or newer (tomllib)\n",
        )


if __name__ == "__main__":
    unittest.main()
