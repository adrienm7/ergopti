"""Behaviour of the plus-plus variant: one new dead key per mapping."""

import re
import unittest
from collections import OrderedDict
from unittest import mock

from generator_macos_loader import (
    LAYOUT_PLUS_PLUS_NAME,
    action_states,
    build_keylayout,
    key,
    keymap,
    load_modules,
)

(plus_plus,) = load_modules("keylayout_plus_plus_creation")


def mappings(*features: tuple[str, str, list]) -> OrderedDict:
    return OrderedDict(
        (name, {"trigger": trigger, "map": entries}) for name, trigger, entries in features
    )


def create(features: OrderedDict, variant_number: int = 5):
    layers = {
        0: [
            key(1, "output", "a"),
            key(2, "output", ";"),
            key(3, "output", ","),
            key(4, "output", "b"),
            key(51, "output", "a"),
            key(52, "action", "z"),
        ],
        6: [],
    }
    # Layer s4 is the highest one in use, so new layers start at s5.
    content = build_keylayout(layers, terminators=(("s4", "^"),)).replace(
        "<actions>",
        '<actions>\n\t\t<action id="z">\n\t\t\t<when state="s4" output="z"/>\n\t\t</action>',
    )
    with (
        mock.patch.object(plus_plus, "plus_mappings", features),
        mock.patch.object(plus_plus, "validate_keylayout") as validator,
    ):
        result = plus_plus.create_keylayout_plus_plus(content, variant_number)
    return result, validator


class CreateKeylayoutPlusPlusTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.result, cls.validator = create(
            mappings(
                ("empty", "?", []),
                ("first", ";", [("", "lost"), (" ", "blank"), ("a", "AA")]),
                ("second", ",", [("b", "BB")]),
            )
        )

    def states(self, action_id: str) -> list[dict[str, str]]:
        return action_states(self.result, action_id)

    def test_name_keeps_the_version(self):
        self.assertIn(f'name="{LAYOUT_PLUS_PLUS_NAME} v2.2.0"', self.result)

    def test_dead_keys_lead_to_numbered_layers(self):
        self.assertEqual(self.states(";"), [{"state": "none", "next": "s6_semicolon"}])
        self.assertEqual(self.states(","), [{"state": "none", "next": "s7_comma"}])
        self.assertEqual(keymap(self.result, 0)[2], ("action", ";"))
        self.assertEqual(keymap(self.result, 0)[3], ("action", ","))

    def test_terminators_gain_one_state_per_non_empty_feature(self):
        block = self.result.split("<terminators>")[1]
        self.assertEqual(
            re.findall(r'<when state="([^"]+)" output="([^"]+)"/>', block),
            [("s4", "^"), ("s6_semicolon", ";"), ("s7_comma", ",")],
        )

    def test_followers_output_the_mapping_in_the_layer(self):
        self.assertEqual(
            self.states("a"),
            [{"state": "none", "output": "a"}, {"state": "s6_semicolon", "output": "AA"}],
        )
        self.assertEqual(
            self.states("b"),
            [{"state": "none", "output": "b"}, {"state": "s7_comma", "output": "BB"}],
        )
        self.assertEqual(keymap(self.result, 0)[1], ("action", "a"))
        self.assertEqual(keymap(self.result, 0)[4], ("action", "b"))

    def test_blank_triggers_and_empty_features_add_nothing(self):
        self.assertNotIn("lost", self.result)
        self.assertNotIn("blank", self.result)
        self.assertNotIn('<action id=" ">', self.result)
        self.assertNotIn('<action id="">', self.result)
        self.assertNotIn('<action id="?">', self.result)

    def test_extra_keys_keep_a_direct_output(self):
        self.assertEqual(keymap(self.result, 0)[51], ("output", "a"))
        self.assertEqual(keymap(self.result, 0)[52], ("output", "z"))

    def test_result_is_identified_and_validated(self):
        self.assertRegex(self.result, r' id="-\d{6}5"')
        self.validator.assert_called_once_with(self.result)
        self.assertLess(self.result.index('<action id="a">'), self.result.index('<action id="z">'))

    def test_a_follower_defined_twice_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "already has state s5_semicolon"):
            create(mappings(("twice", ";", [("a", "1"), ("a", "2")])))


if __name__ == "__main__":
    unittest.main()
