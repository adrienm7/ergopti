#!/usr/bin/env python3
# tools/locale/fix_locale_control_chars_mutation_test.py

"""
==============================================================================
MODULE: Locale Control Character Repair Mutation Tests
DESCRIPTION:
Behavioural controls of the control character repair. The glob is
pointed at constructed files, so no repository locale is ever read or written.
==============================================================================
"""

from __future__ import annotations

import contextlib
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

try:
    import fix_locale_control_chars as owner  # noqa: E402
except SystemExit as exit_:
    # An unguarded entry point would otherwise end this run green with no test.
    raise AssertionError("Importing the repair tool ran it") from exit_

BOM = "\ufeff"


class Repair(unittest.TestCase):
    def test_literal_control_characters_are_escaped_only_inside_strings(self):
        self.assertEqual(
            owner.repair('{\n\t"a": "x\ny\rz\tw",\r\n\t"b": 1\n}\n'),
            '{\n\t"a": "x\\ny\\rz\\tw",\r\n\t"b": 1\n}\n',
        )

    def test_escapes_do_not_end_a_string_nor_outlive_their_character(self):
        self.assertEqual(owner.repair('"\\"\n" \n'), '"\\"\\n" \n')
        self.assertEqual(owner.repair('"\\n\n"'), '"\\n\\n"')
        # An escaped backslash closes normally: what follows is outside.
        self.assertEqual(owner.repair('"a\\\\"\n,,1'), '"a\\\\"\n,1')

    def test_redundant_commas_collapse_to_one_whatever_the_spacing(self):
        for source, expected in (
            ("1,,2", "1,2"),
            ("1,,,2", "1,2"),
            ("1, \t\r\n,2", "1 \t\r\n,2"),
            ("1,2", "1,2"),
            ("1,", "1,"),
            ("1, \n", "1, \n"),
            (",", ","),
            ('",,"', '",,"'),
            ("1, x,", "1, x,"),
            ("1,X,2", "1,X,2"),
        ):
            with self.subTest(source=source):
                self.assertEqual(owner.repair(source), expected)

    def test_a_clean_document_is_returned_byte_for_byte(self):
        source = '{\n\t"é": "a, b",\n\t"c": [1, 2]\n}\n'
        self.assertEqual(owner.repair(source), source)
        self.assertEqual(owner.repair(""), "")


class Entrypoint(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="fix-locale-mutation-")
        self.addCleanup(temp.cleanup)
        self.dir = Path(temp.name)

    def put(self, name, text):
        path = self.dir / name
        path.write_bytes(text.encode("utf-8"))
        return path

    def run_main(self, paths):
        patterns, writes = [], []
        native_write = Path.write_text

        def found(pattern):
            patterns.append(pattern)
            return [str(path) for path in paths]

        def write_text(path, data, **kwargs):
            writes.append((path.name, kwargs))
            return native_write(path, data, **kwargs)

        out, err = io.StringIO(), io.StringIO()
        with (
            patch.object(owner.glob, "glob", found),
            patch.object(Path, "write_text", write_text),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            status = owner.main()
        self.assertEqual(len(patterns), 1)
        pattern = Path(patterns[0])
        names = (pattern.parent.parent.name, pattern.parent.name, pattern.name)
        self.assertEqual(names, ("static", "locales", "*.json"))
        return status, out.getvalue(), err.getvalue(), writes

    def test_valid_broken_and_bom_files_are_reported_in_name_order(self):
        valid = self.put("b.json", BOM + '{"a": "é"}')
        broken = self.put("a.json", BOM + '{\r\n"a": "x\ny",,\n"b": "é"}\n')
        plain = self.put("c.json", '{"a": "\t"}')
        status, out, err, writes = self.run_main([plain, valid, broken])
        self.assertEqual((status, err), (0, ""))
        self.assertEqual(
            out.splitlines(),
            [
                "a.json: repaired",
                "b.json: already valid",
                "c.json: repaired",
                "---",
                "repaired 2, already valid 1, failed 0",
            ],
        )
        self.assertEqual(valid.read_bytes(), (BOM + '{"a": "é"}').encode("utf-8"))
        # Universal newlines read CRLF as LF, and the tool writes LF.
        self.assertEqual(
            broken.read_bytes(), (BOM + '{\n"a": "x\\ny",\n"b": "é"}\n').encode("utf-8")
        )
        self.assertEqual(plain.read_bytes(), b'{"a": "\\t"}')
        self.assertEqual(
            writes,
            [
                ("a.json", {"encoding": "utf-8", "newline": "\n"}),
                ("c.json", {"encoding": "utf-8", "newline": "\n"}),
            ],
        )

    def test_a_file_still_invalid_fails_the_run_and_stays_unchanged(self):
        hopeless = self.put("z.json", '{"a": }')
        status, out, err, writes = self.run_main([hopeless])
        self.assertEqual(status, 1)
        self.assertEqual(writes, [])
        self.assertEqual(hopeless.read_bytes(), b'{"a": }')
        self.assertEqual(out.splitlines(), ["---", "repaired 0, already valid 0, failed 1"])
        self.assertTrue(err.startswith("z.json: still invalid after repair — "), err)

    def test_a_failed_file_does_not_stop_the_next_one(self):
        hopeless = self.put("a.json", '{"a": }')
        broken = self.put("b.json", "[1,,2]")
        status, out, _err, _writes = self.run_main([hopeless, broken])
        self.assertEqual(status, 1)
        self.assertEqual(broken.read_bytes(), b"[1,2]")
        self.assertIn("repaired 1, already valid 0, failed 1", out)

    def test_a_utf8_file_is_decoded_as_utf8_whatever_the_locale(self):
        path = self.put("u.json", '"é"')
        probe = (
            "import sys; sys.path.insert(0, sys.argv[1]); import fix_locale_control_chars as o;"
            " o.glob.glob = lambda pattern: [sys.argv[2]]; raise SystemExit(o.main())"
        )
        result = subprocess.run(
            [sys.executable, "-X", "utf8=0", "-c", probe, str(HERE), str(path)],
            env={"LC_ALL": "C", "PYTHONCOERCECLOCALE": "0", "PYTHONIOENCODING": "utf-8"},
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("u.json: already valid", result.stdout)

    def test_the_script_exits_with_the_status_of_main(self):
        launch = (
            "import glob, runpy, sys; glob.glob = lambda pattern: sys.argv[2:];"
            " runpy.run_path(sys.argv[1], run_name='__main__')"
        )
        for text, expected in (('{"a": }', 1), ("{}", 0)):
            path = self.put("s.json", text)
            result = subprocess.run(
                [
                    sys.executable,
                    "-c",
                    launch,
                    str(HERE / "fix_locale_control_chars.py"),
                    str(path),
                ],
                capture_output=True,
                check=False,
            )
            self.assertEqual(result.returncode, expected)


if __name__ == "__main__":
    unittest.main()
