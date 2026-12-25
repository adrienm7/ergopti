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


# ===================================
# ===== Keys bound to an action =====
# ===================================


if __name__ == "__main__":
    unittest.main()
