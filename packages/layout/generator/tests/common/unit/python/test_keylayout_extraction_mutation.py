"""Behaviour tests of the .keylayout readers (utilities/keylayout_extraction.py)."""

from __future__ import annotations

import unittest

from utilities_mutation_support import load

extraction = load("keylayout_extraction").module


# ===================================
# ===================================
# ======= 1/ Name and version =======
# ===================================
# ===================================


class NameAndVersionTests(unittest.TestCase):
    def test_the_first_name_attribute_is_the_layout_name(self):
        content = '<keyboard name="My Layout"><x name="Other">'
        self.assertEqual(extraction.extract_name(content), "My Layout")

    def test_a_layout_without_a_name_is_unknown(self):
        self.assertEqual(extraction.extract_name('<keyboard name="">'), "Unknown")

    def test_the_version_is_the_tail_after_a_spaced_v(self):
        cases = {
            'name="Ergopti v2.2.0 Beta 4"': "v2.2.0 Beta 4",
            'name="Ergopti v2.2 Plus"': "v2.2 Plus",
            'name="Ergoptiv2"': "",
            'name="Ergopti v"': "",
            'name="Ergopti"': "",
            "<keyboard>": "",
        }
        for content, version in cases.items():
            with self.subTest(content=content):
                self.assertEqual(extraction.extract_version(content), version)


# ====================================
# ====================================
# ======= 2/ Blocks and layers =======
# ====================================
# ====================================


class BlockTests(unittest.TestCase):
    BODY = (
        '<keyMap index="1">\n<a/>\n</keyMap><keyMap index="10">ten</keyMap>'
        '<keyMap index="2">two</keyMap>'
    )

    def test_returns_the_inner_body_of_the_requested_keymap(self):
        self.assertEqual(extraction.extract_keymap_body(self.BODY, 1), "\n<a/>\n")
        self.assertEqual(extraction.extract_keymap_body(self.BODY, 2), "two")

    def test_a_missing_keymap_is_an_error(self):
        with self.assertRaisesRegex(ValueError, r'^<keyMap index="3"> block not found\.$'):
            extraction.extract_keymap_body(self.BODY, 3)

    def test_returns_the_first_actions_block_or_nothing(self):
        body = "<actions>\n<x/>\n</actions><actions>no</actions>"
        self.assertEqual(extraction.extract_actions_body(body), "\n<x/>\n")
        self.assertEqual(extraction.extract_actions_body("<x/>"), "")


# ==============================
# ==============================
# ======= 3/ Key symbols =======
# ==============================
# ==============================


class GetSymbolTests(unittest.TestCase):
    KEYS = (
        '<key code="12" output="twelve"/><key code="1" output="&amp;"/>'
        '<key code="2" action="a.b"/><key code="3" action="plain"/>'
        '<key code="5" output="a.b"/>'
    )
    ACTIONS = (
        '<action id="axb"><when state="none" output="wrong"/></action>'
        '<action id="plain"><when state="none" next="s1"/></action>'
        '<action id="a.b">\n<when state="s1" output="later"/>\n'
        '<when state="none" output="&lt;"/>\n</action>'
    )

    def test_a_direct_output_is_unescaped_and_matched_on_the_exact_code(self):
        self.assertEqual(extraction.get_symbol(self.KEYS, 1, self.ACTIONS), "&")
        self.assertEqual(extraction.get_symbol(self.KEYS, 12, ""), "twelve")
        self.assertEqual(extraction.get_symbol(self.KEYS, 5, self.ACTIONS), "a.b")

    def test_an_absent_key_gives_nothing(self):
        self.assertEqual(extraction.get_symbol(self.KEYS, 4, self.ACTIONS), "")

    def test_an_action_resolves_to_its_output_outside_any_dead_key(self):
        self.assertEqual(extraction.get_symbol(self.KEYS, 2, self.ACTIONS), "<")

    def test_an_unresolved_action_gives_its_name(self):
        self.assertEqual(extraction.get_symbol(self.KEYS, 2, ""), "a.b")
        self.assertEqual(extraction.get_symbol(self.KEYS, 3, self.ACTIONS), "plain")
        self.assertEqual(extraction.get_symbol(self.KEYS, 2, '<action id="z"></action>'), "a.b")


if __name__ == "__main__":
    unittest.main()
