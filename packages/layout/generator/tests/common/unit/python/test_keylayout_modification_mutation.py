"""Behaviour tests of the .keylayout rewriters (utilities/keylayout_modification.py)."""

from __future__ import annotations

import unittest
from unittest import mock

from utilities_mutation_support import load

modification = load("keylayout_modification").module


class LoggerTestCase(unittest.TestCase):
    """Replace the module logger for the duration of each test."""

    def setUp(self):
        patcher = mock.patch.object(modification, "logger")
        self.logger = patcher.start()
        self.addCleanup(patcher.stop)


# ====================================
# ====================================
# ======= 1/ Names and keymaps =======
# ====================================
# ====================================


class KeymapTests(LoggerTestCase):
    def test_every_non_empty_name_attribute_is_renamed(self):
        self.assertEqual(
            modification.modify_name_from_file('name="a" id="1" name="b" name=""', "New v2"),
            'name="New v2" id="1" name="New v2" name=""',
        )

    def test_replaces_the_body_of_one_keymap_only(self):
        body = '<keyMap index="1">\nold\n</keyMap><keyMap index="10">ten</keyMap>'
        self.assertEqual(
            modification.replace_keymap(body, 1, "new"),
            '<keyMap index="1">new</keyMap><keyMap index="10">ten</keyMap>',
        )

    def test_deletes_the_keymap_and_its_selector_everywhere(self):
        body = (
            '<m>\n\t\t<keyMapSelect mapIndex="1">\n<modifier/>\n</keyMapSelect>'
            '\n\t<keyMapSelect mapIndex="10">t</keyMapSelect>\n</m>'
            '<s><keyMap index="1">\na\n</keyMap><keyMap index="10">b</keyMap></s>'
            '<s><keyMap index="1">c</keyMap></s>'
        )
        self.assertEqual(
            modification.delete_keymap(body, 1),
            '<m>\n\t<keyMapSelect mapIndex="10">t</keyMapSelect>\n</m>'
            '<s><keyMap index="10">b</keyMap></s><s></s>',
        )

    def test_replaces_one_selector_block(self):
        body = (
            '<keyMapSelect mapIndex="7">\nold\n</keyMapSelect>'
            '<keyMapSelect mapIndex="8">keep</keyMapSelect>'
        )
        self.assertEqual(
            modification.replace_keymapselect(body, 7, "<new/>"),
            '<new/><keyMapSelect mapIndex="8">keep</keyMapSelect>',
        )

    def test_renumbers_the_keymap_and_its_selector(self):
        body = '<keyMapSelect mapIndex="2"/><keyMap index="2"><keyMap index="20" mapIndex="20">'
        self.assertEqual(
            modification.change_keymap_id(body, 2, 9),
            '<keyMapSelect mapIndex="9"/><keyMap index="9"><keyMap index="20" mapIndex="20">',
        )

    def test_swaps_two_key_codes(self):
        body = 'code="10" code="50" code="100" code="10"'
        self.assertEqual(
            modification.swap_keys(body, 10, 50), 'code="50" code="10" code="100" code="50"'
        )


# ==============================
# ==============================
# ======= 2/ Identifiers =======
# ==============================
# ==============================


class ModifierMapIdTests(LoggerTestCase):
    def test_renames_the_id_and_every_reference_to_it(self):
        content = '<layout modifiers="f4"/>\n\t<modifierMap id="f4" d="0">\nx f4/ f45 xf4 "f4 "'
        self.assertEqual(
            modification.replace_modifier_map_id(content),
            '<layout modifiers="commonModifiers"/>\n\t<modifierMap id="commonModifiers" d="0">\n'
            'x commonModifiers/ f45 xf4 "commonModifiers "',
        )
        self.logger.warning.assert_not_called()

    def test_an_id_with_regex_characters_is_taken_literally(self):
        content = '<modifierMap id="a.b"> "axb" "a.b"'
        self.assertEqual(
            modification.replace_modifier_map_id(content),
            '<modifierMap id="commonModifiers"> "axb" "commonModifiers"',
        )

    def test_warns_and_keeps_the_content_without_a_modifier_map(self):
        self.assertEqual(modification.replace_modifier_map_id('id="f4"'), 'id="f4"')
        self.logger.warning.assert_called_once()
        self.assertIn("No <modifierMap id=...>", self.logger.warning.call_args.args[0])


class KeyMapSetIdTests(LoggerTestCase):
    def test_renames_the_first_set_and_its_references(self):
        content = (
            '<layout mapSet="1.c"/><layout mapSet="1xc"/>'
            '<keyMapSet id="1.c"><keyMapSet id="other"> "1.c"'
        )
        self.assertEqual(
            modification.replace_keymapset_id_with_layout(content),
            '<layout mapSet="layout"/><layout mapSet="1xc"/>'
            '<keyMapSet id="layout"><keyMapSet id="other"> "1.c"',
        )
        self.logger.warning.assert_not_called()

    def test_warns_and_keeps_the_content_without_a_keymap_set(self):
        content = '<layout mapSet="16c"/>'
        self.assertEqual(modification.replace_keymapset_id_with_layout(content), content)
        self.logger.warning.assert_called_once()
        self.assertIn("No <keyMapSet id=...>", self.logger.warning.call_args.args[0])


if __name__ == "__main__":
    unittest.main()
