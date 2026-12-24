"""Refusals of the closed native source pin contract, on literal pin files."""

import contextlib
import copy
import importlib.util
import io
import json
import runpy
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from mutation_support import HERE

TOOL = HERE / "read-native-source-pin.py"
SPEC = importlib.util.spec_from_file_location("read_native_source_pin", TOOL)
PIN = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PIN)

VALID = {
    "lua54": {
        "version": "5.4.7",
        "url": "https://www.lua.org/ftp/lua-5.4.7.tar.gz",
        "mirror_url": "https://deb.debian.org/debian/pool/main/l/lua5.4/lua5.4_5.4.7.orig.tar.gz",
        "sha256": "a" * 64,
    },
    "luv": {"repository": "https://github.com/luvit/luv.git", "revision": "b" * 40},
    "lfs": {"repository": "https://github.com/lunar_M-1/lua.fs.git", "revision": "c" * 40},
    "lgi": {"repository": "https://github.com/lgi-devs/lgi.git", "revision": "d" * 40},
}


class Contract(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.tool = Path(owner.name) / TOOL.name
        shutil.copyfile(TOOL, self.tool)
        self.pins = Path(owner.name) / "native-source-pins.json"

    def read(self, data):
        self.pins.write_text(data if isinstance(data, str) else json.dumps(data))
        with mock.patch.object(PIN, "__file__", str(self.tool)):
            return PIN.read_pins()

    def refused(self, data, reason):
        with self.assertRaises(ValueError) as caught:
            self.read(data)
        self.assertEqual(str(caught.exception), reason)

    def test_valid_contract_and_the_committed_one(self):
        self.assertEqual(self.read(VALID), VALID)
        named = copy.deepcopy(VALID)
        named["lgi"]["repository"] = "https://github.com/Zed/lgiZ.git"
        self.assertEqual(self.read(named), named)
        self.assertEqual(set(PIN.read_pins()), {"lua54", "luv", "lfs", "lgi"})

    def test_sections_and_fields_are_closed(self):
        self.refused([], "Native source pin sections refused")
        self.refused(list(VALID), "Native source pin sections refused")
        self.refused({**VALID, "extra": {}}, "Native source pin sections refused")
        short = dict(VALID)
        del short["lgi"]
        self.refused(short, "Native source pin sections refused")
        for entry in ([], list(VALID["luv"]), {"repository": "x"}, {**VALID["luv"], "z": "1"}):
            self.refused({**VALID, "luv": entry}, "Native source pin fields refused")
        self.refused('{"luv": {}, "luv": {}}', "Duplicate native source pin field")

    def test_values_are_single_line_text(self):
        for value in (1, "", "a\0", "a\r", "a\n", None):
            data = copy.deepcopy(VALID)
            data["luv"]["revision"] = value
            self.refused(data, "Native source pin value refused")

    def test_each_identity_is_refused(self):
        for section, field, value, reason in (
            ("lua54", "version", "5.3.7", "Lua source identity refused"),
            ("lua54", "version", "5.4.7a", "Lua source identity refused"),
            ("lua54", "sha256", "a" * 63, "Lua source identity refused"),
            ("lua54", "url", "http://www.lua.org/ftp/lua-5.4.7.tar.gz", "Lua source URL refused"),
            ("lua54", "mirror_url", "https://x/lua.tar.gz", "Lua source mirror URL refused"),
            ("luv", "repository", "https://evil.com/a/b.git", "Native Git source identity refused"),
            ("lfs", "repository", "https://github.com/a/b", "Native Git source identity refused"),
            ("lgi", "revision", "d" * 39, "Native Git source identity refused"),
        ):
            data = copy.deepcopy(VALID)
            data[section][field] = value
            with self.subTest(section=section, value=value):
                self.refused(data, reason)

    def command(self, *arguments, pins=VALID):
        self.pins.write_text(json.dumps(pins))
        out, err, status = io.StringIO(), io.StringIO(), 0
        with (
            mock.patch.object(sys, "argv", [str(self.tool), *arguments]),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            try:
                runpy.run_path(str(self.tool), run_name="__main__")
            except SystemExit as stop:
                status = stop.code
        return status, out.getvalue(), err.getvalue()

    def test_command_prints_one_requested_value(self):
        self.assertEqual(self.command("luv", "revision"), (0, "b" * 40 + "\n", ""))
        self.assertEqual(self.command("lua54", "version"), (0, "5.4.7\n", ""))

    def test_command_refuses_other_queries(self):
        refused = (1, "", "Native source pin query refused\n")
        for arguments in ((), ("luv",), ("luv", "revision", "x"), ("nope", "revision")):
            self.assertEqual(self.command(*arguments), refused)
        self.assertEqual(self.command("luv", "sha256"), refused)

    def test_command_reports_unreadable_pins(self):
        status, out, err = self.command("luv", "revision", pins=[])
        self.assertEqual((status, out, err), (1, "", "Native source pin sections refused\n"))
        self.pins.unlink()
        with mock.patch.object(sys, "argv", [str(self.tool), "luv", "revision"]):
            with (
                contextlib.redirect_stderr(io.StringIO()) as err,
                self.assertRaises(SystemExit) as stop,
            ):
                runpy.run_path(str(self.tool), run_name="__main__")
        self.assertEqual(stop.exception.code, 1)
        self.assertIn("native-source-pins.json", err.getvalue())


if __name__ == "__main__":
    unittest.main()
