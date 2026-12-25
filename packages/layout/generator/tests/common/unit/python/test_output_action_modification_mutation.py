"""Behavioural tests for utilities/output_action_modification.py (actions and dead key states)."""

import importlib
import importlib.util
import os
import sys
import types
import unittest
from pathlib import Path

SOURCE_ROOT = Path(
    os.environ.get("ERGOPTI_GENERATOR_SRC") or Path(__file__).resolve().parents[4] / "src"
)
_ROOTS = ("utilities", "data", "colorama")


def _colorama_stub():
    """Stand in for the console colouring package on hosts that do not ship it."""
    stub = types.ModuleType("colorama")
    stub.Fore = types.SimpleNamespace(RED="", GREEN="", BLUE="")
    stub.Style = types.SimpleNamespace(RESET_ALL="")
    stub.init = lambda **_kwargs: None
    return stub


def _load(name):
    """Import one generator module, then restore sys.path and sys.modules."""
    saved_path = list(sys.path)
    saved = {k: v for k, v in sys.modules.items() if k.split(".")[0] in _ROOTS}
    for key in saved:
        if key != "colorama" and not key.startswith("colorama."):
            del sys.modules[key]
    try:
        if "colorama" not in sys.modules and importlib.util.find_spec("colorama") is None:
            sys.modules["colorama"] = _colorama_stub()
        sys.path.insert(0, str(SOURCE_ROOT / "common"))
        sys.path.insert(0, str(SOURCE_ROOT / "macos" / "keylayout_generation"))
        return importlib.import_module(name)
    finally:
        sys.path[:] = saved_path
        for key in [k for k in sys.modules if k.split(".")[0] in _ROOTS]:
            del sys.modules[key]
        sys.modules.update(saved)


M = _load("utilities.output_action_modification")


def keymap(index, content):
    return f'<keyMap index="{index}">{content}</keyMap>'


# ====================================
# ===== Attributes and <actions> =====
# ====================================


class ConvertTests(unittest.TestCase):
    def test_every_non_empty_action_becomes_output(self):
        body = '<key action="a"/><key action="bc"/><key action=""/>'
        self.assertEqual(
            M.convert_actions_to_outputs(body),
            '<key output="a"/><key output="bc"/><key action=""/>',
        )


class EnsureActionBlockTests(unittest.TestCase):
    def test_missing_block_is_inserted_before_first_closing_tag_only(self):
        body = "<actions>\n\t</actions><actions>\n</actions>"
        block = '\n\t\t<action id="q">\n\t\t\t<when state="none" output="q"/>\n\t\t</action>'
        self.assertEqual(
            M.ensure_action_block_exists(body, "q"),
            "<actions>" + block + "\n\t</actions><actions>\n</actions>",
        )

    def test_existing_block_is_recognised_in_any_spelling(self):
        for tag in (
            '<action id="q">',
            "<action id='q'>",
            '<action  other="1"  id = "q" >',
        ):
            body = f"<actions>{tag}</action></actions>"
            self.assertEqual(M.ensure_action_block_exists(body, "q"), body, tag)

    def test_lookalikes_do_not_count_as_existing(self):
        for tag in (
            '<action id="qq">',
            '<actionx id="q">',
            "<action id=\"q'>",
            '<action uid="x"><when state="q"/>',
        ):
            body = f"<actions>{tag}</actions>"
            self.assertIn('<action id="q">', M.ensure_action_block_exists(body, "q"), tag)

    def test_identifier_is_matched_literally(self):
        body = '<actions><action id="x"></action></actions>'
        self.assertIn('<action id=".">', M.ensure_action_block_exists(body, "."))

    def test_without_actions_block_nothing_changes(self):
        self.assertEqual(M.ensure_action_block_exists("<k/>", "q"), "<k/>")


# =======================================
# ===== Dead key states and outputs =====
# =======================================


class AssignLayerTests(unittest.TestCase):
    def test_only_the_named_action_gets_the_next_state(self):
        body = (
            '<action id="a">\n<when state="none" output="a"/>\n'
            '<when state="s1" output="z"/>\n</action>'
            '<action id="b"><when state="none" output="b"/></action>'
        )
        self.assertEqual(
            M.assign_layer_to_action_block_none(body, "a", "s2"),
            '<action id="a">\n<when state="none" next="s2"/>\n'
            '<when state="s1" output="z"/>\n</action>'
            '<action id="b"><when state="none" output="b"/></action>',
        )

    def test_identifier_is_matched_literally(self):
        body = '<action id="x"><when state="none" output="x"/></action>'
        self.assertEqual(M.assign_layer_to_action_block_none(body, ".", "s2"), body)


class TerminatorTests(unittest.TestCase):
    BODY = '<terminators>\n\t\t<when state="s10" output="a"/>\n\t</terminators>'

    def test_line_is_appended_inside_the_block(self):
        self.assertEqual(
            M.add_terminator_state(self.BODY, "o", "s1"),
            '<terminators>\n\t\t<when state="s10" output="a"/>\n\t'
            '\t<when state="s1" output="o"/>\n\t</terminators>',
        )

    def test_duplicate_state_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "Layer s10 already exists in <terminators>"):
            M.add_terminator_state(self.BODY, "o", "s10")

    def test_state_name_is_matched_literally(self):
        self.assertIn('state="s.0"', M.add_terminator_state(self.BODY, "o", "s.0"))


class ActionWhenStateTests(unittest.TestCase):
    def test_state_is_appended_to_the_named_action_only(self):
        body = (
            '<action id="a">\n\t\t\t<when state="s10" output="1"/>\n\t\t</action>'
            '<action id="b">\n</action>'
        )
        self.assertEqual(
            M.add_action_when_state(body, "a", "s1", "o"),
            '<action id="a">\n\t\t\t<when state="s10" output="1"/>\n\t\t'
            '\t<when state="s1" output="o"/>\n\t\t</action>'
            '<action id="b">\n</action>',
        )

    def test_missing_action_is_created_first(self):
        result = M.add_action_when_state("<actions>\n\t</actions>", "a", "s1", "o")
        self.assertEqual(
            result,
            '<actions>\n\t\t<action id="a">\n\t\t\t<when state="none" output="a"/>\n\t\t'
            '\t<when state="s1" output="o"/>\n\t\t</action>\n\t</actions>',
        )

    def test_duplicate_state_is_rejected(self):
        body = '<action id="a"><when state="s1" output="1"/></action>'
        with self.assertRaisesRegex(ValueError, 'Action "a" already has state s1 defined'):
            M.add_action_when_state(body, "a", "s1", "o")

    def test_state_and_identifier_are_matched_literally(self):
        body = '<action id="x"><when state="s1"/></action><actions></actions>'
        result = M.add_action_when_state(body, ".", "s.", "o")
        self.assertIn('<action id="x"><when state="s1"/></action>', result)
        self.assertIn('<when state="s." output="o"/>', result)
        same = M.add_action_when_state('<action id="a"><when state="s1"/></action>', "a", "s.", "o")
        self.assertIn('<when state="s." output="o"/>', same)


# ===================================
# ===== Keys bound to an action =====
# ===================================


class KeyUsesActionTests(unittest.TestCase):
    def test_output_becomes_action_and_extra_keys_keep_output(self):
        body = keymap(0, '<key code="1" output="q" x="y"/><key code="2" action="q"/>')
        self.assertEqual(
            M.ensure_key_uses_action_and_not_output(body, "q", [2]),
            keymap(0, '<key code="1" x="y" action="q"/><key code="2" output="q"/>'),
        )

    def test_only_the_typing_keymaps_are_rewritten(self):
        for index in range(11):
            body = keymap(index, '\n<key code="1" output="q"/>\n')
            expected_attribute = "action" if index in (0, 1, 2, 3, 5, 6, 7, 8) else "output"
            self.assertEqual(
                M.ensure_key_uses_action_and_not_output(body, "q", []),
                keymap(index, f'\n<key code="1" {expected_attribute}="q"/>\n'),
                index,
            )

    def test_other_keys_and_other_values_are_untouched(self):
        body = keymap(0, '<key code="1" output="qq"/><key code="2" output="x"/>')
        self.assertEqual(M.ensure_key_uses_action_and_not_output(body, "q", []), body)
        self.assertEqual(M.ensure_key_uses_action_and_not_output(body, ".", []), body)

    def test_key_without_code_gets_action(self):
        self.assertEqual(
            M.ensure_key_uses_action_and_not_output(keymap(1, '<key output="q"/>'), "q", [1]),
            keymap(1, '<key action="q"/>'),
        )

    def test_identifier_with_regex_characters(self):
        body = keymap(0, '<key code="1" output="+"/>')
        self.assertEqual(
            M.ensure_key_uses_action_and_not_output(body, "+", []),
            keymap(0, '<key code="1" action="+"/>'),
        )


if __name__ == "__main__":
    unittest.main()
