# tools/format_toml_remaining_mutation_test.py

"""
==============================================================================
MODULE: TOML Formatter Remaining Behavior Tests
DESCRIPTION:
The formatter on input the other suites do not feed it: a byte order mark right
before a key, two sections without root keys, values it cannot rebuild and a
refused --generate input.
==============================================================================
"""

from __future__ import annotations

import unittest

import format_toml_mutation_test as base

owner = base.owner


class Documents(unittest.TestCase):
    def test_a_byte_order_mark_right_before_a_key_is_not_part_of_it(self):
        self.assertEqual(owner.parse_toml_structure("\ufeffk = 1\n"), {"": {"k": "1"}})

    def test_sections_without_root_keys_are_separated(self):
        expected = "\n".join(
            base.banner("A")
            + ["", "[a]", "x = 1", ""]
            + ["", "", "", ""]
            + base.banner("B")
            + ["", "[b]", "y = 2"]
        )
        self.assertEqual(owner.format_toml("[a]\nx = 1\n[b]\ny = 2\n"), expected)

    def test_a_section_that_is_neither_table_nor_array_has_only_its_header(self):
        self.assertEqual(owner.rebuild_toml_from_structure({"s": 5}), "\n".join(base.banner("S")))

    def test_a_ligature_is_read_as_two_letters(self):
        self.assertEqual(owner._locale_sort_key("Cœur")[0], "coeur")

    def test_a_file_without_comments_records_none(self):
        parsed = owner._hs_parse('[[a]]\n"x" = { output = "y" }\n[[b]]\n')
        self.assertEqual(parsed["comments"], {})


class Generate(base.Temporary):
    def refused(self, source, *arguments, stdin=""):
        out_path = self.root / "o.toml"
        status, out = self.run_cli("--generate", str(out_path), *arguments, stdin=stdin)
        self.assertEqual(status, 1)
        self.assertEqual(len(out.splitlines()), 1, out)
        self.assertTrue(out.startswith(f"Error parsing JSON from {source}: "), out)
        self.assertFalse(out_path.exists())

    def test_broken_data_is_reported_once(self):
        self.refused("--data", "--data", "{")

    def test_broken_standard_input_is_reported_once(self):
        self.refused("stdin", stdin="{")


if __name__ == "__main__":
    unittest.main()
