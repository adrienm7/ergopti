"""Behaviour tests of the dead-key state renaming (utilities/layer_names.py)."""

from __future__ import annotations

import unittest

from utilities_mutation_support import load

layer_names = load("layer_names").module


# ==============================
# ==============================
# ======= 1/ State names =======
# ==============================
# ==============================


class CreateLayerNameTests(unittest.TestCase):
    def test_a_known_symbol_adds_its_english_name(self):
        self.assertEqual(layer_names.create_layer_name(1, "^"), "s1_circumflex")

    def test_an_escaped_symbol_is_decoded_before_the_lookup(self):
        self.assertEqual(layer_names.create_layer_name(7, "&#x003C;"), "s7_left_chevron")
        self.assertEqual(layer_names.create_layer_name(8, "&amp;"), "s8")

    def test_word_characters_are_kept_and_other_unknown_ones_dropped(self):
        self.assertEqual(layer_names.create_layer_name(12, "é%7¨"), "s12_é_7_diaeresis")

    def test_an_empty_output_leaves_the_number_alone(self):
        self.assertEqual(layer_names.create_layer_name(0, ""), "s0")


class TerminatorTests(unittest.TestCase):
    def test_reads_only_the_pairs_inside_the_terminators_block(self):
        content = (
            '<when state="s9" output="z"/>\n<terminators>\n'
            '<when state="s1" output="^"/>\n<when state="s2" output="~" />\n'
            '</terminators>\n<when state="s3" output="!"/></terminators>'
        )
        self.assertEqual(layer_names.extract_terminators(content), [("s1", "^"), ("s2", "~")])

    def test_a_missing_block_is_an_error(self):
        with self.assertRaisesRegex(ValueError, r"^No <terminators> block found\.$"):
            layer_names.extract_terminators('<when state="s1" output="^"/>')

    def test_the_state_map_skips_states_not_numbered_from_the_start(self):
        terminators = [("dead", "^"), ("xs3", "~"), ("s14_old", "~"), ("s2", "^")]
        self.assertEqual(
            layer_names.build_state_map(terminators),
            {"s14_old": "s14_tilde", "s2": "s2_circumflex"},
        )


# ======================================
# ======================================
# ======= 2/ Reference rewriting =======
# ======================================
# ======================================


class ReplacementTests(unittest.TestCase):
    STATE_MAP = {"s1": "s1_new", "a.b": "dotted"}

    def test_state_references_are_mapped_and_unknown_ones_kept(self):
        self.assertEqual(
            layer_names.replace_state_references(
                'state="s1" state="s10" next="s1"', self.STATE_MAP
            ),
            'state="s1_new" state="s10" next="s1"',
        )

    def test_id_and_next_are_mapped_on_exact_literal_names_only(self):
        content = 'id="s1" next="s1" id="s10" state="s1" id="a.b" id="axb"'
        self.assertEqual(
            layer_names.replace_id_next_references(content, self.STATE_MAP),
            'id="s1_new" next="s1_new" id="s10" state="s1" id="dotted" id="axb"',
        )

    def test_terminator_lines_are_renamed_and_normalised(self):
        content = '<when state="s1" output="^" />\n<when state="s1" output="~"/>'
        self.assertEqual(
            layer_names.replace_terminators_block(content, self.STATE_MAP),
            '<when state="s1_new" output="^"/>\n<when state="s1_new" output="~"/>',
        )

    def test_the_whole_file_is_renamed_from_its_terminators(self):
        content = (
            '<key next="s1"/><action id="s1"><when state="s1" next="s1"/></action>\n'
            '<terminators><when state="s1" output="^" /></terminators>'
        )
        self.assertEqual(
            layer_names.replace_layer_names_in_file(content),
            '<key next="s1_circumflex"/><action id="s1_circumflex">'
            '<when state="s1_circumflex" next="s1_circumflex"/></action>\n'
            '<terminators><when state="s1_circumflex" output="^"/></terminators>',
        )


if __name__ == "__main__":
    unittest.main()
