"""Boundary tests of the Compose file and the dead-key chains of the XKB converter.

Each layout holds a few keys, so the whole list of sequences it must give is
written by hand and compared as a whole: a missing, extra, moved or reworded
line fails. The symbols file is covered by
test_keylayout_to_xkb_symbols_mutation.py.
"""

from __future__ import annotations

import re
import unittest
from typing import List, Sequence

from xkb_layout_samples import (
    SHIFT_MAP,
    RefusalCase,
    action,
    compose_file,
    compose_lines,
    convert,
    converter,
    dead,
    output,
)

_LINE_RE = re.compile(r'^(<.+>)\s*: "(.*)"$')


# ========================
# ===== Compose file =====
# ========================


class ComposeTests(unittest.TestCase):
    def test_one_dead_key_composes_its_actions_then_its_fallbacks(self):
        result = convert(
            [[action("circ"), action("a"), output("b"), output("où"), output("b")]],
            {
                "a": {"none": ("a", None), "s1": ("â", None)},
                "circ": {"none": (None, "s1"), "s1": ("&quot;", None)},
            },
            {"s1": "^"},
        )
        self.assertEqual(
            result.compose_text,
            compose_file(
                '<fiveeighths> : "où"',
                "",
                '<dead_circumflex>\t: "^"',
                '<dead_circumflex> <a>\t: "â"',
                '<dead_circumflex> <dead_circumflex>\t: "\\""',
                '<dead_circumflex> <b>\t: "^b"',
                '<dead_circumflex> <fiveeighths>\t: "^où"',
            ),
        )
        self.assertEqual(result.dead_sequences, {"s1": [["dead_circumflex"]]})
        self.assertEqual((result.conflicts, result.unheld_states, result.unplaced), ([], [], []))

    def test_states_are_separated_sorted_and_only_the_reachable_ones_written(self):
        result = convert(
            [[action("two"), action("one"), action("a")]],
            {
                "a": {
                    "none": ("a", None),
                    "never": ("x", None),
                    "s2": ("ã", None),
                    "s1": ("â", None),
                },
                "one": dead("s1"),
                "two": dead("s2"),
            },
            {"s1": "^", "s2": "~", "never": "!"},
        )
        self.assertEqual(
            result.compose_text,
            compose_file(
                "",
                '<dead_circumflex>\t: "^"',
                '<dead_circumflex> <a>\t: "â"',
                "",
                '<dead_tilde>\t: "~"',
                '<dead_tilde> <a>\t: "ã"',
            ),
        )

    def test_an_explicit_answer_never_gets_the_terminator_fallback(self):
        result = convert(
            [[action("dead"), action("mute"), action("a"), output("b")]],
            {
                "a": {"none": ("a", None), "s1": ("â", None)},
                "dead": dead("s1"),
                "mute": {"none": ("m", None), "s1": (None, None)},
            },
            {"s1": "^"},
        )
        self.assertEqual(
            compose_lines(result),
            [
                '<dead_circumflex>\t: "^"',
                '<dead_circumflex> <a>\t: "â"',
                '<dead_circumflex> <b>\t: "^b"',
            ],
        )

    def test_a_key_leaving_the_dead_state_types_nothing_and_goes_no_further(self):
        result = convert(
            [[action("dead"), action("x"), output("b")]],
            {
                "dead": {"none": (None, "s1"), "s1": ("!", None)},
                "x": {"none": ("x", None), "s1": (None, "none")},
            },
            {"s1": "^"},
        )
        self.assertEqual(result.dead_sequences["s1"], [["dead_circumflex"]])
        self.assertEqual(
            compose_lines(result),
            [
                '<dead_circumflex>\t: "^"',
                '<dead_circumflex> <dead_circumflex>\t: "!"',
                '<dead_circumflex> <b>\t: "^b"',
            ],
        )

    def test_a_fallback_already_written_is_kept_and_a_later_output_reported(self):
        # Both levels of the second key send "a": one sequence enters s2 and s3.
        result = convert(
            [
                [action("dead"), action("a1"), action("b"), output("c"), action("d")],
                [action("dead"), action("a2"), action("b"), output("c"), action("d")],
            ],
            {
                "dead": dead("s1"),
                "a1": {"none": ("a", None), "s1": (None, "s2"), "s2": ("2", None)},
                "a2": {"none": ("a", None), "s1": (None, "s3")},
                "b": {"none": ("b", None), "s3": ("!", None), "s4": ("?", None)},
                "d": {"none": ("d", None), "s3": (None, "s4")},
            },
            {"s1": "^", "s2": "=", "s3": "+", "s4": "~"},
            SHIFT_MAP,
        )
        entered = "<dead_circumflex> <a>"
        self.assertEqual(result.conflicts, [(entered + " <b>", "=b", "!")])
        written = {
            key: [line for line in compose_lines(result) if line.startswith(entered + key)]
            for key in (" <b>\t", " <c>\t", " <d>\t")
        }
        self.assertEqual(
            written,
            {
                " <b>\t": [entered + ' <b>\t: "=b"'],
                " <c>\t": [entered + ' <c>\t: "=c"'],
                " <d>\t": [entered + ' <d>\t: "~"'],
            },
            "the key d enters s4 from s3, so s2 writes no fallback over it",
        )

    def test_a_terminator_typing_nothing_gives_no_fallback(self):
        for terminators in ({}, {"s1": "&#x10;"}):
            with self.subTest(terminators):
                result = convert(
                    [[action("dead"), action("a"), output("b")]],
                    {"a": {"none": ("a", None), "s1": ("â", None)}, "dead": dead("s1")},
                    terminators,
                )
                self.assertEqual(compose_lines(result)[1:], ['<fiveeighths> <a>\t: "â"'])

    def test_every_sequence_of_a_state_without_terminator_is_written(self):
        result = convert(
            [[action("one"), action("two"), action("a")]],
            {
                "one": dead("s1"),
                "two": {"none": (None, "acute"), "s1": (None, "acute")},
                "a": {"none": ("a", None), "acute": ("á", None)},
            },
            {"s1": "^"},
        )
        self.assertEqual(
            compose_lines(result),
            [
                '<dead_acute>\t: ""',
                '<dead_acute> <a>\t: "á"',
                '<dead_circumflex> <dead_acute>\t: ""',
                '<dead_circumflex> <dead_acute> <a>\t: "á"',
            ],
        )

    def test_a_chained_dead_key_composes_from_both_keys(self):
        result = convert(
            [[action("acute"), action("grave"), action("e"), output("b")]],
            {
                "acute": {"none": (None, "acute"), "grave": (None, "both")},
                "e": {"none": ("e", None), "acute": ("é", None), "both": ("ê", None)},
                "grave": {"none": (None, "grave"), "both": ("=", None)},
            },
            {"acute": "´", "grave": "`", "both": "^"},
        )
        self.assertEqual(
            result.dead_sequences,
            {
                "acute": [["dead_acute"]],
                "grave": [["dead_grave"]],
                "both": [["dead_grave", "dead_acute"]],
            },
        )
        self.assertEqual(
            compose_lines(result),
            [
                '<dead_acute>\t: "´"',
                '<dead_acute> <e>\t: "é"',
                '<dead_acute> <b>\t: "´b"',
                '<dead_grave> <dead_acute>\t: "^"',
                '<dead_grave> <dead_acute> <e>\t: "ê"',
                '<dead_grave> <dead_acute> <dead_grave>\t: "="',
                '<dead_grave> <dead_acute> <b>\t: "^b"',
            ],
        )

    def test_one_sequence_with_two_outputs_keeps_the_first_and_reports_it_once(self):
        result = convert(
            [[action("dead"), action("a1")], [action("dead"), action("a2")]],
            {
                "dead": dead("s1"),
                "a2": {"none": ("a", None), "s1": ("2", None)},
                "a1": {"none": ("a", None), "s1": ("1", None)},
            },
            {"s1": "^"},
            SHIFT_MAP,
        )
        self.assertEqual(result.conflicts, [("<dead_circumflex> <a>", "1", "2")])
        self.assertEqual(
            compose_lines(result), ['<dead_circumflex>\t: "^"', '<dead_circumflex> <a>\t: "1"']
        )

    def test_two_actions_agreeing_on_one_sequence_are_no_conflict(self):
        same = {"none": ("a", None), "s1": ("â", None)}
        result = convert(
            [[action("dead"), action("a1")], [action("dead"), action("a2")]],
            {"dead": dead("s1"), "a1": same, "a2": same},
            {"s1": "^"},
            SHIFT_MAP,
        )
        self.assertEqual(result.conflicts, [])
        self.assertEqual(
            compose_lines(result), ['<dead_circumflex>\t: "^"', '<dead_circumflex> <a>\t: "â"']
        )


class StateKeysymTests(unittest.TestCase):
    """The keysym that ends a sequence for a key, or for an action no key uses."""

    def outputs(self, name: str, neutral: tuple, keys: Sequence[str], hints=None) -> List[str]:
        """Keysyms composing with ``name`` in the state s1."""
        result = convert(
            [[action("dead")] + list(keys)],
            {"dead": dead("s1"), name: {"none": neutral, "s1": ("!", None)}},
            {"s1": "^", "s2": "∞", "s3": "∞∞"},
            hints=hints,
        )
        found = [_LINE_RE.match(line) for line in compose_lines(result)]
        return [
            match.group(1).split()[-1].strip("<>")
            for match in found
            if match and match.group(2) == "!"
        ]

    def test_an_action_no_key_uses_composes_from_the_character_it_stands_for(self):
        cases = [
            ("e", ("x", None), "e"),
            ("★", ("x", None), "U2605"),
            ("long", ("x", None), "x"),
            ("long", ("★", None), "U2605"),
            ("long", (None, "s2"), "infinity"),
            ("long", ("x", "s2"), "infinity"),
            ("long", (None, "s4"), "long"),
            ("long", (None, None), "long"),
        ]
        for name, neutral, keysym in cases:
            with self.subTest(name=name, neutral=neutral):
                self.assertEqual(self.outputs(name, neutral, []), [keysym])

    def test_an_overridden_character_composes_from_its_override(self):
        hints = converter.XkbHints([("x", "Find")])
        self.assertEqual(self.outputs("long", ("x", None), [], hints), ["Find"])

    def test_an_unused_action_gives_way_to_the_key_sending_its_keysym(self):
        sent = {"dead": dead("s1"), "used": {"none": ("x", None)}}
        sent["keypad"] = {"none": ("x", None), "s1": ("!", None)}
        result = convert([[action("dead"), action("used")]], sent, {"s1": "^"})
        self.assertEqual(
            compose_lines(result), ['<dead_circumflex>\t: "^"', '<dead_circumflex> <x>\t: "^x"']
        )

    def test_a_key_not_typing_the_name_of_its_action_composes_from_what_it_types(self):
        self.assertEqual(self.outputs("q", ("x", None), [action("q")]), ["x"])

    def test_a_key_silent_on_its_own_composes_from_the_name_of_its_action(self):
        self.assertEqual(self.outputs("é", (None, None), [action("é")]), ["eacute"])

    def test_an_action_on_another_level_than_the_first_is_found(self):
        # The shifted keyMap lacks the last key: that key types nothing there.
        result = convert(
            [[action("dead"), output("b"), output("c")], [action("dead"), action("q")]],
            {"dead": dead("s1"), "q": {"none": ("x", None), "s1": ("!", None)}},
            {"s1": "^"},
            SHIFT_MAP,
        )
        self.assertIn('<dead_circumflex> <x>\t: "!"', compose_lines(result))
        self.assertEqual(result.key_symbols["AC03"], ["c", "c", "NoSymbol", "NoSymbol"] + ["c"] * 3)

    def test_a_dead_key_action_adds_its_trigger_to_the_character_it_names(self):
        result = convert(
            [[action("x"), action("dead")], [output("x"), action("x")]],
            {
                "dead": dead("s1"),
                "x": {"none": (None, "s2"), "s1": ("!", None)},
            },
            {"s1": "^", "s2": "∞"},
            SHIFT_MAP,
        )
        self.assertIn('<dead_circumflex> <infinity>\t: "!"', compose_lines(result))
        self.assertIn('<dead_circumflex> <x>\t: "^x"', compose_lines(result))


# ===========================
# ===== Dead-key chains =====
# ===========================


class ChainTests(RefusalCase):
    def chain(self, length: int) -> converter.Conversion:
        """A chain of ``length`` keys whose actions sort against its order."""
        names = ["k%02d" % (99 - index) for index in range(length)]
        actions = {names[0]: dead("s0")}
        for index, name in enumerate(names[1:], 1):
            actions[name] = {
                "none": ("%c" % (96 + index), None),
                "s%d" % (index - 1): (None, "s%d" % index),
            }
        return convert([[action(name) for name in names]], actions, {"s0": "^"})

    def test_a_chain_of_sixteen_keys_is_followed_whole(self):
        result = self.chain(16)
        self.assertEqual(
            result.dead_sequences["s15"], [["dead_circumflex"] + list("abcdefghijklmno")]
        )

    def test_a_longer_chain_is_refused(self):
        self.assert_refused("dead-key chains do not terminate", self.chain, 17)

    def test_a_key_that_types_and_enters_a_state_is_reported_and_not_chained(self):
        result = convert(
            [[action("two"), action("one"), action("a")]],
            {
                "a": {"none": ("a", None), "s2": ("2", "s2"), "s1": ("1", "s3")},
                "b": {"s1": ("0", "s1"), "s4": ("4", "s4")},
                "one": dead("s1"),
                "two": dead("s2"),
            },
            {"s1": "^", "s2": "~"},
        )
        self.assertEqual(result.unheld_states, ["s1", "s2"])
        self.assertEqual(
            result.dead_sequences, {"s1": [["dead_circumflex"]], "s2": [["dead_tilde"]]}
        )

    def test_a_loop_keeps_the_sequences_of_two_keys(self):
        result = convert(
            [[action("one"), action("two"), action("a")]],
            {
                "a": {"none": ("a", None), "s1": ("1", None), "s2": ("2", None)},
                "keypad": {"s1": (None, "s2")},
                "one": {"none": (None, "s1"), "s2": (None, "s1")},
                "two": {"none": (None, "s2"), "s1": (None, "s2")},
            },
            {"s1": "^", "s2": "~"},
        )
        self.assertEqual(
            result.dead_sequences,
            {
                "s1": [["dead_circumflex"], ["dead_tilde", "dead_circumflex"]],
                "s2": [["dead_tilde"], ["dead_circumflex", "dead_tilde"]],
            },
        )

    def test_a_state_deeper_than_a_loop_keeps_its_shortest_sequences(self):
        result = convert(
            [[action("one"), action("b"), action("c"), action("d")]],
            {
                "one": {"none": (None, "s1"), "s1": (None, "s1")},
                "b": {"none": ("b", None), "s1": (None, "s2")},
                "c": {"none": ("c", None), "s2": (None, "s3")},
                "d": {"none": ("d", None), "s3": (None, "s4")},
            },
            {"s1": "^"},
        )
        trigger = "dead_circumflex"
        self.assertEqual(
            result.dead_sequences,
            {
                "s1": [[trigger], [trigger, trigger]],
                "s2": [[trigger, "b"]],
                "s3": [[trigger, "b", "c"]],
                "s4": [[trigger, "b", "c", "d"]],
            },
        )

    def test_states_reached_two_ways_without_a_loop_keep_every_sequence(self):
        result = convert(
            [
                [
                    action("one"),
                    action("two"),
                    action("b"),
                    action("c"),
                    action("hold"),
                    action("leave"),
                ]
            ],
            {
                "one": dead("s1"),
                "two": {"none": (None, "s2"), "s1": (None, "s2")},
                "b": {"none": ("b", None), "s2": (None, "s3"), "s1": (None, "s3")},
                "c": {"none": ("c", None), "s3": (None, "s4")},
                # It types, so staying in s1 is no loop either.
                "hold": {"none": ("h", None), "s1": ("1", "s1"), "s2": (None, "s5")},
                # Leaving the dead key for the neutral state is none.
                "leave": {"none": ("l", None), "s1": (None, "none")},
                # No key uses it: the loop it would close cannot be typed.
                "unused": {"s4": (None, "s1")},
            },
            {"s1": "^", "s2": "~"},
        )
        self.assertEqual(
            sorted(result.dead_sequences["s4"]),
            [
                ["dead_circumflex", "b", "c"],
                ["dead_circumflex", "dead_tilde", "b", "c"],
                ["dead_tilde", "b", "c"],
            ],
        )

        self.assertEqual(
            sorted(result.dead_sequences["s5"]),
            [["dead_circumflex", "dead_tilde", "h"], ["dead_tilde", "h"]],
        )

    def test_a_loop_through_an_action_no_key_uses_is_no_loop(self):
        result = convert(
            [[action("one"), action("b"), action("c")]],
            {
                "one": dead("s1"),
                "b": {"none": ("b", None), "s1": (None, "s2")},
                "c": {"none": ("c", None), "s2": (None, "s3")},
                "unused": {"s2": (None, "s1")},
            },
            {"s1": "^"},
        )
        self.assertEqual(result.dead_sequences["s3"], [["dead_circumflex", "b", "c"]])
        self.assertEqual(result.dead_sequences["s1"], [["dead_circumflex"]])


class ShadowingTests(unittest.TestCase):
    def test_a_trigger_freed_by_a_shadowed_state_is_checked_again(self):
        # The locale extends <dead_circumflex> <dead_acute>. The state named after
        # the keysym leaves it first; the second state typing "^" then takes it.
        result = convert(
            [[action("circ"), action("other"), action("acute")]],
            {
                "circ": dead("circumflex"),
                "other": dead("s1"),
                "acute": {
                    "none": (None, "acute"),
                    "circumflex": ("1", None),
                    "s1": ("2", None),
                },
            },
            {"circumflex": "^", "s1": "^", "acute": "´"},
        )
        self.assertEqual(
            result.dead_triggers,
            {"acute": "dead_acute", "circumflex": "fiveeighths", "s1": "fivesixths"},
        )
        self.assertIn('<fiveeighths> <dead_acute>\t: "1"', compose_lines(result))
        self.assertIn('<fivesixths> <dead_acute>\t: "2"', compose_lines(result))


if __name__ == "__main__":
    unittest.main()
