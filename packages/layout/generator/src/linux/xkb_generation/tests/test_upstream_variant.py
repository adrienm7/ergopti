"""The variant proposed to xkeyboard-config types what the released layout types.

Both are compiled by the real libxkbcommon and compared key by key, on every
combination of Shift, Caps Lock and AltGr. The only differences allowed are
those the module states: a text our Compose file adds a space to, the dead keys
of our own, and Caps Lock, which also capitalizes a letter under AltGr.
"""

from __future__ import annotations

import contextlib
import ctypes
import ctypes.util
import io
import itertools
import re
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import support  # noqa: F401  (puts the generation folder on the path)
import upstream_variant

PATCH = upstream_variant.OUTPUT_DIR / "0001-fr-Add-Ergopti-layout-and-variant.patch"
VERSION, FOLDER = upstream_variant.released()
RELEASED = {"ergopti": "", "ergopti_ansi": "_ansi"}
MODIFIERS = ("Shift", "Lock", "LevelThree")
BASE_SYMBOLS = Path("/usr/share/X11/xkb/symbols/latin")


def library():
    """The installed libxkbcommon, or None."""
    name = ctypes.util.find_library("xkbcommon")
    if name is None or not BASE_SYMBOLS.exists():
        return None
    lib = ctypes.CDLL(name)
    pointer, number, text = ctypes.c_void_p, ctypes.c_uint32, ctypes.c_char_p
    for function, result, arguments in (
        ("xkb_context_new", pointer, [ctypes.c_int]),
        ("xkb_context_include_path_append", ctypes.c_int, [pointer, text]),
        ("xkb_context_include_path_append_default", ctypes.c_int, [pointer]),
        ("xkb_keymap_new_from_string", pointer, [pointer, text, ctypes.c_int, ctypes.c_int]),
        ("xkb_keymap_key_by_name", number, [pointer, text]),
        ("xkb_keymap_mod_get_index", number, [pointer, text]),
        ("xkb_state_new", pointer, [pointer]),
        ("xkb_state_update_mask", ctypes.c_int, [pointer] + [number] * 6),
        ("xkb_state_key_get_one_sym", number, [pointer, number]),
        ("xkb_keysym_get_name", ctypes.c_int, [number, text, ctypes.c_size_t]),
        ("xkb_keysym_from_name", number, [text, ctypes.c_int]),
        ("xkb_state_unref", None, [pointer]),
        ("xkb_keymap_unref", None, [pointer]),
        ("xkb_context_unref", None, [pointer]),
    ):
        entry = getattr(lib, function)
        entry.restype, entry.argtypes = result, arguments
    return lib


XKB = library()


class Keymap:
    """One compiled keymap."""

    def __init__(self, symbols: str, types: str, folder: str):
        self.context = XKB.xkb_context_new(1)
        # First, so that this folder's symbols/fr is the one that is read
        XKB.xkb_context_include_path_append(self.context, folder.encode())
        XKB.xkb_context_include_path_append_default(self.context)
        source = (
            'xkb_keymap { xkb_keycodes { include "evdev+aliases(qwerty)" };'
            f' {types} xkb_compat {{ include "complete" }};'
            f' xkb_symbols {{ include "pc+{symbols}+inet(evdev)" }}; }};'
        )
        self.keymap = XKB.xkb_keymap_new_from_string(self.context, source.encode(), 1, 0)
        if not self.keymap:
            raise AssertionError(f"{symbols} does not compile")

    def types(self, key: str, held: tuple) -> int:
        """The keysym `key` types with these modifiers."""
        state = XKB.xkb_state_new(self.keymap)
        mask = {"LevelThree": "Mod5"}
        pressed = locked = 0
        for name in held:
            bit = 1 << XKB.xkb_keymap_mod_get_index(self.keymap, mask.get(name, name).encode())
            if name == "Lock":
                locked |= bit
            else:
                pressed |= bit
        XKB.xkb_state_update_mask(state, pressed, 0, locked, 0, 0, 0)
        symbol = XKB.xkb_state_key_get_one_sym(
            state, XKB.xkb_keymap_key_by_name(self.keymap, key.encode())
        )
        XKB.xkb_state_unref(state)
        return symbol

    def close(self):
        XKB.xkb_keymap_unref(self.keymap)
        XKB.xkb_context_unref(self.context)


def keysym_name(symbol: int) -> str:
    buffer = ctypes.create_string_buffer(64)
    XKB.xkb_keysym_get_name(symbol, buffer, len(buffer))
    return buffer.value.decode()


def canonical(name: str) -> str:
    """The name libxkbcommon gives a keysym, which can have several."""
    return keysym_name(XKB.xkb_keysym_from_name(name.encode(), 0))


def other_case(name: str) -> str:
    """The keysym of a letter's other case; any other keysym as it is."""
    names, table = upstream_variant.keysyms(), upstream_variant.characters()
    return names.get(table.get(name, "").swapcase(), name)


class UpstreamVariantTests(unittest.TestCase):
    @unittest.skipIf(XKB is None, "libxkbcommon and the X11 keyboard database are not installed")
    def test_it_types_what_the_released_layout_types(self):
        released_types = (FOLDER / "xkb_types.txt").read_text(encoding="utf-8")
        with tempfile.TemporaryDirectory() as folder:
            symbols = Path(folder) / "symbols"
            symbols.mkdir()
            (symbols / "fr").write_text(
                upstream_variant.render()["symbols-fr.txt"], encoding="utf-8"
            )
            for variant, suffix in RELEASED.items():
                name = f"Ergopti_{FOLDER.name}{suffix}"
                (symbols / "released").write_text(
                    (FOLDER / f"{name}.xkb").read_text(encoding="utf-8"), encoding="utf-8"
                )
                standard = upstream_variant.standard_keysyms(
                    (FOLDER / f"{name}.XCompose").read_text(encoding="utf-8")
                )
                proposed = Keymap(f"fr({variant})", 'xkb_types { include "complete" };', folder)
                released = Keymap(f"released({name})", released_types, folder)
                keys = [key for row in upstream_variant.FIGURE_ROWS for key in row] + ["SPCE"]
                for key, count in itertools.product(keys, range(len(MODIFIERS) + 1)):
                    for held in itertools.combinations(MODIFIERS, count):
                        with self.subTest(variant=variant, key=key, held=held):
                            expected = keysym_name(released.types(key, held))
                            wanted = standard.get(expected, expected)
                            if "Lock" in held and "LevelThree" in held:
                                wanted = other_case(wanted)
                            self.assertEqual(
                                keysym_name(proposed.types(key, held)), canonical(wanted)
                            )
                proposed.close()
                released.close()

    def test_the_committed_files_are_what_the_layout_gives(self):
        for name, text in upstream_variant.render().items():
            committed = (upstream_variant.OUTPUT_DIR / name).read_text(encoding="utf-8")
            self.assertEqual(committed, text, f"{name}: run upstream_variant.py")
            added = [line[1:] for line in PATCH.read_text(encoding="utf-8").splitlines()]
            position = added.index(text.splitlines()[0])
            lines = text.splitlines()
            self.assertEqual(added[position : position + len(lines)], lines, "the patch is older")

    def test_it_asks_for_nothing_of_ours(self):
        text = upstream_variant.render()["symbols-fr.txt"]
        self.assertNotIn("ERGOPTI_SEVEN_LEVEL", text)
        self.assertEqual(re.findall(r'xkb_symbols "(\w+)"', text), list(RELEASED))
        keys = re.findall(r"^    key <(\w+)>", text.split("};")[0], re.MULTILINE)
        for section in text.split("\n};\n")[:-1]:
            keys = re.findall(r"^    key <(\w+)>", section, re.MULTILINE)
            self.assertEqual(keys, sorted(keys), "xkeyboard-config sorts the keys")

    def test_a_layout_four_levels_cannot_say_is_refused(self):
        key = 'key <AC01> { type[group1] = "X", [%s] };'
        for xkb, compose, reason in (
            (key % "a, A, A, a, a, less", "", "^<AC01> has 6 levels, not 7$"),
            (
                key % "a, b, A, a, a, less, greater",
                "",
                "^Caps Lock does something of its own on <AC01>$",
            ),
            ("", "", "^no key was read$"),
            (key % "nope, A, A, a, a, less, greater", "", "^unknown keysym nope$"),
            ("", '<onethird> : "où"', "^<onethird> types 'où', which no single key can$"),
        ):
            with self.subTest(reason):
                with self.assertRaisesRegex(upstream_variant.VariantError, reason):
                    upstream_variant.read_levels(xkb, compose)

        for levels in ("a, A, A, a, a, less", "a, b, A, a, a, less, greater"):
            with self.subTest(levels), self.assertRaises(upstream_variant.VariantError):
                upstream_variant.read_levels(key % levels, "")
        with self.assertRaises(upstream_variant.VariantError):
            upstream_variant.standard_keysyms('<onethird> : "où"')
        with self.assertRaisesRegex(upstream_variant.VariantError, "^unknown keysym nothing$"):
            upstream_variant.shown("nothing", {})

    def test_the_newest_version_is_released(self):
        with tempfile.TemporaryDirectory() as folder:
            linux = Path(folder)
            with mock.patch.object(upstream_variant.generate_xkb_files, "LINUX_DIR", linux):
                with self.assertRaisesRegex(upstream_variant.VariantError, "no released version"):
                    upstream_variant.released()
                for name in ("v2_9_0", "v2_10_0", "v1_99_99", "v3_beta"):
                    (linux / name).mkdir()
                self.assertEqual(upstream_variant.released(), ("2.10.0", linux / "v2_10_0"))

    def command(self, *arguments: str) -> tuple:
        """The exit code and the error text of one run."""
        command = mock.patch.object(sys, "argv", ["upstream_variant.py", *arguments])
        with command, contextlib.redirect_stderr(io.StringIO()) as errors:
            return upstream_variant.main(), errors.getvalue()

    def test_the_check_names_a_stale_file_and_the_command_writes_it(self):
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder) / "proposal"
            stale = "stale: symbols-fr.txt; run upstream_variant.py\n"
            with mock.patch.object(upstream_variant, "OUTPUT_DIR", output):
                self.assertEqual(self.command("--check"), (1, stale))
                self.assertFalse(output.exists(), "a check writes nothing")
                self.assertEqual(self.command(), (0, ""))
                written = output / "symbols-fr.txt"
                text = upstream_variant.render()["symbols-fr.txt"]
                self.assertEqual(written.read_bytes(), text.encode("utf-8"))
                self.assertEqual(self.command("--check"), (0, ""))
                written.write_text(text + "// edited\n", encoding="utf-8")
                self.assertEqual(self.command("--check"), (1, stale))


class ReleasedVersionTests(unittest.TestCase):
    def newest(self, *names):
        with tempfile.TemporaryDirectory() as name:
            folder = Path(name)
            for name in names:
                (folder / name).mkdir()
            with mock.patch.object(upstream_variant.generate_xkb_files, "LINUX_DIR", folder):
                version, found = upstream_variant.released()
            return version, found.name

    def test_the_newest_version_is_by_number_and_other_folders_are_passed_over(self):
        names = ("v2_9_0", "tools", "v2_10_0", "v1_99_99", "v3_beta")
        self.assertEqual(self.newest(*names), ("2.10.0", "v2_10_0"))

    def test_without_a_version_it_says_so(self):
        reason = "^no released version was found$"
        with self.assertRaisesRegex(upstream_variant.VariantError, reason):
            self.newest("tools")


class CommandTests(unittest.TestCase):
    """The command, in a folder of its own."""

    TEXT = "layout ê\n"

    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.output = Path(owner.name) / "docs" / "proposal"

    def run_command(self, *arguments):
        """Its exit code, standard output and standard error."""
        out, err = io.StringIO(), io.StringIO()
        files = {"symbols.txt": self.TEXT, "types.txt": self.TEXT}
        patched = mock.patch.multiple(
            upstream_variant, OUTPUT_DIR=self.output, render=lambda: files
        )
        command = mock.patch.object(sys, "argv", ["upstream_variant.py", *arguments])
        with patched, command, contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            try:
                code = upstream_variant.main()
            except SystemExit as stopped:
                code = stopped.code
        return code, out.getvalue(), err.getvalue()

    def test_it_writes_the_files_that_the_check_then_accepts(self):
        self.assertEqual(self.run_command(), (0, "", ""))
        self.assertEqual((self.output / "symbols.txt").read_bytes(), self.TEXT.encode("utf-8"))
        self.assertEqual(self.run_command("--check"), (0, "", ""))
        self.assertEqual(self.run_command(), (0, "", ""), "the folder may already be there")

    def test_the_check_names_what_is_missing_or_old_and_writes_nothing(self):
        said = "stale: symbols.txt, types.txt; run upstream_variant.py\n"
        self.assertEqual(self.run_command("--check"), (1, "", said))
        self.assertFalse(self.output.exists())
        self.run_command()
        (self.output / "symbols.txt").write_text("old\n", encoding="utf-8")
        said = "stale: symbols.txt; run upstream_variant.py\n"
        self.assertEqual(self.run_command("--check"), (1, "", said))
        self.assertEqual((self.output / "symbols.txt").read_bytes(), b"old\n")

    def test_its_help_says_what_it_does(self):
        code, said, _ = self.run_command("--help")
        self.assertEqual(code, 0)
        self.assertIn("Write the xkeyboard-config proposal.", said)
        self.assertRegex(said, r"--check\s+fail when a file is not up to date")

    def test_it_runs_as_a_script(self):
        done = subprocess.run(
            [sys.executable, upstream_variant.__file__, "--check"], capture_output=True, text=True
        )
        self.assertEqual((done.returncode, done.stderr), (0, ""))
        unknown = subprocess.run(
            [sys.executable, upstream_variant.__file__, "--nothing"], capture_output=True
        )
        self.assertEqual(unknown.returncode, 2)

    def test_the_file_started_as_a_program_ends_with_the_status_of_the_command(self):
        with (
            mock.patch.object(sys, "argv", ["upstream_variant.py", "--check"]),
            self.assertRaises(SystemExit) as fresh,
        ):
            runpy.run_path(upstream_variant.__file__, run_name="__main__")
        self.assertEqual(fresh.exception.code, 0)
        with (
            mock.patch.object(sys, "argv", ["upstream_variant.py", "--check"]),
            mock.patch.object(Path, "exists", lambda path: path.name != "symbols-fr.txt"),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as stale,
        ):
            runpy.run_path(upstream_variant.__file__, run_name="__main__")
        self.assertEqual(stale.exception.code, 1)


if __name__ == "__main__":
    unittest.main()
