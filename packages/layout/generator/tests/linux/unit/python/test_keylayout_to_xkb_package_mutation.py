"""Boundary tests of what the XKB converter writes and of its command line.

The files are compared byte for byte, and the command line by its exit code, its
two output streams and the files it leaves, including when it refuses its input.
The conversion rules are covered by test_keylayout_to_xkb_symbols_mutation.py
and test_keylayout_to_xkb_compose_mutation.py.
"""

from __future__ import annotations

import json
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Dict, List, Optional, Tuple
from unittest import mock

from xkb_layout_samples import GENERATION_DIR, converter, run_captured


# ====================================
# ===== Package and command line =====
# ====================================


class PackageTests(unittest.TestCase):
    def test_the_three_files_are_written_with_their_exact_bytes(self):
        result = converter.Conversion()
        result.symbols_text = "é\nsymbols\n"
        result.compose_text = "ø\ncompose\n"
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder) / "a" / "b"
            for _attempt in range(2):
                written = converter.write_package(result, out, "some_id")
            names = ["some_id.xkb", "some_id.XCompose", "xkb_types.txt"]
            self.assertEqual(written, [out / name for name in names])
            self.assertEqual(sorted(path.name for path in out.iterdir()), sorted(names))
            self.assertEqual((out / names[0]).read_bytes(), "é\nsymbols\n".encode("utf-8"))
            self.assertEqual((out / names[1]).read_bytes(), "ø\ncompose\n".encode("utf-8"))
            types = (GENERATION_DIR / "data" / "xkb_types.txt").read_bytes()
            self.assertEqual((out / names[2]).read_bytes(), types)


class CommandLineTests(unittest.TestCase):
    """One key typing ★ and the code 50 / 10 key, which ISO and ANSI place apart."""

    KEYS = '<key code="0" output="★"/><key code="50" output="i"/><key code="10" output="n"/>'

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.out = self.folder / "out"
        self.keylayout = self.folder / "in.keylayout"
        self.write_keylayout(self.KEYS)
        keycodes = {
            "conventions": ["iso", "ansi"],
            "keys": [
                {"xkb": "AC01", "mac": 0},
                {"xkb": "TLDE", "mac": {"iso": 10, "ansi": 50}},
            ],
        }
        index = {
            "layouts": [
                {"id": "sample", "xkb": {"keysym_overrides": [["★", "Find"]]}},
                {"id": "other", "xkb": {"keysym_overrides": [["★", "Undo"]]}},
            ]
        }
        self.keycodes = self.folder / "keycodes.json"
        self.keycodes.write_text(json.dumps(keycodes), encoding="utf-8")
        self.index = self.folder / "index.json"
        self.index.write_text(json.dumps(index), encoding="utf-8")

    def write_keylayout(self, keys: str, rest: str = "") -> None:
        self.keylayout.write_text(
            '<keyboard><layout first="0" mapSet="s" modifiers="m"/><modifierMap id="m"/>'
            '<keyMapSet id="s"><keyMap index="0">%s</keyMap></keyMapSet>%s</keyboard>'
            % (keys, rest),
            encoding="utf-8",
        )

    def arguments(self, **changes: Optional[str]) -> List[str]:
        """The required arguments, changed or (when None) left out."""
        values: Dict[str, Optional[str]] = {
            "keylayout": str(self.keylayout),
            "keycodes": str(self.keycodes),
            "convention": "iso",
            "layout_id": "sample",
            "display_name": "The Name",
            "out": str(self.out),
        }
        values.update(changes)
        found = []
        for name, value in values.items():
            if value is not None:
                found.extend(["--" + name.replace("_", "-"), value])
        return found

    def run_main(self, **changes: Optional[str]) -> Tuple[int, str, str]:
        return run_captured(converter.main, self.arguments(**changes))

    def key_line(self, name: str, layout_id: str = "sample") -> str:
        text = (self.out / (layout_id + ".xkb")).read_text(encoding="utf-8")
        return next(line for line in text.split("\n") if "key <%s>" % name in line)

    def test_a_conversion_prints_the_files_it_wrote_and_nothing_else(self):
        names = ["sample.xkb", "sample.XCompose", "xkb_types.txt"]
        expected = "".join("%s\n" % (self.out / name) for name in names)
        self.assertEqual(self.run_main(), (0, expected, ""))
        symbols = (self.out / "sample.xkb").read_text(encoding="utf-8")
        self.assertIn('xkb_symbols "sample" {', symbols)
        self.assertIn('name[Group1] = "The Name";', symbols)
        self.assertIn("[U2605, ", self.key_line("AC01"), "no hints without an index")
        self.assertIn("[n, ", self.key_line("TLDE"))

    def test_the_convention_chooses_the_physical_key(self):
        self.assertEqual(self.run_main(convention="ansi")[0], 0)
        self.assertIn("[i, ", self.key_line("TLDE"))

    def test_the_hints_are_those_of_the_layout_or_of_the_named_registry_entry(self):
        self.assertEqual(self.run_main(index=str(self.index))[0], 0)
        self.assertIn("[Find, ", self.key_line("AC01"))
        code = self.run_main(index=str(self.index), registry_id="other", layout_id="mine")[0]
        self.assertEqual(code, 0)
        self.assertIn("[Undo, ", self.key_line("AC01", "mine"))

    def test_dead_keys_that_do_not_hold_are_named_on_stderr(self):
        self.write_keylayout(
            '<key code="0" action="one"/><key code="10" action="two"/>',
            '<action id="one"><when next="s2"/><when state="s1" output="1" next="s1"/></action>'
            '<action id="two"><when next="s1"/><when state="s2" output="2" next="s2"/></action>',
        )
        code, stdout, stderr = self.run_main()
        self.assertEqual(code, 0)
        self.assertEqual(len(stdout.splitlines()), 3)
        self.assertEqual(
            stderr,
            "keylayout_to_xkb: these dead keys type one character on Linux and do not hold: s1, s2\n",
        )

    def test_every_refusal_exits_with_three_and_one_message(self):
        missing = self.folder / "missing"
        cases = [
            ({"layout_id": "a.b"}, "layout id 'a.b' must be letters, digits and _"),
            (
                {"keylayout": str(missing)},
                "[Errno 2] No such file or directory: %r" % str(missing),
            ),
            (
                {"index": str(self.index), "registry_id": "gone"},
                "layout 'gone' is not in %s" % self.index,
            ),
            ({"keycodes": str(self.index)}, "'conventions'"),
        ]
        for changes, message in cases:
            with self.subTest(changes):
                self.assertEqual(
                    self.run_main(**changes), (3, "", "keylayout_to_xkb: %s\n" % message)
                )
                self.assertFalse(self.out.exists())

    def test_a_file_that_is_not_text_is_refused_without_a_traceback(self):
        self.keylayout.write_bytes(b"\xff\xfe")
        code, stdout, stderr = self.run_main()
        self.assertEqual((code, stdout), (3, ""))
        self.assertTrue(stderr.startswith("keylayout_to_xkb: 'utf-8' codec"), stderr)

    def test_the_help_describes_the_command_and_its_tables(self):
        # argparse wraps its help at the width of the terminal.
        with mock.patch.dict("os.environ", {"COLUMNS": "200"}):
            code, stdout, _stderr = run_captured(converter.main, ["--help"])
        self.assertEqual(code, 0)
        shown = " ".join(stdout.split())
        for text in (
            " Convert a macOS .keylayout to XKB files. ",
            " shared mac_keycodes.json ",
            " registry index.json carrying the layout's XKB hints ",
            " registry id to read from --index (default: --layout-id)",
        ):
            with self.subTest(text):
                self.assertIn(text, shown)

    def test_each_required_argument_and_the_two_conventions_are_enforced(self):
        required = ["keylayout", "keycodes", "convention", "layout_id", "display_name", "out"]
        for changes in [{name: None} for name in required] + [{"convention": "jis"}]:
            with self.subTest(changes):
                code, stdout, stderr = self.run_main(**changes)
                self.assertEqual((code, stdout), (2, ""))
                option = "--" + next(iter(changes)).replace("_", "-")
                self.assertIn(option, stderr.splitlines()[-1])

    def test_the_script_exits_with_the_code_of_its_command_line(self):
        script = str(GENERATION_DIR / "keylayout_to_xkb.py")
        for changes, code in (({}, 0), ({"layout_id": "a.b"}, 3)):
            with self.subTest(changes):
                argv = [script] + self.arguments(**changes)
                with mock.patch.object(sys, "argv", argv):
                    found = run_captured(runpy.run_path, script, None, "__main__")
                self.assertEqual(found[0], code)
        self.assertTrue((self.out / "sample.xkb").is_file())


if __name__ == "__main__":
    unittest.main()
