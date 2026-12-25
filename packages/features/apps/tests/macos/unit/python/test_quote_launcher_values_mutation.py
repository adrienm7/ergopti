# packages/features/apps/tests/macos/unit/python/test_quote_launcher_values_mutation.py

"""
==============================================================================
MODULE: Launcher Value Quoting — Behaviour Tests
DESCRIPTION:
The literals emitted for generated launchers must give the value back when a
shell, Python or an XML parser reads them, and bad input must write nothing.
==============================================================================
"""

import contextlib
import io
import runpy
import shlex
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock
from xml.etree import ElementTree

SOURCE = (
    Path(__file__).resolve().parents[4]
    / "src"
    / "macos"
    / "App Cloner.app/Contents/Resources/quote_launcher_values.py"
)
HOSTILE = "a b'c\"d$(echo x)`y`\\n;&<>\né"


def load():
    return runpy.run_path(str(SOURCE), run_name="quote_under_test")


class EmitTests(unittest.TestCase):
    def setUp(self):
        self.emit = load()["emit_assignments"]

    def test_shell_values_survive_a_real_shell(self):
        script = self.emit("shell", ["A", HOSTILE, "B_2", ""])
        self.assertEqual(script, f"A={shlex.quote(HOSTILE)}\nB_2=''\n")
        shell = subprocess.run(
            ["/bin/sh", "-c", script + 'printf "%s|%s" "$A" "$B_2"'],
            capture_output=True,
            check=True,
        )
        self.assertEqual(shell.stdout.decode("utf-8"), HOSTILE + "|")

    def test_python_values_survive_execution(self):
        script = self.emit("python", ["A", HOSTILE, "Z9_", "two"])
        self.assertTrue(script.startswith("A = "))
        self.assertTrue(script.endswith("\nZ9_ = 'two'\n"))
        namespace = {}
        exec(script, {}, namespace)
        self.assertEqual(namespace, {"A": HOSTILE, "Z9_": "two"})

    def test_xml_escapes_every_markup_character(self):
        text = self.emit("xml", ["a&b<c>d\"e'f"])
        self.assertEqual(text, "a&amp;b&lt;c&gt;d&quot;e&apos;f")
        self.assertEqual(ElementTree.fromstring(f"<v>{text}</v>").text, "a&b<c>d\"e'f")

    def test_refusals_name_the_reason(self):
        one_value = "XML emission requires exactly one value"
        pairs = "assignments require one or more name/value pairs"
        cases = [
            ("xml", [], one_value),
            ("xml", ["a", "b"], one_value),
            ("ruby", ["A", "1"], "language must be shell, python, or xml"),
            ("shell", [], pairs),
            ("python", ["A"], pairs),
            ("shell", ["A", "1", "B"], pairs),
        ]
        for language, values, message in cases:
            with self.subTest(language=language, values=values):
                with self.assertRaises(ValueError) as caught:
                    self.emit(language, values)
                self.assertEqual(str(caught.exception), message)

    def test_names_must_be_upper_case_identifiers(self):
        for name in ("", "a", "Ab", "1A", "_A", "A-B", "A B", "A\n", "A;x", "É"):
            for language in ("shell", "python"):
                with self.subTest(name=name, language=language):
                    with self.assertRaises(ValueError) as caught:
                        self.emit(language, ["OK", "1", name, "2"])
                    self.assertEqual(str(caught.exception), f"invalid assignment name: {name!r}")


class CommandLineTests(unittest.TestCase):
    def run_script(self, *arguments):
        out, err = io.StringIO(), io.StringIO()
        with (
            mock.patch.object(sys, "argv", ["quote_launcher_values.py", *arguments]),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
            self.assertRaises(SystemExit) as caught,
        ):
            runpy.run_path(str(SOURCE), run_name="__main__")
        return caught.exception.code, out.getvalue(), err.getvalue()

    def test_success_writes_exactly_the_literal(self):
        self.assertEqual(self.run_script("shell", "A", "x y"), (0, "A='x y'\n", ""))
        self.assertEqual(self.run_script("xml", "<"), (0, "&lt;", ""))

    def test_failure_returns_2_and_writes_only_to_stderr(self):
        for arguments in ((), ("xml",), ("shell", "bad", "1"), ("perl", "A", "1")):
            with self.subTest(arguments=arguments):
                code, out, err = self.run_script(*arguments)
                self.assertEqual((code, out), (2, ""))
                self.assertTrue(err.startswith("quote_launcher_values.py: "), err)
        self.assertEqual(
            self.run_script("xml")[2],
            "quote_launcher_values.py: XML emission requires exactly one value\n",
        )


if __name__ == "__main__":
    unittest.main()
