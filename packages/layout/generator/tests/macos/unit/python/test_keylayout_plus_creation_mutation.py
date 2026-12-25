"""Behaviour of the plus variant: magic key and AltGr symbol changes."""

import unittest
from unittest import mock

from generator_macos_loader import (
    LAYOUT_PLUS_NAME,
    LAYOUT_SLUG,
    action_states,
    build_keylayout,
    key,
    keymap,
    load_modules,
)

(plus,) = load_modules("keylayout_plus_creation")

SYMBOL_ACTIONS = ("!", "%")

# The sources name these functions after the layout variant they build.
magic_modifications, altgr_modifications, shiftaltgr_modifications = (
    getattr(plus, f"{LAYOUT_SLUG}_plus_{layer}_modifications")
    for layer in ("magic", "altgr", "shiftaltgr")
)


class MagicKeyTest(unittest.TestCase):
    def test_missing_action_is_created_with_the_star(self):
        result = magic_modifications(build_keylayout({}))
        self.assertEqual(action_states(result, "j"), [{"state": "none", "output": "★"}])

    def test_only_the_default_state_of_action_j_changes(self):
        content = build_keylayout({}, actions={"j": "j", "k": "k"}).replace(
            '<when state="none" output="j"/>',
            '<when state="none" next="s2"/>\n\t\t\t<when state="s1" output="J"/>',
        )
        result = magic_modifications(content)
        self.assertEqual(
            action_states(result, "j"),
            [{"state": "none", "output": "★"}, {"state": "s1", "output": "J"}],
        )
        self.assertEqual(action_states(result, "k"), [{"state": "none", "output": "k"}])
        self.assertIn('<action id="j">\n\t\t\t<when state="none" output="★"/>\n', result)

    def test_key_thirty_is_replaced_in_layers_zero_and_six_only(self):
        layer = [key(30, "output", "old"), key(31, "output", "kept")]
        content = build_keylayout({0: layer, 1: layer, 6: layer})
        # A second, non self-closing spelling of the same key must go too.
        content = content.replace(key(30, "output", "old"), '<key code="30" output="old">', 1)
        result = magic_modifications(content)
        self.assertEqual(keymap(result, 0), {31: ("output", "kept"), 30: ("output", "j")})
        self.assertEqual(keymap(result, 6), {31: ("output", "kept"), 30: ("action", "¨")})
        self.assertEqual(keymap(result, 1), {30: ("output", "old"), 31: ("output", "kept")})
        self.assertEqual(result.count('code="30"'), 3)

    def test_each_layer_gets_exactly_one_appended_key(self):
        result = magic_modifications(build_keylayout({}))
        self.assertIn('<keyMap index="0">\n\t\t\t<key code="30" output="j"/></keyMap>', result)
        self.assertIn('<keyMap index="6">\n\t\t\t<key code="30" action="¨"/></keyMap>', result)

    def test_replaced_keys_leave_nothing_behind(self):
        layer = [key(30, "output", "old")]
        result = magic_modifications(build_keylayout({0: layer, 6: layer}))
        self.assertIn('<keyMap index="0">\n\t\t\t<key code="30" output="j"/></keyMap>', result)
        self.assertIn('<keyMap index="6">\n\t\t\t<key code="30" action="¨"/></keyMap>', result)


class AltGrTest(unittest.TestCase):
    def modify(self, *elements: str, index: int = 5) -> str:
        content = build_keylayout({index: list(elements)})
        return altgr_modifications(content)

    def test_symbols_are_replaced_from_output_or_action(self):
        for attribute in ("output", "action"):
            result = self.modify(
                key(1, attribute, "ç"),
                key(2, attribute, "œ"),
                key(3, attribute, "ù"),
                key(4, attribute, "x"),
            )
            self.assertEqual(
                keymap(result, 5),
                {
                    1: ("action", "!"),
                    2: ("action", "%"),
                    3: ("output", "où"),
                    4: (attribute, "x"),
                },
            )

    def test_open_tags_stay_open_and_other_attributes_survive(self):
        cases = {"ç": 'action="!"', "œ": 'action="%"', "ù": 'output="où"'}
        for symbol, replacement in cases.items():
            with self.subTest(symbol=symbol):
                result = self.modify(
                    f'<key code="1" type="t" output="{symbol}" >',
                    f'<key code="2" type="t" output="{symbol}" />',
                )
                self.assertIn(f'<key code="1" type="t" {replacement}>', result)
                self.assertIn(f'<key code="2" type="t" {replacement}/>', result)

    def test_an_open_tag_without_trailing_space_stays_well_formed(self):
        for symbol, replacement in {
            "ç": 'action="!"',
            "œ": 'action="%"',
            "ù": 'output="où"',
        }.items():
            result = self.modify(f'<key code="1" type="t" output="{symbol}">')
            self.assertIn(f'<key code="1" type="t" {replacement}>', result)

    def test_look_alike_attributes_and_values_are_left_alone(self):
        elements = [
            '<key code="1" myoutput="ç"/>',
            '<key code="2" myoutput="œ"/>',
            '<key code="3" myoutput="ù"/>',
            '<key code="4" output="çç"/>',
        ]
        result = self.modify(*elements)
        for element in elements:
            self.assertIn(element, result)

    def test_other_layers_are_left_alone(self):
        for index in (0, 6):
            result = self.modify(key(1, "output", "ç"), index=index)
            self.assertEqual(keymap(result, index), {1: ("output", "ç")})

    def test_both_dead_key_actions_are_guaranteed(self):
        result = self.modify()
        for action_id in SYMBOL_ACTIONS:
            self.assertEqual(
                action_states(result, action_id), [{"state": "none", "output": action_id}]
            )


class ShiftAltGrTest(unittest.TestCase):
    def test_symbols_are_replaced_in_layers_six_and_seven(self):
        for index in (6, 7):
            for attribute in ("output", "action"):
                with self.subTest(index=index, attribute=attribute):
                    layer = [
                        key(1, attribute, "Œ"),
                        key(2, attribute, "Ç"),
                        key(3, attribute, "Ù"),
                        key(4, attribute, "X"),
                    ]
                    result = shiftaltgr_modifications(build_keylayout({index: layer}))
                    self.assertEqual(
                        keymap(result, index),
                        {
                            1: ("output", "\u202f%"),
                            2: ("output", "\u202f!"),
                            3: ("output", "Où"),
                            4: (attribute, "X"),
                        },
                    )

    def test_neighbouring_layers_are_left_alone(self):
        for index in (5, 8):
            content = build_keylayout({index: [key(1, "output", "Œ")]})
            self.assertEqual(shiftaltgr_modifications(content), content)


class CreateKeylayoutPlusTest(unittest.TestCase):
    def setUp(self):
        content = build_keylayout(
            {
                5: [key(1, "output", "ç")],
                6: [key(2, "output", "Ç"), key(8, "action", "a")],
                0: [key(51, "action", "a"), key(3, "action", "a")],
                2: [key(9, "output", "nine"), key(4, "output", "four")],
            },
            actions={"a": "a"},
        )
        with mock.patch.object(plus, "validate_keylayout") as validator:
            self.result = plus.create_keylayout_plus(content, 3)
        self.validator = validator

    def test_name_keeps_the_version(self):
        self.assertIn(f'name="{LAYOUT_PLUS_NAME} v2.2.0"', self.result)

    def test_all_modifications_are_applied(self):
        self.assertEqual(keymap(self.result, 0)[30], ("output", "j"))
        self.assertEqual(keymap(self.result, 5), {1: ("action", "!")})
        self.assertEqual(keymap(self.result, 6)[2], ("output", "\u202f!"))
        self.assertEqual(keymap(self.result, 6)[30], ("action", "¨"))

    def test_extra_keys_output_directly(self):
        self.assertEqual(keymap(self.result, 0)[51], ("output", "a"))
        self.assertEqual(keymap(self.result, 0)[3], ("action", "a"))
        self.assertEqual(keymap(self.result, 6)[8], ("output", "a"))

    def test_result_is_sorted_identified_and_validated(self):
        self.assertEqual(list(keymap(self.result, 2)), [4, 9])
        self.assertRegex(self.result, r' id="-\d{6}3"')
        self.validator.assert_called_once_with(self.result)


if __name__ == "__main__":
    unittest.main()
