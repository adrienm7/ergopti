"""The generation trace of the keylayout utilities.

A maintainer reads this trace to find which step of a generation run damaged a
layout: each step must announce itself, with its arguments, at its nesting depth.
"""

import unittest

from utilities_source_loader import load_utility, logged

IDENTIFIER = load_utility("keyboard_id")
EXTRACTION = load_utility("keylayout_extraction")
MODIFICATION = load_utility("keylayout_modification")
SORTING = load_utility("keylayout_sorting")
ACTIONS = load_utility("output_action_modification")
OUTPUTS = load_utility("output_modification")


def info(*messages):
    return [("INFO", message) for message in messages]


class ExtractionTraceTests(unittest.TestCase):
    def test_keyboard_id(self):
        trace = logged(self, IDENTIFIER.set_unique_keyboard_id, '<keyboard id="1">', 0)
        self.assertEqual(
            trace[:1], info("\t\t🔹 Generating a compact unique id for the <keyboard> tag…")
        )

    def test_keymap_body(self):
        trace = logged(self, EXTRACTION.extract_keymap_body, '<keyMap index="3">x</keyMap>', 3)
        self.assertEqual(trace, info("\t\t🔹 Extracting body of keymap 3…"))

    def test_last_used_layer(self):
        trace = logged(self, EXTRACTION.get_last_used_layer, 'next="s4"')
        self.assertEqual(
            trace, info("\t\tScanning for last used layer…", "\t\tLast used layer: s4")
        )


class ModificationTraceTests(unittest.TestCase):
    def test_replace_keymap(self):
        trace = logged(self, MODIFICATION.replace_keymap, "", 2, "x")
        self.assertEqual(trace, info("\t\t🔹 Replacing keymap 2…"))

    def test_delete_keymap(self):
        self.assertEqual(
            logged(self, MODIFICATION.delete_keymap, "", 5),
            info(
                '\t🗑️ Deleting  <keyMapSelect mapIndex="5"> and <keyMap index="5"> blocks…',
                '\t\nRemoving <keyMapSelect mapIndex="5"> blocks…',
                '\t\nRemoving <keyMap index="5"> blocks…',
            ),
        )

    def test_replace_keymapselect(self):
        trace = logged(self, MODIFICATION.replace_keymapselect, "", 7, "x")
        self.assertEqual(trace, info("\t\t🔹 Replacing keyMapSelect mapIndex=7…"))

    def test_change_keymap_id(self):
        self.assertEqual(
            logged(self, MODIFICATION.change_keymap_id, "", 4, 9),
            info(
                "\t\t🔹 Changing keymap id from 4 to 9 in <keyMap> and <keyMapSelect> blocks…",
                '\t\t\tUpdating <keyMap index="4"> to <keyMap index="9">…',
                '\t\t\tUpdating <keyMapSelect mapIndex="4"> to <keyMapSelect mapIndex="9">…',
            ),
        )

    def test_modifier_map_and_key_map_set_ids(self):
        trace = logged(self, MODIFICATION.replace_modifier_map_id, '<modifierMap id="f4">')
        self.assertEqual(
            trace, info("\t\t🔹 Replacing all modifierMap id references with 'commonModifiers'…")
        )
        trace = logged(self, MODIFICATION.replace_keymapset_id_with_layout, '<keyMapSet id="a">')
        self.assertEqual(trace, info("\t\t🔹 Replacing <keyMapSet id=...> with id='layout'…"))

    def test_swap_keys(self):
        trace = logged(self, MODIFICATION.swap_keys, "", 10, 50)
        self.assertEqual(trace, info("\t\t🔹 Swapping key codes 10 and 50…"))


class SortingTraceTests(unittest.TestCase):
    def test_the_whole_sort_announces_every_step_in_order(self):
        self.assertEqual(
            logged(self, SORTING.sort_keylayout, ""),
            info(
                "\t🎨 Starting keylayout sorting…",
                "\t\t🔹 Reordering modifiers and attributes inside modifierMap…",
                "\t\t🔹 Sorting keyMaps inside keyMapSet…",
                "\t\t🔹 Sorting keys by code inside each <keyMap> of each <keyMapSet>...",
                "\t\t🔹 Sorting actions by id inside <actions> blocks…",
                "\t\t🔹 Sorting terminators by state…",
            )
            + [("SUCCESS", "\t\tKeylayout sorting complete.")],
        )


class ActionTraceTests(unittest.TestCase):
    def test_convert_actions(self):
        trace = logged(self, ACTIONS.convert_actions_to_outputs, "")
        self.assertEqual(trace, info("\t\t🔹 Converting all action attributes to output…"))

    def test_each_action_edit_is_traced_at_debug_level(self):
        cases = [
            (ACTIONS.ensure_action_block_exists, ("a",), 'Ensuring <action id="a"> block exists…'),
            (
                ACTIONS.assign_layer_to_action_block_none,
                ("a", "s1"),
                'Assigning next state s1 to <action id="a">…',
            ),
            (
                ACTIONS.add_terminator_state,
                ("x", "s2"),
                'Adding <when state="s2" output="x"/> to <terminators>…',
            ),
            (
                ACTIONS.ensure_key_uses_action_and_not_output,
                ("a", []),
                "Ensuring <key> uses action 'a' in keymaps 0, 1, 2, 3, 5, 6, 7, 8…",
            ),
            (
                ACTIONS.add_action_when_state,
                ("a", "s3", "y"),
                'Adding <when state="s3" output="y"/> to <action id="a">…',
            ),
        ]
        for call, args, message in cases:
            with self.subTest(call=call.__name__):
                trace = logged(self, call, "", *args)
                self.assertEqual(trace[0], ("DEBUG", "\t\t" + message))


class OutputTraceTests(unittest.TestCase):
    def test_each_output_fix_is_traced(self):
        cases = [
            (OUTPUTS.fix_invalid_symbols, "\t\t🔹 Fixing invalid symbols for <, > and &…"),
            (OUTPUTS.normalize_attribute_entities, "\t\t🔹 Normalizing attribute entities…"),
            (
                OUTPUTS.modify_accented_letters_shortcuts,
                "\t\t🔹 Modifying accented letter shortcuts…",
            ),
            (OUTPUTS.fix_ctrl_symbols, "\t\t🔹 Fixing keymap 4 symbols in body…"),
        ]
        for call, message in cases:
            with self.subTest(call=call.__name__):
                self.assertEqual(logged(self, call, ""), info(message))


if __name__ == "__main__":
    unittest.main()
