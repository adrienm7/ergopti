"""Boundary tests of the symbols file and of the keysyms the XKB converter picks.

They complete the suite beside the converter, which replays whole registry
layouts: here each rule is alone in a layout of a few keys, so the XKB line and
the keysyms it must give are written by hand. The Compose file is covered by
test_keylayout_to_xkb_compose_mutation.py.
"""

from __future__ import annotations

import shutil
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from xkb_layout_samples import (
    GENERATION_DIR,
    SHIFT_MAP,
    RefusalCase,
    action,
    base_symbols,
    compose_file,
    compose_lines,
    convert,
    converter,
    dead,
    keylayout,
    output,
)


# ========================
# ===== Symbols file =====
# ========================


class SymbolsTests(RefusalCase):
    def test_each_xkb_level_reads_the_key_map_of_its_modifiers(self):
        pressed = ["", "caps", "shift", "shift caps", "command", "option", "shift option"]
        modifiers = '<modifierMap id="m" defaultIndex="7">%s</modifierMap>' % "".join(
            '<keyMapSelect mapIndex="%d"><modifier keys="%s"/></keyMapSelect>' % (index, keys)
            for index, keys in enumerate(pressed)
        )
        maps = [[output(text)] for text in ("a", "&#x10;", "où", "é", "★", "ɐ", "\\1", "z")]
        result = convert(maps, modifiers=modifiers)
        names = ["a", "NoSymbol", "fiveeighths", "eacute", "U2605", "U0250", "fivesixths"]
        self.assertEqual(result.key_symbols, {"AC01": names})
        self.assertIn(
            '        key <AC01> { type[group1] = "ERGOPTI_SEVEN_LEVEL", [%s] }; '
            '// a  "où" é ★ ɐ "\\1"\n' % ", ".join(names),
            result.symbols_text,
        )
        self.assertEqual(result.borrowed, {"où": "fiveeighths", "\\1": "fivesixths"})

    def test_only_the_names_and_the_converted_keys_change_in_the_template(self):
        text = keylayout([[output("a")]])
        result = converter.convert(text, [("AC02", 0, False)], "My_id_2", "N \\1 é")
        template = (GENERATION_DIR / "data" / "xkb_symbols.txt").read_text(encoding="utf-8")
        name = next(line for line in template.split("\n") if "name[Group1]" in line)
        changed = [
            (before, after)
            for before, after in zip(template.split("\n"), result.symbols_text.split("\n"))
            if before != after
        ]
        levels = ", ".join(["a"] * 7)
        self.assertEqual(
            changed,
            [
                ('xkb_symbols "ergopti" {', 'xkb_symbols "My_id_2" {'),
                (name, '\tname[Group1] = "N \\\\1 é";'),
                (
                    "        key <AC02> { [] };",
                    '        key <AC02> { type[group1] = "ERGOPTI_SEVEN_LEVEL", [%s] }; // %s'
                    % (levels, " ".join(["a"] * 7)),
                ),
            ],
        )
        self.assertEqual(template.count("\n"), result.symbols_text.count("\n"))

    def test_the_keys_the_table_cannot_place_are_reported(self):
        text = keylayout([[output("a"), output("b"), output("c")]])
        result = converter.convert(text, [("AC01", 1, False)], "sample", "Sample")
        self.assertEqual(result.unplaced, [0, 2])

    def test_a_layout_id_is_letters_digits_and_underscores(self):
        for layout_id in ("a.b", "", "a b", "a\n", "é"):
            with self.subTest(layout_id):
                self.assert_refused(
                    "layout id %r must be letters, digits and _" % layout_id,
                    converter.convert,
                    keylayout([[output("a")]]),
                    [("AC01", 0, False)],
                    layout_id,
                    "Sample",
                )

    def test_optional_keys_are_written_after_the_template_only_when_they_type(self):
        maps = [
            [output("a"), output("¥"), output("&#x10;"), output("ろ"), output("é")],
            [output("A"), output("|"), output("&#x10;"), output("&#x10;"), output("É")],
        ]
        keycodes = [
            ("AC01", 0, False),
            ("AE13", 1, True),
            ("AB11", 2, True),
            ("KPDL", 3, True),
            ("AC02", 4, True),
        ]
        text = keylayout(maps, modifiers=SHIFT_MAP)
        result = converter.convert(text, keycodes, "sample", "Sample")
        head, tail = result.symbols_text.split('\tinclude "level3(ralt_switch)"')
        self.assertEqual(
            tail,
            '\n\n\tkey <AE13> { type[group1] = "ERGOPTI_SEVEN_LEVEL", '
            "[yen, yen, bar, bar, yen, yen, yen] }; // ¥ ¥ | | ¥ ¥ ¥"
            '\n\tkey <KPDL> { type[group1] = "ERGOPTI_SEVEN_LEVEL", '
            "[U308D, U308D, NoSymbol, NoSymbol, U308D, U308D, U308D] }; // ろ ろ   ろ ろ ろ\n};",
        )
        self.assertIn("key <AC02> { type[group1]", head, "a key the template has is replaced there")
        self.assertEqual(sorted(result.key_symbols), ["AC01", "AC02", "AE13", "KPDL"])
        yen = ["yen", "yen", "bar", "bar", "yen", "yen", "yen"]
        self.assertEqual(result.key_symbols["AE13"], yen)


class TemplateTests(RefusalCase):
    """A symbols template that lost a line the converter writes to is refused."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.data = Path(folder.name) / "data"
        shutil.copytree(str(GENERATION_DIR / "data"), str(self.data))
        patcher = mock.patch.object(converter, "DATA_DIR", self.data)
        patcher.start()
        self.addCleanup(patcher.stop)

    def convert_with(self, template: str, optional: bool = False) -> converter.Conversion:
        (self.data / "xkb_symbols.txt").write_text(template, encoding="utf-8")
        keycodes = [("AC01", 0, optional)]
        return converter.convert(keylayout([[output("a")]]), keycodes, "sample", "Sample")

    def test_a_key_without_exactly_one_line_is_refused(self):
        line = "key <AC01> { [] };\n"
        self.assertEqual(self.convert_with(line).key_symbols, {"AC01": ["a"] * 7})
        for template in ("key <AC02> { [] };\n", line * 2):
            with self.subTest(template):
                self.assert_refused(
                    "the symbols template has no single line for <AC01>",
                    self.convert_with,
                    template,
                )

    def test_an_optional_key_needs_the_closing_brace(self):
        written = self.convert_with("{\n};\n", optional=True).symbols_text
        self.assertTrue(written.startswith("{\n\n\tkey <AC01> {"), written)
        self.assertTrue(written.endswith("\n};\n"), written)
        self.assertTrue(
            self.convert_with("\n};", optional=True).symbols_text.startswith("\n\n\tkey")
        )
        self.assert_refused(
            "the symbols template has no closing };", self.convert_with, "{ };", True
        )


# =========================
# ===== Keysym choice =====
# =========================


class KeysymChoiceTests(unittest.TestCase):
    def trigger(self, state: str, terminator: str, *others: str) -> str:
        result = convert(
            [[action("dead")] + [output(text) for text in others]],
            {"dead": dead(state)},
            {state: terminator} if terminator else {},
        )
        self.assertEqual(result.key_symbols["AC01"], [result.dead_triggers[state]] * 7)
        return result.dead_triggers[state]

    def test_a_state_named_after_a_dead_keysym_uses_it(self):
        names = (
            "grave acute circumflex tilde perispomeni macron breve abovedot diaeresis abovering "
            "doubleacute caron cedilla ogonek iota belowdot hook horn stroke abovecomma "
            "abovereversedcomma doublegrave belowring belowmacron belowcircumflex belowtilde "
            "belowbreve belowdiaeresis invertedbreve belowcomma currency lowline aboveverticalline "
            "belowverticalline longsolidusoverlay greek hamza"
        ).split()
        self.assertEqual(len(names), 37)
        for name in names:
            with self.subTest(name):
                self.assertEqual(self.trigger(name, "∞"), "dead_" + name)

    def test_a_nameless_state_uses_the_dead_keysym_of_its_terminator(self):
        expected = {
            "`": "dead_grave",
            "´": "dead_acute",
            "^": "dead_circumflex",
            "~": "dead_tilde",
            "¯": "dead_macron",
            "ˉ": "dead_macron",
            "˘": "dead_breve",
            "˙": "dead_abovedot",
            "¨": "dead_diaeresis",
            "˚": "dead_abovering",
            "˝": "dead_doubleacute",
            "ˇ": "dead_caron",
            "¸": "dead_cedilla",
            "˛": "dead_ogonek",
            "¤": "dead_currency",
            "µ": "dead_greek",
        }
        for terminator, keysym in expected.items():
            with self.subTest(terminator):
                self.assertEqual(self.trigger("s1", terminator), keysym)

    def test_another_terminator_lends_its_own_keysym_unless_a_key_types_it(self):
        self.assertEqual(self.trigger("s1", "∞"), "infinity")
        self.assertEqual(self.trigger("s1", "∞", "∞"), "fiveeighths")
        self.assertEqual(self.trigger("s1", "★"), "fiveeighths", "★ has no named keysym")
        self.assertEqual(self.trigger("s1", "∞∞"), "fiveeighths")
        self.assertEqual(self.trigger("s1", "w\u0302"), "fiveeighths", "two characters")
        self.assertEqual(self.trigger("s1", ""), "fiveeighths")

    def test_two_states_never_share_a_trigger(self):
        result = convert(
            [[action("one"), action("two")]],
            {"one": dead("s2"), "two": dead("s1")},
            {"s1": "^", "s2": "^"},
        )
        self.assertEqual(
            result.dead_triggers,
            {"s1": "dead_circumflex", "s2": "fiveeighths"},
            "states choose in sorted order, whatever the order of the keys",
        )

    def test_borrowed_keysyms_run_in_order_then_continue_in_the_private_area(self):
        texts = ["t%02d" % index for index in range(14)]
        result = convert([[output("⅖"), output("\U000f0001")] + [output(text) for text in texts]])
        self.assertEqual(
            base_symbols(result),
            ["twofifths", "UF0001"]
            + ["fiveeighths", "fivesixths", "fourfifths", "oneeighth", "onefifth", "onesixth"]
            + ["onethird", "seveneighths", "threeeighths", "threefifths", "twothirds"]
            + ["UF0000", "UF0002", "UF0003"],
        )
        self.assertEqual(result.borrowed["t00"], "fiveeighths")
        self.assertEqual(compose_lines(result)[0], '<fiveeighths> : "t00"')
        self.assertEqual(compose_lines(result)[-1], '<UF0003> : "t13"')
        self.assertEqual(len(compose_lines(result)), 14)

    def test_a_keysym_a_dead_key_took_is_not_borrowed_again(self):
        result = convert([[action("dead"), output("où")]], {"dead": dead("s1")}, {"s1": "⅝"})
        self.assertEqual(base_symbols(result), ["fiveeighths", "fivesixths"])

    def test_a_text_typed_twice_borrows_once(self):
        result = convert([[output("où"), output("où"), output("ça")]])
        self.assertEqual(base_symbols(result), ["fiveeighths", "fiveeighths", "fivesixths"])

    def test_an_override_replaces_the_keysym_and_frees_the_plain_one(self):
        hints = converter.XkbHints([("⅝", "Find"), ("où", "fivesixths"), ("x", "Undo")])
        result = convert([[output("⅝"), output("où"), output("ça"), output("là")]], hints=hints)
        self.assertEqual(
            base_symbols(result),
            ["Find", "fivesixths", "fiveeighths", "fourfifths"],
            "the plain keysym of an overridden output is free, the overrides are not",
        )
        self.assertEqual(
            result.compose_text,
            compose_file(
                '<Find> : "⅝"',
                '<fivesixths> : "où"',
                '<Undo> : "x"',
                '<fiveeighths> : "ça"',
                '<fourfifths> : "là"',
                "",
            ),
        )

    def test_a_dead_key_with_an_overridden_terminator_takes_the_override(self):
        hints = converter.XkbHints([("^", "Find"), ("~", "Undo")])
        result = convert(
            [[action("dead"), output("a")]],
            {"dead": dead("acute"), "x": {"acute": ("é", None)}},
            {"acute": "^"},
            hints=hints,
        )
        self.assertEqual(result.dead_triggers, {"acute": "Find"})
        self.assertEqual(
            result.compose_text,
            compose_file(
                '<Undo> : "~"',
                "",
                '<Find>\t: "^"',
                '<Find> <x>\t: "é"',
                '<Find> <a>\t: "^a"',
            ),
            "the dead key's own line replaces the override's",
        )

    def test_an_override_a_shadowed_dead_key_gave_up_keeps_its_line(self):
        # The locale extends <dead_circumflex> <dead_acute>, so the dead key moves
        # to a borrowed trigger and only the plain "^" key sends the override.
        result = convert(
            [[action("circ"), action("acute"), output("^")]],
            {
                "circ": dead("s1"),
                "acute": {"none": (None, "acute"), "s1": ("1", None)},
            },
            {"s1": "^", "acute": "´"},
            hints=converter.XkbHints([("^", "dead_circumflex")]),
        )
        self.assertEqual(base_symbols(result), ["fiveeighths", "dead_acute", "dead_circumflex"])
        self.assertEqual(
            compose_lines(result),
            [
                '<dead_circumflex> : "^"',
                '<fiveeighths>\t: "^"',
                '<fiveeighths> <dead_acute>\t: "1"',
                '<fiveeighths> <dead_circumflex>\t: "^^"',
            ],
        )

    def test_an_override_on_a_terminator_another_state_took_keeps_its_line(self):
        hints = converter.XkbHints([("^", "Find")])
        result = convert(
            [[action("one"), action("two")]],
            {"one": dead("s1"), "two": dead("s2")},
            {"s1": "~", "s2": "`"},
            hints=hints,
        )
        self.assertEqual(result.compose_text, compose_file('<Find> : "^"', ""))


class BaseLevelOnlyTests(unittest.TestCase):
    MAPS = [[action("dead"), action("j")]]
    TERMINATORS = {"s1": "^"}

    def actions(self, name: str) -> dict:
        return {"dead": dead("s1"), name: {"none": ("★", None), "s1": ("ĵ", None)}}

    def test_the_other_levels_type_the_character_naming_the_action(self):
        result = convert(
            self.MAPS, self.actions("j"), self.TERMINATORS, hints=converter.XkbHints((), ["★"])
        )
        self.assertEqual(result.key_symbols["AC02"], ["U2605"] + ["j"] * 6)
        self.assertEqual(
            result.compose_text,
            compose_file(
                "",
                '<dead_circumflex>\t: "^"',
                '<dead_circumflex> <j>\t: "ĵ"',
                '<dead_circumflex> <U2605>\t: "ĵ"',
            ),
            "the keysym of the base level composes like the named one",
        )

    def test_without_the_hint_every_level_types_the_output(self):
        result = convert(self.MAPS, self.actions("j"), self.TERMINATORS)
        self.assertEqual(result.key_symbols["AC02"], ["U2605"] * 7)
        self.assertEqual(
            compose_lines(result),
            ['<dead_circumflex>\t: "^"', '<dead_circumflex> <U2605>\t: "ĵ"'],
        )

    def test_the_base_level_still_composes_when_another_key_took_the_name(self):
        actions = dict(self.actions("j"), a1={"none": ("j", None), "s1": ("1", None)})
        result = convert(
            [self.MAPS[0] + [action("a1")]],
            actions,
            self.TERMINATORS,
            hints=converter.XkbHints((), ["★"]),
        )
        self.assertEqual(result.conflicts, [("<dead_circumflex> <j>", "1", "ĵ")])
        self.assertIn('<dead_circumflex> <U2605>\t: "ĵ"', compose_lines(result))

    def test_a_longer_action_name_and_a_plain_output_keep_the_output(self):
        result = convert(
            [[action("dead"), action("star"), output("★")]],
            self.actions("star"),
            self.TERMINATORS,
            hints=converter.XkbHints((), ["★"]),
        )
        self.assertEqual(result.key_symbols["AC02"], ["U2605"] * 7)
        self.assertEqual(result.key_symbols["AC03"], ["U2605"] * 7)

    def test_a_dead_key_is_still_shown_by_its_terminator(self):
        result = convert(
            [[action("x")]], {"x": dead("s1")}, {"s1": "★"}, hints=converter.XkbHints((), ["★"])
        )
        self.assertIn("// %s\n" % " ".join("★" * 7), result.symbols_text)

    def test_a_longer_text_is_not_added_to_the_sequences(self):
        actions = {"dead": dead("s1"), "j": {"none": ("où", None), "s1": ("ĵ", None)}}
        result = convert(self.MAPS, actions, self.TERMINATORS, hints=converter.XkbHints((), ["où"]))
        self.assertEqual(result.key_symbols["AC02"], ["fiveeighths"] + ["j"] * 6)
        self.assertEqual(
            compose_lines(result),
            [
                '<fiveeighths> : "où"',
                '<dead_circumflex>\t: "^"',
                '<dead_circumflex> <j>\t: "ĵ"',
                '<dead_circumflex> <fiveeighths>\t: "^où"',
            ],
        )


if __name__ == "__main__":
    unittest.main()
