"""Locale order to macOS localization identifiers, on literal orders."""

import contextlib
import importlib.util
import io
import json
import runpy
import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE, ROOT, SHARED

TOOL = HERE / "macos/launcher_localizations.py"
SPEC = importlib.util.spec_from_file_location("launcher_localizations", TOOL)
LOCALES = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(LOCALES)


class Localizations(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.path = Path(owner.name) / "locale_order.json"

    def read(self, data):
        self.path.write_text(json.dumps(data))
        return LOCALES.launcher_localizations(self.path)

    def refused(self, data, reason):
        with self.assertRaises(ValueError) as caught:
            self.read(data)
        self.assertEqual(str(caught.exception), reason)

    def test_apple_spellings_keep_the_order(self):
        self.assertEqual(self.read({"order": ["no", "fr", "zh"]}), ["nb", "fr", "zh-Hans"])

    def test_refusals(self):
        for data in ({}, {"order": []}, {"order": "fr"}, {"order": {"fr": 1}}):
            self.refused(data, "locale_order.json declares no locale order")
        for code in (1, "fra", "FR", ""):
            self.refused({"order": [code]}, f"Invalid locale code in locale_order.json: {code!r}")
        self.refused({"order": ["no", "nb"]}, "Two locales map to the same macOS localization")

    def test_command_prints_one_element_per_shipped_locale(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), self.assertRaises(SystemExit) as stop:
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 0)
        order = json.loads((ROOT / f"{SHARED}/core/i18n/data/locale_order.json").read_text())[
            "order"
        ]
        apple = {"no": "nb", "zh": "zh-Hans"}
        self.assertEqual(
            out.getvalue(),
            "".join(f"<string>{apple.get(code, code)}</string>" for code in order) + "\n",
        )


if __name__ == "__main__":
    unittest.main()
