# tools/format_toml_mutation_test.py

"""
==============================================================================
MODULE: TOML Formatter Mutation Tests
DESCRIPTION:
Behavioural controls of the TOML formatter: exact generic documents,
refusals and command line. Every file lives in a temporary directory.
==============================================================================
"""

from __future__ import annotations

import contextlib
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import format_toml as owner  # noqa: E402

sys.path.insert(0, str(HERE / "lib"))
from paths import REPO_ROOT, repo  # noqa: E402


def at(path_id, *parts):
    """A repository-relative path named through the paths manifest."""
    return repo(path_id, *parts).relative_to(REPO_ROOT).as_posix()


BOM = "\ufeff"


def banner(name, sub=False):
    """The repository header, built here from its documented shape."""
    side = "=" * (5 if sub else 7)
    title = f"# {side} {name} {side}"
    rule = "# " + "=" * (len(title) - 2)
    return [rule, title, rule] if sub else [rule, rule, title, rule, rule]


class Temporary(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="format-toml-mutation-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()

    def put(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(text.encode("utf-8"))
        return path

    def run_cli(self, *argv, stdin=""):
        out = io.StringIO()
        status = None
        with (
            patch.object(sys, "argv", ["format_toml.py", *argv]),
            patch.object(sys, "stdin", io.StringIO(stdin)),
            contextlib.redirect_stdout(out),
        ):
            try:
                owner.main()
            except SystemExit as exit_:
                status = exit_.code
        return status, out.getvalue()


class Discovery(Temporary):
    def test_the_shipped_roots_are_the_catalogue_and_the_language_packs(self):
        self.assertEqual(owner._CATALOGUE.parts[-2:], ("common", "catalogue"))
        self.assertEqual(owner._LANGUAGES.name, "languages")
        self.assertEqual(owner._LANGUAGES.parent, owner._CATALOGUE.parent.parent)
        self.assertEqual(owner._REPO_ROOT, HERE.parent)
        files = owner.hotstring_files()
        self.assertTrue(files)
        self.assertEqual(files, sorted(files))
        self.assertTrue(all(path.is_file() for path in files))
        layout = owner._REPO_ROOT / at("layouts.registry")
        for root in (owner._CATALOGUE, owner._LANGUAGES, layout):
            self.assertTrue(any(root in path.parents for path in files), root)

    def test_rule_files_exclude_only_the_top_level_index_and_defaults(self):
        for name in (
            "c/z.toml",
            "c/_index.toml",
            "c/defaults.toml",
            "c/sub/_index.toml",
            "c/sub/defaults.toml",
            "c/note.txt",
            "l/fr/a.toml",
            at("layouts.registry", "e", "hotstrings", "h.toml"),
            at("layouts.registry", "e", "other", "o.toml"),
        ):
            self.put(name, "")
        with (
            patch.object(owner, "_CATALOGUE", self.root / "c"),
            patch.object(owner, "_LANGUAGES", self.root / "l"),
            patch.object(owner, "_REPO_ROOT", self.root),
        ):
            found = [p.relative_to(self.root).as_posix() for p in owner.hotstring_files()]
        self.assertEqual(
            found,
            [
                "c/sub/_index.toml",
                "c/sub/defaults.toml",
                "c/z.toml",
                "l/fr/a.toml",
                at("layouts.registry", "e", "hotstrings", "h.toml"),
            ],
        )


class Headers(unittest.TestCase):
    def test_display_names(self):
        self.assertEqual(
            owner.section_display_name("hot_strings.editor..sHort"),
            "Hot strings.Editor..SHort",
        )

    def test_header_lines(self):
        self.assertEqual(owner.count_equals_needed("abc"), 7 + 1 + 3 + 1 + 7)
        self.assertEqual(owner.count_equals_needed("abc", True), 5 + 1 + 3 + 1 + 5)
        self.assertEqual(owner.create_header_line(3), "# ===")
        self.assertEqual(owner.create_section_header("  Ab "), banner("Ab"))
        self.assertEqual(owner.create_section_header("Ab", True), banner("Ab", True))


class Structure(unittest.TestCase):
    def test_a_line_that_is_no_entry_is_refused_by_its_number(self):
        with self.assertRaisesRegex(ValueError, "^line 3 is no key and value: empty =$"):
            owner.parse_toml_structure("[s]\nk = 1\n empty = \n")

    def test_parsing_keeps_root_sections_arrays_and_repeats(self):
        content = BOM + (
            "\n\n# c = 1\n  top = 'a = b'  \n"
            "[s]\n k = 1 \n# x = 2\nnoise\n"
            "[[arr]]\nn = 1\n"
            "[s]\nj = 2\n"
            "[[arr]]\nn = 2\n"
        )
        self.assertEqual(
            owner.parse_toml_structure(content),
            {
                "": {"top": "'a = b'"},
                "s": {"k": "1", "j": "2"},
                "arr": [{"n": "1"}, {"n": "2"}],
            },
        )
        self.assertEqual(owner.parse_toml_structure("\n\n"), {})
        self.assertEqual(owner.parse_toml_structure("a = 1\nb = 2"), {"": {"a": "1", "b": "2"}})

    def test_a_key_without_a_value_is_refused_with_its_line(self):
        with self.assertRaisesRegex(ValueError, r"^line 3 is no key and value: empty =$"):
            owner.parse_toml_structure("[s]\nk = 1\nempty =\n")

    def test_sorting_orders_sections_and_keys_but_not_array_items(self):
        result = owner.sort_toml_structure(
            {"b": {"z": "1", "a": "2"}, "a": [{"y": "1", "x": "2"}, "raw"], "c": "dropped"}
        )
        self.assertEqual(list(result), ["a", "b"])
        self.assertEqual(list(result["b"]), ["a", "z"])
        self.assertEqual(list(result["a"][0]), ["x", "y"])
        self.assertEqual(result["a"][1], "raw")

    def test_the_formatted_document(self):
        source = (
            "r2 = 2\nr1 = 1\n[b.c]\ny = 1\n[[d]]\nk = 2\nj = 1\n[[d]]\nk = 3\n[a]\nz = 1\na = 2\n"
        )
        self.assertEqual(
            owner.format_toml(source),
            "\n".join(
                ["r1 = 1", "r2 = 2", ""]
                + ["", "", "", ""]
                + banner("A")
                + ["", "[a]", "a = 2", "z = 1", ""]
                + ["", ""]
                + banner("B.C", True)
                + ["", "[b.c]", "y = 1", ""]
                + ["", "", "", ""]
                + banner("D")
                + ["", "[[d]]", "j = 1", "k = 2", "[[d]]", "k = 3"]
            ),
        )

    def test_the_first_section_has_no_leading_blank_lines(self):
        self.assertEqual(
            owner.format_toml("[a]\nx = 1\n"),
            "\n".join(banner("A") + ["", "[a]", "x = 1"]),
        )

    def test_unsorted_structures_are_emitted_with_sorted_keys(self):
        text = owner.rebuild_toml_from_structure(
            {"": {"b": "1", "a": "2"}, "s": {"d": "1", "c": "2"}, "t": [{"f": "1", "e": "2"}, 5]}
        )
        self.assertTrue(text.startswith("a = 2\nb = 1\n\n"))
        self.assertIn("[s]\nc = 2\nd = 1\n", text)
        self.assertTrue(text.endswith("[[t]]\ne = 2\nf = 1\n[[t]]"))


class Generation(unittest.TestCase):
    def test_values(self):
        for value, expected in (
            (True, "true"),
            (False, "false"),
            (3, "3"),
            (1.5, "1.5"),
            ('a\\"b', '"a\\\\\\"b"'),
            ([1, "x", [True]], '[1, "x", [true]]'),
            ({"a": 1, "b": "c"}, '{a = 1, b = "c"}'),
            (None, "None"),
        ):
            with self.subTest(value=value):
                self.assertEqual(owner.value_to_toml_repr(value), expected)

    def test_the_generated_document(self):
        text = owner.dict_to_toml({"b.c": {"y": True}, "a": {"z": "s", "b": 2}, "d": 7})
        self.assertEqual(
            text,
            "\n".join(
                banner("A")
                + ["", "[a]", "b = 2", 'z = "s"', ""]
                + ["", ""]
                + banner("B.C", True)
                + ["", "[b.c]", "y = true", ""]
                + ["", "", "", ""]
                + banner("D")
                + ["", "[d]"]
            ),
        )

    def test_array_items_are_emitted_as_sorted_blocks(self):
        text = owner.dict_to_toml({"a": [{"z": 1, "b": 2}, {"c": "x"}, 4]})
        self.assertTrue(text.endswith('[[a]]\nb = 2\nz = 1\n[[a]]\nc = "x"\n[[a]]'), text)


USAGE = """Usage: format_toml.py <toml_file> [--preview]
       format_toml.py --hotstrings <file|--all> [--check]
       format_toml.py --generate <output_file> [--data JSON_STRING]

Format existing TOML files:
- Adds styled section headers
- Sorts sections and keys alphabetically
- Use --preview to show output without modifying the file

Generate TOML from JSON (for Hammerspoon/AHK integration):
- Read JSON from stdin: cat data.json | format_toml.py --generate output.toml
- Or pass inline: format_toml.py --generate output.toml --data '{...}'
"""

FORMATTED = "\n".join(banner("A") + ["", "[a]", "b = 1", "c = 2"])


class Command(Temporary):
    def test_no_argument_prints_the_usage_and_fails(self):
        self.assertEqual(self.run_cli(), (1, USAGE))

    def test_formatting_in_place_and_previewing(self):
        path = self.put("f.toml", "[a]\nc = 2\nb = 1\n")
        status, out = self.run_cli(str(path), "--preview")
        self.assertEqual(status, None)
        self.assertEqual(
            out,
            FORMATTED + "\n\n" + "=" * 70 + "\nPreview mode: no changes written to disk\n",
        )
        self.assertEqual(path.read_bytes(), b"[a]\nc = 2\nb = 1\n")
        opened = []
        native = open

        def recording(file, mode="r", **kwargs):
            opened.append((mode, kwargs))
            return native(file, mode, **kwargs)

        with patch("builtins.open", recording):
            status, out = self.run_cli(str(path))
        self.assertEqual((status, out), (None, f"✓ Formatted: {path}\n"))
        self.assertEqual(
            opened,
            [("r", {"encoding": "utf-8"}), ("w", {"encoding": "utf-8", "newline": "\n"})],
        )
        self.assertEqual(path.read_bytes(), FORMATTED.encode())

    def test_a_missing_file_fails(self):
        absent = self.root / "no.toml"
        self.assertEqual(self.run_cli(str(absent)), (1, f"Error: File not found: {absent}\n"))

    def test_generation_from_data_or_stdin(self):
        expected = "\n".join(banner("S") + ["", "[s]", 'k = "é"']).encode("utf-8")
        payload = json.dumps({"s": {"k": "é"}})
        for index, (argv, stdin) in enumerate(
            (
                (["--data", payload], ""),
                ([], payload),
                (["--data"], payload),
            )
        ):
            with self.subTest(argv=argv):
                path = self.root / f"o{index}.toml"
                status, out = self.run_cli("--generate", str(path), *argv, stdin=stdin)
                self.assertEqual((status, out), (None, f"✓ Generated: {path}\n"))
                self.assertEqual(path.read_bytes(), expected)

    def test_generation_refusals(self):
        out_path = str(self.root / "o.toml")
        self.assertEqual(
            self.run_cli("--generate"),
            (1, "Error: --generate requires an output file path\n" + USAGE),
        )
        status, out = self.run_cli("--generate", out_path, "--data", "{")
        self.assertEqual(status, 1)
        self.assertTrue(out.startswith("Error parsing JSON from --data: Expecting"), out)
        status, out = self.run_cli("--generate", out_path, stdin="{")
        self.assertEqual(status, 1)
        self.assertTrue(out.startswith("Error parsing JSON from stdin: Expecting"), out)
        self.assertEqual(
            self.run_cli("--generate", out_path, stdin="  \n"),
            (
                1,
                "Error: No JSON input provided (stdin is empty)\n"
                "Provide JSON via stdin or use --data flag\n" + USAGE,
            ),
        )
        status, out = self.run_cli("--generate", out_path, "--data", "[1]")
        self.assertEqual(status, 1)
        self.assertTrue(out.startswith("Error in generate mode: "), out)
        self.assertFalse(Path(out_path).exists())

    def test_the_script_runs_main(self):
        result = subprocess.run(
            [sys.executable, str(HERE / "format_toml.py")],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual((result.returncode, result.stdout), (1, USAGE))


if __name__ == "__main__":
    unittest.main()
