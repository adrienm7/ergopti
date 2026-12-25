"""Boundary tests of the helpers, canonical form and tables of the XKB converter.

They pin the small text helpers, the schema-1 canonical form, what one key
resolves to and the keycode and hint tables, each by returned values or by the
text of its refusal. The .keylayout reader is covered by
test_keylayout_to_xkb_mutation.py.
"""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

from xkb_layout_samples import RefusalCase, converter, document, parse_selects


# ===========================
# ===== Text primitives =====
# ===========================


class EntityTests(unittest.TestCase):
    def test_every_reference_form_is_decoded(self):
        cases = {
            "&#x41;&#x2f;&#x2F;": "A//",
            "&#233;": "é",
            "&#x1D49C;": "\U0001d49c",
            "&lt;&gt;&amp;&quot;&apos;": "<>&\"'",
            "a&#9;b": "a\tb",
        }
        for written, decoded in cases.items():
            with self.subTest(written):
                self.assertEqual(converter.decode_entities(written), decoded)

    def test_a_decoded_ampersand_does_not_start_another_reference(self):
        self.assertEqual(converter.decode_entities("&amp;lt;"), "&lt;")

    def test_unknown_references_stay_as_written(self):
        self.assertEqual(
            converter.decode_entities("&eacute; &#xZZ; & &lt"), "&eacute; &#xZZ; & &lt"
        )


class PrintableTests(unittest.TestCase):
    def test_only_control_characters_and_empty_text_are_not_printable(self):
        cases = {
            "": False,
            "\x00": False,
            "\x1f": False,
            " ": True,
            "~": True,
            "\x7f": False,
            "\x80": False,
            "\x9f": False,
            "\xa0": True,
            "ab": True,
            "a\x1f": False,
            "\x1fa": False,
        }
        for text, expected in cases.items():
            with self.subTest(repr(text)):
                self.assertIs(converter.is_printable(text), expected)

    def test_an_absent_output_is_not_printable(self):
        self.assertIs(converter.is_printable(None), False)


class ComposeTextTests(unittest.TestCase):
    def test_backslashes_and_quotes_are_escaped_once(self):
        self.assertEqual(converter.compose_string('a\\"b'), '"a\\\\\\"b"')
        self.assertEqual(converter.compose_string("é"), '"é"')

    def test_unicode_keysyms_have_at_least_four_uppercase_digits(self):
        self.assertEqual(converter.unicode_keysym("ɐ"), "U0250")
        self.assertEqual(converter.unicode_keysym("★"), "U2605")
        self.assertEqual(converter.unicode_keysym("\U0001f60a"), "U1F60A")

    def test_a_late_prefix_moves_just_before_the_first_line_it_starts(self):
        lines = [
            "<z> : 1",
            "<a> <b> <c>\t: 2",
            "",
            "<a> <b>\t: 3",
            "<y> : 4",
            "<a> <d>\t: 5",
            "<a>\t: 6",
        ]
        self.assertEqual(
            converter.prefixes_before_extensions(lines),
            [
                "<z> : 1",
                "<a>\t: 6",
                "<a> <b>\t: 3",
                "<a> <b> <c>\t: 2",
                "",
                "<y> : 4",
                "<a> <d>\t: 5",
            ],
        )

    def test_two_moved_prefixes_of_one_line_are_written_shortest_first(self):
        lines = ["<a> <b> <c> <d> : 1", "<a> <b> <c> : 2", "<a> <b> : 3", "<a> : 4"]
        self.assertEqual(converter.prefixes_before_extensions(lines), lines[::-1])

    def test_a_prefix_already_first_and_other_lines_keep_their_place(self):
        lines = ["", "<b> : 1", "<a> : 2", "<a> <a> : 3", "", "text", "<c> <a> : 4", "<a> <b> : 5"]
        self.assertEqual(converter.prefixes_before_extensions(lines), lines)


# ==========================
# ===== Canonical form =====
# ==========================

CANONICAL = {
    "schema": 1,
    "name": "Sample",
    "map_set": "s",
    "default_index": 2,
    "selects": [
        {"index": 1, "modifiers": [{"required": ["option", "shift"], "optional": ["caps"]}]}
    ],
    "key_map_sets": [
        {
            "id": "s",
            "key_maps": [
                {"index": 0, "keys": [{"code": 0, "output": "a"}, {"code": 1, "action": "x"}]},
                {"index": 1, "base": {"set": "s", "index": 0}, "keys": []},
            ],
        }
    ],
    "actions": [
        {
            "id": "x",
            "whens": [
                {"state": "none", "next": "d"},
                {"state": "d", "output": "y"},
                {"state": "e"},
            ],
        }
    ],
    "terminators": [{"state": "d", "output": "^"}],
}


class CanonicalTests(RefusalCase):
    def test_the_form_is_read_and_written_back_unchanged(self):
        layout = converter.Keylayout.from_canonical(CANONICAL)
        self.assertEqual(layout.name, "Sample")
        self.assertEqual(layout.default_index, 2)
        self.assertEqual(
            layout.selects, [(1, [(frozenset({"option", "shift"}), frozenset({"caps"}))])]
        )
        self.assertEqual(
            layout.key_map_sets, {"s": {0: {0: ("output", "a"), 1: ("action", "x")}, 1: {}}}
        )
        self.assertEqual(layout.key_map_bases, {"s": {1: ("s", 0)}})
        self.assertEqual(
            layout.actions["x"].whens, {"none": (None, "d"), "d": ("y", None), "e": (None, None)}
        )
        self.assertEqual(layout.to_canonical(), CANONICAL)

    def test_a_new_layout_is_empty(self):
        empty = {"schema": 1, "name": "", "map_set": "", "default_index": 0}
        for part in ("selects", "key_map_sets", "actions", "terminators"):
            empty[part] = []
        self.assertEqual(converter.Keylayout().to_canonical(), empty)

    def test_modifiers_are_written_in_sorted_order(self):
        layout = parse_selects(
            '<keyMapSelect mapIndex="1"><modifier keys="shift option command caps control"/>'
            '<modifier keys="shift? option? command? caps? control?"/></keyMapSelect>'
        )
        ordered = ["caps", "command", "control", "option", "shift"]
        self.assertEqual(
            layout.to_canonical()["selects"][0]["modifiers"],
            [{"required": ordered, "optional": []}, {"required": [], "optional": ordered}],
        )

    def test_numbers_written_as_text_are_read_as_numbers(self):
        form = json.loads(json.dumps(CANONICAL))
        form["default_index"] = "2"
        form["selects"][0]["index"] = "1"
        for key_map in form["key_map_sets"][0]["key_maps"]:
            key_map["index"] = str(key_map["index"])
            for key in key_map["keys"]:
                key["code"] = str(key["code"])
        form["key_map_sets"][0]["key_maps"][1]["base"]["index"] = "0"
        self.assertEqual(converter.Keylayout.from_canonical(form).to_canonical(), CANONICAL)

    def test_another_schema_or_shape_is_refused(self):
        for data in (None, [], {}, {"schema": 0}, dict(CANONICAL, schema=2)):
            with self.subTest(data=data):
                self.assert_refused(
                    "canonical keylayout must be schema 1",
                    converter.Keylayout.from_canonical,
                    data,
                )

    def test_a_malformed_part_is_reported_with_its_cause(self):
        without_name = {key: value for key, value in CANONICAL.items() if key != "name"}
        cases = {
            "malformed canonical keylayout: 'name'": without_name,
            "malformed canonical keylayout: 'NoneType' object is not iterable": dict(
                CANONICAL, selects=None
            ),
            "malformed canonical keylayout: invalid literal for int() with base 10: 'x'": dict(
                CANONICAL, default_index="x"
            ),
            "keyMapSet 'gone' is not defined": dict(CANONICAL, map_set="gone"),
        }
        for message, data in cases.items():
            with self.subTest(message):
                self.assert_refused(message, converter.Keylayout.from_canonical, data)


# ======================================
# ===== Resolution and side tables =====
# ======================================


class ResolveTests(RefusalCase):
    def resolved(self, code: int) -> tuple:
        actions = (
            '<actions><action id="plain"><when output="p"/></action>'
            '<action id="control"><when output="&#x1b;"/></action>'
            '<action id="mute"><when state="d" output="q"/></action>'
            '<action id="dead"><when output="z" next="d"/></action>'
            '<action id="bare"><when next="e"/></action></actions>'
            '<terminators><when state="d" output="^"/></terminators>'
        )
        keys = (
            '<key code="0" output="o"/><key code="1" output="&#x1b;"/><key code="2" action="plain"/>'
            '<key code="3" action="control"/><key code="4" action="mute"/>'
            '<key code="5" action="dead"/><key code="6" action="bare"/><key code="7" action="gone"/>'
        )
        layout = converter.parse_keylayout(
            document(
                '<keyMapSet id="s"><keyMap index="0">%s</keyMap></keyMapSet>%s' % (keys, actions)
            )
        )
        cell = converter.resolve(layout, 0, code)
        return cell.kind, cell.text, cell.state, cell.action

    def test_what_each_kind_of_key_types(self):
        nothing = ("none", "", "", "")
        expected = {
            0: ("text", "o", "", ""),
            1: nothing,
            2: ("text", "p", "", "plain"),
            3: nothing,
            4: nothing,
            5: ("dead", "^", "d", "dead"),
            6: ("dead", "bare", "e", "bare"),
            99: nothing,
        }
        self.assertEqual({code: self.resolved(code) for code in expected}, expected)

    def test_an_undefined_action_names_the_key_and_the_action(self):
        self.assert_refused("key 7 uses undefined action 'gone'", self.resolved, 7)


class SideTableTests(RefusalCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)

    def write(self, name: str, data: dict) -> Path:
        path = self.folder / name
        path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
        return path

    def test_keycodes_follow_the_convention_then_the_optional_keys(self):
        table = {
            "conventions": ["iso", "ansi"],
            "keys": [
                {"xkb": "TLDE", "mac": {"iso": 10, "ansi": 50}},
                {"xkb": "AC01", "mac": 0},
            ],
        }
        path = self.write("without.json", table)
        self.assertEqual(
            converter.load_keycodes(path, "iso"), [("TLDE", 10, False), ("AC01", 0, False)]
        )
        path = self.write("with.json", dict(table, extra_keys=[{"xkb": "AE13", "mac": 93}]))
        self.assertEqual(
            converter.load_keycodes(str(path), "ansi"),
            [("TLDE", 50, False), ("AC01", 0, False), ("AE13", 93, True)],
        )
        self.assert_refused(
            "unknown keycode convention 'jis'", converter.load_keycodes, path, "jis"
        )

    def test_hints_come_from_the_entry_of_the_requested_layout(self):
        path = self.write(
            "index.json",
            {
                "layouts": [
                    {"id": "bare"},
                    {
                        "id": "hinted",
                        "xkb": {"keysym_overrides": [["★", "Find"]], "base_level_only": ["★"]},
                    },
                ]
            },
        )
        hinted = converter.hints_from_index(path, "hinted")
        self.assertEqual(hinted.keysym_overrides, [("★", "Find")])
        self.assertEqual(hinted.base_level_only, ["★"])
        bare = converter.hints_from_index(str(path), "bare")
        self.assertEqual((bare.keysym_overrides, bare.base_level_only), ([], []))
        self.assert_refused(
            "layout 'gone' is not in %s" % path, converter.hints_from_index, path, "gone"
        )

    def test_unplaced_keys_are_the_ones_that_type_outside_the_table_and_the_keypad(self):
        def keys(entries: str) -> str:
            return '<keyMap index="0">%s</keyMap>' % entries

        layout = converter.parse_keylayout(
            document(
                '<keyMapSet id="s">%s</keyMapSet><keyMapSet id="t">%s</keyMapSet>'
                % (
                    keys(
                        '<key code="93" output="a"/><key code="92" output="a"/>'
                        '<key code="65" output="a"/><key code="64" output="a"/>'
                        '<key code="0" output="a"/><key code="110" output="&#x10;"/>'
                    ),
                    keys('<key code="1" action="x"/><key code="93" output="b"/>'),
                )
            )
        )
        self.assertEqual(converter.unplaced_codes(layout, [("AC01", 0, False)]), [1, 64, 93])


if __name__ == "__main__":
    unittest.main()
