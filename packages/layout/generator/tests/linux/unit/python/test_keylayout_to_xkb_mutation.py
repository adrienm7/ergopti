"""Boundary tests of the .keylayout reader behind the XKB converter.

They complete the suite beside the converter: every branch of the parser is
pinned by what it returns or by the error it raises, on hand-written layouts
whose expected values are read off the .keylayout, not off the converter. The
small helpers, the canonical form and the tables are covered by
test_keylayout_to_xkb_tables_mutation.py.
"""

from __future__ import annotations

import unittest
from typing import Any

from xkb_layout_samples import RefusalCase, converter, document, parse_selects


def parse_map(keys: str) -> Any:
    """Parse a layout whose only keyMap holds ``keys``."""
    return converter.parse_keylayout(
        document('<keyMapSet id="s"><keyMap index="0">%s</keyMap></keyMapSet>' % keys)
    )


# ==============================
# ===== Modifier selection =====
# ==============================


class ModifierTests(RefusalCase):
    def test_every_token_is_read_as_its_modifier(self):
        expected = {
            "shift": "shift",
            "rightShift": "shift",
            "anyShift": "shift",
            "option": "option",
            "rightOption": "option",
            "anyOption": "option",
            "control": "control",
            "rightControl": "control",
            "anyControl": "control",
            "command": "command",
            "caps": "caps",
        }
        for token, modifier in expected.items():
            with self.subTest(token):
                layout = parse_selects(
                    '<keyMapSelect mapIndex="1"><modifier keys="%s"/></keyMapSelect>' % token
                )
                self.assertEqual(layout.selects, [(1, [(frozenset({modifier}), frozenset())])])

    def test_an_optional_modifier_is_neither_required_nor_refused(self):
        layout = parse_selects(
            '<keyMapSelect mapIndex="1"><modifier keys="anyShift caps? option?"/></keyMapSelect>'
        )
        chosen = {
            pressed: layout.key_map_index(frozenset(pressed.split()))
            for pressed in ("", "shift", "caps", "shift caps", "shift caps option", "shift command")
        }
        self.assertEqual(
            chosen,
            {
                "": 7,
                "shift": 1,
                "caps": 7,
                "shift caps": 1,
                "shift caps option": 1,
                "shift command": 7,
            },
        )

    def test_a_modifier_both_required_and_optional_is_required(self):
        layout = parse_selects(
            '<keyMapSelect mapIndex="1"><modifier keys="shift rightShift?"/></keyMapSelect>'
        )
        self.assertEqual(layout.selects, [(1, [(frozenset({"shift"}), frozenset())])])

    def test_the_first_matching_select_wins_and_any_of_its_modifiers_matches(self):
        layout = parse_selects(
            '<keyMapSelect mapIndex="2"><modifier keys="shift"/><modifier keys="option"/>'
            '</keyMapSelect><keyMapSelect mapIndex="3"><modifier keys="option caps?"/></keyMapSelect>'
        )
        self.assertEqual(layout.key_map_index(frozenset({"shift"})), 2)
        self.assertEqual(layout.key_map_index(frozenset({"option"})), 2)
        self.assertEqual(layout.key_map_index(frozenset({"option", "caps"})), 3)

    def test_a_modifier_without_keys_selects_no_modifier_at_all(self):
        layout = parse_selects('<keyMapSelect mapIndex="1"><modifier/></keyMapSelect>')
        self.assertEqual(layout.key_map_index(frozenset()), 1)
        self.assertEqual(layout.key_map_index(frozenset({"caps"})), 7)

    def test_the_default_index_is_zero_when_not_written(self):
        self.assertEqual(parse_selects("", default_index="").default_index, 0)
        self.assertEqual(parse_selects("").default_index, 7)
        self.assertEqual(converter.Keylayout().key_map_index(frozenset()), 0)

    def test_an_unknown_token_is_named_as_written(self):
        self.assert_refused(
            "unknown modifier token 'hyper?'",
            parse_selects,
            '<keyMapSelect mapIndex="1"><modifier keys="shift hyper?"/></keyMapSelect>',
        )

    def test_modifiers_and_selects_outside_their_parent_are_ignored(self):
        layout = converter.parse_keylayout(
            document(
                '<keyMapSet id="s"/>',
                modifiers=(
                    '<modifier keys="caps"/><keyMapSelect mapIndex="8"/>'
                    '<modifierMap id="m"><keyMapSelect mapIndex="1"><modifier keys="shift"/>'
                    '</keyMapSelect><modifier keys="option"/></modifierMap>'
                    '<keyMapSelect mapIndex="9"><modifier keys="command"/></keyMapSelect>'
                ),
            )
        )
        self.assertEqual(layout.selects, [(1, [(frozenset({"shift"}), frozenset())])])


# ===================
# ===== Parsing =====
# ===================


class LayoutElementTests(RefusalCase):
    def test_the_layout_starting_at_zero_names_its_map_set_and_modifiers(self):
        layout = converter.parse_keylayout(
            document(
                '<keyMapSet id="other"/><keyMapSet id="s"/>',
                layouts=(
                    '<layouts><layout first="18" mapSet="other" modifiers="n"/>'
                    '<layout first="0" mapSet="s" modifiers="m"/>'
                    '<layout first="0" mapSet="other" modifiers="n"/></layouts>'
                ),
                modifiers='<modifierMap id="n" defaultIndex="3"/><modifierMap id="m" defaultIndex="4"/>',
            )
        )
        self.assertEqual((layout.map_set_id, layout.default_index), ("s", 4))
        self.assertEqual(layout.name, "Sample")

    def test_a_keyboard_without_a_name_has_an_empty_one(self):
        text = document('<keyMapSet id="s"/>').replace(' name="Sample"', "")
        self.assertEqual(converter.parse_keylayout(text).name, "")

    def test_each_missing_part_is_named(self):
        body = '<keyMapSet id="s"/>'
        cases = {
            'no <layout first="0"> element': document(body, layouts="<layouts></layouts>"),
            "keyMapSet 'gone' is not defined": document(
                body, layouts='<layout first="0" mapSet="gone" modifiers="m"/>'
            ),
            "keyMapSet '' is not defined": document(
                body, layouts='<layout first="0" modifiers="m"/>'
            ),
            "modifierMap 'gone' is not defined": document(
                body, layouts='<layout first="0" mapSet="s" modifiers="gone"/>'
            ),
            "modifierMap '' is not defined": document(
                body, layouts='<layout first="0" mapSet="s"/>'
            ),
        }
        for message, text in cases.items():
            with self.subTest(message):
                self.assert_refused(message, converter.parse_keylayout, text)

    def test_a_malformed_known_tag_is_refused_with_its_line(self):
        for element in ("<key code=0/>", '<when state="a" output="<"', "</action x>"):
            with self.subTest(element):
                text = "<!-- one\nline -->\n\n" + document("\n" + element)
                self.assert_refused(
                    "malformed tag on line 4 of the comment-free text",
                    converter.parse_keylayout,
                    text,
                )

    def test_a_malformed_tag_on_the_first_line_is_on_line_one(self):
        self.assert_refused(
            "malformed tag on line 1 of the comment-free text",
            converter.parse_keylayout,
            "<keyboard name=x>\n",
        )

    def test_an_unknown_element_is_ignored_even_malformed(self):
        layout = parse_map('<keyboards a=1><key code="0" output="a"/>')
        self.assertEqual(layout.key_entry(0, 0), ("output", "a"))


class KeyTests(RefusalCase):
    def test_quotes_spaces_and_line_breaks_in_tags(self):
        layout = parse_map(
            "<key code='0' output='\"'/>\n<key\n\tcode = \"1\"\n\toutput = \"'\" ></key>"
            "<key code='2' output=''/>"
        )
        self.assertEqual(
            layout.key_map_sets["s"][0],
            {0: ("output", '"'), 1: ("output", "'"), 2: ("output", "")},
        )

    def test_comments_spanning_lines_hide_only_their_own_text(self):
        layout = parse_map(
            '<!-- <key code="0"\n output="x"/> --><key code="1" output="a"/><!-- y -->'
        )
        self.assertEqual(layout.key_map_sets["s"][0], {1: ("output", "a")})

    def test_the_first_definition_of_a_key_wins_and_an_empty_one_defines_nothing(self):
        layout = parse_map(
            '<key code="0" output="a"/><key code="0" output="b"/>'
            '<key code="1"/><key code="1" action="x"/><key code="2" output="o" action="x"/>'
        )
        self.assertEqual(
            layout.key_map_sets["s"][0],
            {0: ("output", "a"), 1: ("action", "x"), 2: ("output", "o")},
        )

    def test_keys_and_key_maps_outside_their_parent_are_ignored(self):
        layout = converter.parse_keylayout(
            document(
                '<key code="1" output="x"/><keyMap index="5"/>'
                '<keyMapSet id="s"><key code="2" output="x"/>'
                '<keyMap index="0"/><key code="3" output="x"/>'
                '<keyMap index="1"><key code="4" output="d"/></keyMap><key code="5" output="x"/>'
                '</keyMapSet><keyMap index="6"><key code="6" output="x"/></keyMap>'
            )
        )
        self.assertEqual(layout.key_map_sets, {"s": {0: {}, 1: {4: ("output", "d")}}})

    def test_a_repeated_key_map_or_set_adds_to_the_first(self):
        layout = converter.parse_keylayout(
            document(
                '<keyMapSet id="s"><keyMap index="0"><key code="0" output="a"/></keyMap>'
                '<keyMap index="0"><key code="1" output="b"/></keyMap></keyMapSet>'
                '<keyMapSet id="s"><keyMap index="1"><key code="0" output="c"/></keyMap></keyMapSet>'
            )
        )
        self.assertEqual(
            layout.key_map_sets["s"],
            {0: {0: ("output", "a"), 1: ("output", "b")}, 1: {0: ("output", "c")}},
        )

    def test_a_base_map_is_read_in_the_set_it_names_or_in_its_own(self):
        layout = converter.parse_keylayout(
            document(
                '<keyMapSet id="t"><keyMap index="0"><key code="0" output="t"/></keyMap></keyMapSet>'
                '<keyMapSet id="s"><keyMap index="0"><key code="0" output="s"/></keyMap>'
                '<keyMap index="1" baseIndex="0"/>'
                '<keyMap index="2" baseMapSet="t" baseIndex="0"/>'
                '<keyMap index="3" baseMapSet="t"/></keyMapSet>'
            )
        )
        self.assertEqual(layout.key_map_bases, {"s": {1: ("s", 0), 2: ("t", 0)}})
        self.assertEqual(layout.key_entry(1, 0), ("output", "s"))
        self.assertEqual(layout.key_entry(2, 0), ("output", "t"))
        self.assertIsNone(layout.key_entry(3, 0))
        self.assertIsNone(layout.key_entry(1, 9))
        self.assertIsNone(layout.key_entry(8, 0))

    def test_a_key_map_inherits_through_eight_bases_and_not_nine(self):
        maps = "".join(
            '<keyMap index="%d" baseIndex="%d"/>' % (index, index - 1) for index in range(1, 10)
        )
        layout = converter.parse_keylayout(
            document(
                '<keyMapSet id="s"><keyMap index="0"><key code="0" output="a"/></keyMap>%s</keyMapSet>'
                % maps
            )
        )
        self.assertEqual(layout.key_entry(8, 0), ("output", "a"))
        self.assert_refused("keyMap base chain is too deep (cycle?)", layout.key_entry, 9, 0)

    def test_a_base_in_an_undefined_set_is_refused(self):
        layout = converter.parse_keylayout(
            document(
                '<keyMapSet id="s"><keyMap index="0" baseMapSet="gone" baseIndex="0"/></keyMapSet>'
            )
        )
        self.assert_refused("keyMapSet 'gone' is not defined", layout.key_entry, 0, 0)


class ActionTests(unittest.TestCase):
    def parse(self, body: str) -> Any:
        return converter.parse_keylayout(document('<keyMapSet id="s"/>' + body))

    def test_whens_keep_the_first_answer_of_each_state(self):
        layout = self.parse(
            '<actions><action id="a"><when output="a"/><when state="none" output="b"/>'
            '<when state="d" output="" next="e"/><when state="f"/>'
            '<when state="g" output="&#x67;" next="h"/></action></actions>'
        )
        self.assertEqual(layout.actions["a"].id, "a")
        self.assertEqual(
            layout.actions["a"].whens,
            {"none": ("a", None), "d": (None, "e"), "f": (None, None), "g": ("g", "h")},
        )

    def test_the_first_action_of_an_id_wins(self):
        layout = self.parse(
            '<action id="a"><when output="1"/></action><action id="a"><when output="2"/>'
            '<when state="d" output="3"/></action>'
        )
        self.assertEqual(layout.actions["a"].whens, {"none": ("1", None)})

    def test_a_when_outside_an_action_or_the_terminators_is_ignored(self):
        layout = self.parse(
            '<when state="d" output="0"/><action id="a"/><when state="d" output="1"/>'
            '<action id="b"><when state="d" output="2"/></action><when state="e" output="3"/>'
            '<terminators><when state="d" output="4"/></terminators><when state="f" output="5"/>'
        )
        self.assertEqual(layout.actions["a"].whens, {})
        self.assertEqual(layout.actions["b"].whens, {"d": ("2", None)})
        self.assertEqual(layout.terminators, {"d": "4"})

    def test_terminators_keep_the_first_output_of_each_named_state(self):
        layout = self.parse(
            '<terminators><when output="x"/><when state="d" output="^"/>'
            '<when state="d" output="~"/><when state="e"/></terminators>'
        )
        self.assertEqual(layout.terminators, {"d": "^", "e": ""})

    def test_an_unknown_element_inside_any_part_changes_nothing(self):
        layout = converter.parse_keylayout(
            document(
                '<keyMapSet id="s"><keyMap index="0"><note/><key code="0" output="a"/><note></note>'
                '<key code="1" output="b"/></keyMap></keyMapSet>'
                '<action id="x"><note state="n" output="n"/><when output="1"></when>'
                '<when state="d" output="2"/></action>'
                '<terminators><note state="n" output="n"/><when state="d" output="3"></when>'
                '<when state="e" output="4"/></terminators>',
                modifiers=(
                    '<modifierMap id="m"><keyMapSelect mapIndex="1"><note keys="caps"/>'
                    '<modifier keys="shift"></modifier><modifier keys="option"/>'
                    "</keyMapSelect></modifierMap>"
                ),
            )
        )
        self.assertEqual(layout.key_map_sets, {"s": {0: {0: ("output", "a"), 1: ("output", "b")}}})
        self.assertEqual(layout.actions["x"].whens, {"none": ("1", None), "d": ("2", None)})
        self.assertEqual(layout.terminators, {"d": "3", "e": "4"})
        required = [chosen for chosen, _optional in layout.selects[0][1]]
        self.assertEqual(required, [frozenset({"shift"}), frozenset({"option"})])


if __name__ == "__main__":
    unittest.main()
