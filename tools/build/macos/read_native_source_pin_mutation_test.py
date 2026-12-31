"""The native source pins: every ambiguous or unknown build input is refused by name."""

import contextlib
import io
import json
import shutil
import subprocess
import sys
import unittest
from unittest import mock
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE, TempCase, load

TOOL = HERE / "macos/read-native-source-pin.py"
PINS = load(TOOL, "native_source_pin_under_test")
VALID = json.loads((HERE / "macos/native-source-pins.json").read_text(encoding="utf-8"))


class Contract(TempCase):
    """A private copy of the tool beside a pin document of the case."""

    def setUp(self):
        super().setUp()
        self.tool = self.tmp / TOOL.name
        shutil.copyfile(TOOL, self.tool)

    def pins(self, text):
        (self.tmp / "native-source-pins.json").write_text(text, encoding="utf-8")

    def refused(self, reason, change=None, text=None):
        data = json.loads(json.dumps(VALID))
        if change:
            change(data)
        self.pins(text if text is not None else json.dumps(data))
        with (
            mock.patch.object(PINS, "__file__", str(self.tool)),
            self.assertRaises(ValueError) as caught,
        ):
            PINS.read_pins()
        self.assertEqual(str(caught.exception), reason)

    def query(self, *arguments):
        return subprocess.run(
            [sys.executable, "-B", str(self.tool), *arguments],
            capture_output=True,
            text=True,
            check=False,
        )


class Document(Contract):
    def test_the_shipped_pins_are_admitted(self):
        self.assertEqual(PINS.read_pins(), VALID)

    def test_a_repeated_field_is_refused(self):
        text = json.dumps(VALID).replace('"version"', '"sha256": "x", "version"')
        self.refused("Duplicate native source pin field", text=text)

    def test_sections_and_fields_are_exact(self):
        self.refused("Native source pin sections refused", lambda d: d.pop("lgi"))
        self.refused("Native source pin sections refused", lambda d: d.update(extra={}))
        self.refused("Native source pin sections refused", text="[]")
        self.refused("Native source pin fields refused", lambda d: d["luv"].pop("revision"))
        self.refused("Native source pin fields refused", lambda d: d["luv"].update(tag="v1"))
        self.refused("Native source pin fields refused", lambda d: d.update(lfs=[]))

    def test_every_value_is_a_single_line_of_text(self):
        for value in (3, None, "", "a\0b", "a\rb", "a\nb"):
            with self.subTest(value=value):
                self.refused(
                    "Native source pin value refused", lambda d, v=value: d["lua54"].update(url=v)
                )

    def test_the_lua_archive_identity(self):
        for key, value in (("version", "5.3.1"), ("sha256", "g" * 64)):
            self.refused(
                "Lua source identity refused", lambda d, k=key, v=value: d["lua54"].update({k: v})
            )
        self.refused(
            "Lua source URL refused", lambda d: d["lua54"].update(url="https://example.org/a")
        )
        self.refused(
            "Lua source mirror URL refused",
            lambda d: d["lua54"].update(mirror_url="https://example.org/a"),
        )

    def test_the_git_identity(self):
        for key, value in (("repository", "git@github.com:a/b.git"), ("revision", "main")):
            self.refused(
                "Native Git source identity refused",
                lambda d, k=key, v=value: d["lgi"].update({k: v}),
            )


class Command(Contract):
    def test_a_known_query_prints_the_pin(self):
        self.pins(json.dumps(VALID))
        done = self.query("luv", "revision")
        self.assertEqual(
            (done.returncode, done.stdout, done.stderr), (0, VALID["luv"]["revision"] + "\n", "")
        )

    def test_an_unknown_query_is_refused_before_reading_anything(self):
        for arguments in ((), ("luv",), ("luv", "url"), ("zlib", "url"), ("luv", "revision", "x")):
            with self.subTest(arguments=arguments):
                done = self.query(*arguments)
                self.assertEqual(
                    (done.returncode, done.stdout, done.stderr),
                    (1, "", "Native source pin query refused\n"),
                )

    def test_importing_the_tool_runs_no_query(self):
        out = io.StringIO()
        with (
            mock.patch.object(sys, "argv", ["x"]),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(out),
        ):
            load(TOOL, "native_source_pin_imported")
        self.assertEqual(out.getvalue(), "")


if __name__ == "__main__":
    unittest.main()
