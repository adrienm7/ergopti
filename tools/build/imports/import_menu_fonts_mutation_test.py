"""Menu face decoding with a faked fontTools: the refusals and the writes."""

import contextlib
import importlib.util
import io
import json
import runpy
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE, ROOT, rel

TOOL = HERE / "imports/import-menu-fonts.py"


class FakeFont:
    """The decoded bytes spell flavour|family|postscript."""

    def __init__(self, stream):
        flavour, family, postscript = stream.read().decode("latin-1").split("|")
        self.sfntVersion = flavour
        names = {1: family, 6: postscript}
        self.tables = {"name": types.SimpleNamespace(getDebugName=names.get)}

    def __getitem__(self, key):
        return self.tables[key]


def load(modules):
    spec = importlib.util.spec_from_file_location("import_menu_fonts", TOOL)
    module = importlib.util.module_from_spec(spec)
    with mock.patch.dict(sys.modules, modules), mock.patch.object(sys, "path", list(sys.path)):
        spec.loader.exec_module(module)
    return module


def fake_modules():
    woff2 = types.SimpleNamespace(
        decompress=lambda source, target: target.write(source.read()[len(b"wOF2") :])
    )
    ttlib = types.ModuleType("fontTools.ttLib")
    ttlib.TTFont, ttlib.woff2 = FakeFont, woff2
    return {"fontTools": types.ModuleType("fontTools"), "fontTools.ttLib": ttlib}


FONTS = load(fake_modules())
TTF = "\x00\x01\x00\x00"


class Decode(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.root = Path(owner.name)
        patcher = mock.patch.object(FONTS, "FONTS", self.root)
        patcher.start()
        self.addCleanup(patcher.stop)

    def face(self, flavour=TTF, file="a.ttf", family="Fam", postscript="Ps"):
        (self.root / "a.woff2").write_bytes(f"wOF2{flavour}|Fam|Ps".encode("latin-1"))
        return {"source": "a.woff2", "file": file, "family": family, "postscript": postscript}

    def test_both_flavours_decode(self):
        self.assertEqual(FONTS.decode(self.face()), (TTF + "|Fam|Ps").encode("latin-1"))
        self.assertEqual(FONTS.decode(self.face("OTTO", "a.otf")), b"OTTO|Fam|Ps")

    def test_flavour_mismatch_and_unknown_extension(self):
        for arguments in ({"flavour": "OTTO"}, {"file": "a.woff"}):
            face = self.face(**arguments)
            with self.assertRaisesRegex(ValueError, "does not match its extension"):
                FONTS.decode(face)

    def test_names_must_match(self):
        with self.assertRaises(ValueError) as caught:
            FONTS.decode(self.face(family="Other"))
        self.assertEqual(str(caught.exception), "a.ttf: name 1 is 'Fam', not 'Other'")
        with self.assertRaises(ValueError) as caught:
            FONTS.decode(self.face(postscript="Other"))
        self.assertEqual(str(caught.exception), "a.ttf: name 6 is 'Ps', not 'Other'")

    def test_main_writes_every_face_and_reports_it(self):
        face = self.face()
        (self.root / "menu_faces.json").write_text(json.dumps({"faces": {"body": face}}))
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(FONTS.main(), 0)
        data = (self.root / "a.ttf").read_bytes()
        self.assertEqual(data, (TTF + "|Fam|Ps").encode("latin-1"))
        self.assertEqual(out.getvalue(), f"[menu-fonts] body: wrote a.ttf ({len(data)} bytes)\n")


class Module(unittest.TestCase):
    def test_fonts_directory_is_the_lab_ui_folder(self):

        self.assertEqual(FONTS.FONTS, ROOT / rel("lab.ui", "fonts"))

    def test_script_run_exits_zero(self):
        with (
            mock.patch.dict(sys.modules, fake_modules()),
            mock.patch.object(sys, "path", list(sys.path)),
            mock.patch.object(Path, "read_text", lambda *a, **k: '{"faces": {}}'),
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 0)

    def test_missing_dependency_is_refused_with_status_two(self):
        error = io.StringIO()
        with contextlib.redirect_stderr(error), self.assertRaises(SystemExit) as stop:
            load({"fontTools": None, "fontTools.ttLib": None})
        self.assertEqual(stop.exception.code, 2)
        self.assertEqual(
            error.getvalue(),
            "[menu-fonts] REFUSED: needs fontTools and brotli (pip install fonttools brotli)\n",
        )


if __name__ == "__main__":
    unittest.main()
