"""Behaviour tests of the .keylayout sorters (utilities/keylayout_sorting.py)."""

from __future__ import annotations

import unittest
from unittest import mock

from utilities_mutation_support import load

sorting = load("keylayout_sorting").module


class LoggerTestCase(unittest.TestCase):
    """Replace the module logger for the duration of each test."""

    def setUp(self):
        patcher = mock.patch.object(sorting, "logger")
        self.logger = patcher.start()
        self.addCleanup(patcher.stop)


# ========================================
# ========================================
# ======= 1/ Modifiers and keymaps =======
# ========================================
# ========================================


class ModifierTests(LoggerTestCase):
    def test_sorts_modifier_names_ignoring_case_and_normalises_the_encoding(self):
        body = (
            '<?xml encoding="utf-8"?><modifier keys="command  anyShift Caps"/>'
            '<modifier keys="b a" x="1">'
        )
        self.assertEqual(
            sorting.reorder_modifiers_and_attributes(body),
            '<?xml encoding="UTF-8"?><modifier keys="anyShift Caps command"/>'
            '<modifier keys="a b" x="1">',
        )


class KeyMapOrderTests(LoggerTestCase):
    def test_orders_keymaps_numerically_in_each_set(self):
        one = '<keyMap index="10">\nten\n</keyMap>'
        two = '<keyMap index="2">two</keyMap>'
        body = f'<keyMapSet id="a">{one}{two}</keyMapSet>|<keyMapSet id="b">{one}{two}</keyMapSet>'
        ordered = f"\n\t\t{two}\n\t\t{one}\n\t</keyMapSet>"
        self.assertEqual(
            sorting.sort_keymaps(body),
            f'<keyMapSet id="a">{ordered}|<keyMapSet id="b">{ordered}',
        )

    def test_an_empty_set_is_left_as_is_with_a_warning(self):
        body = '<keyMapSet id="a">\n  </keyMapSet>'
        self.assertEqual(sorting.sort_keymaps(body), body)
        self.logger.warning.assert_called_once()
        self.assertIn("No <keyMap> blocks", self.logger.warning.call_args.args[0])


class KeyOrderTests(LoggerTestCase):
    def test_orders_keys_numerically_inside_each_keymap(self):
        body = (
            '<keyMapSet id="a">\n<keyMap index="0">\n <key code="10"/>\n <key code="2"/>'
            '\n <key output="no code"/>\n</keyMap>\n<keyMap index="1">\n <key code="1"/>'
            '\n <key code="0"/></keyMap>\n<keyMap index="2">\n <key output="x"/>'
            '\n <key code="0"/></keyMap></keyMapSet>'
        )
        self.assertEqual(
            sorting.sort_keys(body),
            '<keyMapSet id="a">\n<keyMap index="0">\n <key output="no code"/>'
            '\n <key code="2"/>\n <key code="10"/>\n\t\t</keyMap>\n<keyMap index="1">'
            '\n <key code="0"/>\n <key code="1"/>\n\t\t</keyMap>\n<keyMap index="2">'
            '\n <key output="x"/>\n <key code="0"/>\n\t\t</keyMap></keyMapSet>',
        )

    def test_keys_outside_a_keymap_set_are_not_reordered(self):
        body = '<keyMap index="0"><key code="2"/><key code="1"/></keyMap>'
        self.assertEqual(sorting.sort_keys(body), body)


# ==========================================
# ==========================================
# ======= 2/ Actions and terminators =======
# ==========================================
# ==========================================


class SortKeyTests(unittest.TestCase):
    def test_ranks_lowercase_then_uppercase_then_other_characters(self):
        self.assertEqual(sorting.sort_key("aB1_"), ((0, "a"), (1, "B"), (2, "1"), (2, "_")))

    def test_accents_are_ignored(self):
        self.assertEqual(sorting.sort_key("éÀ"), ((0, "e"), (1, "A")))


class ActionOrderTests(LoggerTestCase):
    def test_orders_actions_by_id_in_every_actions_block(self):
        upper = '\n <action id="A">\n  <when/>\n </action>'
        lower = "\n <action id='z'><when/></action>"
        symbol = '\n <action id="!"><when/></action>'
        unnamed = "\n <action><when/></action>"
        block = f"<actions>{symbol}{upper}{lower}{unnamed}\n</actions>"
        ordered = f"<actions>{unnamed}{lower}{upper}{symbol}\n\t</actions>"
        self.assertEqual(sorting.sort_actions(f"{block}|{block}"), f"{ordered}|{ordered}")


class TerminatorOrderTests(LoggerTestCase):
    def test_orders_terminators_by_state_number(self):
        body = (
            '<terminators>\n <when state="s10_a" output="x"/>\n <when state="s2" output="y"/>'
            '\n <when state="other" output="z"/>'
            '\n <when state="s0" output="w"/>\n</terminators>'
        )
        self.assertEqual(
            sorting.sort_terminators(body),
            '<terminators>\n <when state="other" output="z"/>\n <when state="s0" output="w"/>'
            '\n <when state="s2" output="y"/>'
            '\n <when state="s10_a" output="x"/>\n\t</terminators>',
        )


# =================================
# =================================
# ======= 3/ Whole pipeline =======
# =================================
# =================================


class PipelineTests(LoggerTestCase):
    def test_applies_every_sorter_and_reports_start_and_success(self):
        content = (
            '<?xml encoding="utf-8"?><modifier keys="b a"/>'
            '<keyMapSet id="a"><keyMap index="1"></keyMap>'
            '<keyMap index="0"><key code="2"/><key code="1"/></keyMap></keyMapSet>'
            '<actions><action id="b"></action><action id="a"></action></actions>'
            '<terminators><when state="s2"/><when state="s1"/></terminators>'
        )
        self.assertEqual(
            sorting.sort_keylayout(content),
            '<?xml encoding="UTF-8"?><modifier keys="a b"/>'
            '<keyMapSet id="a">\n\t\t<keyMap index="0"><key code="1"/><key code="2"/>'
            '\n\t\t</keyMap>\n\t\t<keyMap index="1">\n\t\t</keyMap>\n\t</keyMapSet>'
            '<actions><action id="a"></action><action id="b"></action>\n\t</actions>'
            '<terminators><when state="s1"/><when state="s2"/>\n\t</terminators>',
        )
        self.assertIn("Starting keylayout sorting", self.logger.info.call_args_list[0].args[0])
        self.assertIn("Keylayout sorting complete", self.logger.success.call_args.args[0])

    def test_replaces_the_fifth_modifier_selector(self):
        xml = (
            '<keyMapSelect mapIndex="4">\n<modifier keys="old"/>\n</keyMapSelect>'
            '<keyMapSelect mapIndex="5">keep</keyMapSelect>'
        )
        self.assertEqual(
            sorting.replace_keymapselect_mapindex_4(xml),
            '<keyMapSelect mapIndex="4">\n'
            '        <modifier keys="caps? anyOption? command anyControl?"/>\n'
            '        <modifier keys="caps? anyOption? anyControl"/>\n'
            '    </keyMapSelect><keyMapSelect mapIndex="5">keep</keyMapSelect>',
        )


if __name__ == "__main__":
    unittest.main()
