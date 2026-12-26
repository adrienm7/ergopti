"""Behavioural tests for utilities/output_modification.py (entity and key rewriting)."""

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


M = _load("utilities.output_modification")


def keymap(index, content):
    return f'<keyMap index="{index}">{content}</keyMap>'


def key(code, attribute, value):
    return f'<key code="{code}" {attribute}="{value}"/>'


# ==================================
# ===== Constants and entities =====
# ==================================


class ExtraKeysTests(unittest.TestCase):
    def test_extra_keys(self):
        self.assertEqual(sorted(M.EXTRA_KEYS), [24, 27, *range(51, 151)])


class EntityTests(unittest.TestCase):
    def test_named_entities_become_hex(self):
        self.assertEqual(
            M.fix_invalid_symbols("&lt;&gt;&amp;&quot;&lt;"),
            "&#x003C;&#x003E;&#x0026;&quot;&#x003C;",
        )

    def normalize(self, value):
        result = M.normalize_attribute_entities(f'<k output="{value}"/>')
        self.assertTrue(result.startswith('<k output="') and result.endswith('"/>'), result)
        return result[len('<k output="') : -len('"/>')]

    def test_raw_characters_and_named_entities(self):
        self.assertEqual(self.normalize("a<>'b"), "a&#x003C;&#x003E;&#x0027;b")
        self.assertEqual(
            self.normalize("&lt;&gt;&amp;&quot;&apos;z"),
            "&#x003C;&#x003E;&#x0026;&#x0022;&#x0027;z",
        )

    def test_hex_entities_are_kept_and_text_after_them_is_normalised(self):
        self.assertEqual(self.normalize("&#x0041;<&#x003C;"), "&#x0041;&#x003C;&#x003C;")

    def test_lone_or_unknown_ampersands_are_escaped(self):
        self.assertEqual(self.normalize("&"), "&#x0026;")
        self.assertEqual(self.normalize("a&b"), "a&#x0026;b")
        self.assertEqual(self.normalize("&nope;"), "&#x0026;nope;")
        self.assertEqual(self.normalize("& &lt;"), "&#x0026; &#x003C;")

    def test_every_attribute_and_quote_style_but_not_text(self):
        self.assertEqual(
            M.normalize_attribute_entities("""<k a = 'x"y' action="<">a<b &</k>"""),
            '<k a="x&#x0022;y" action="&#x003C;">a<b &</k>',
        )


# ============================
# ===== Keys and keymaps =====
# ============================


class ReplaceActionTests(unittest.TestCase):
    def run_on(self, keys, keymap6="", extra=(60,)):
        body = keymap(0, keys) + keymap(6, keymap6)
        result = M.replace_action_to_output_extra_keys(body, list(extra))
        prefix, suffix = '<keyMap index="0">', "</keyMap>"
        first, second = result.split(suffix + '<keyMap index="6">')
        return first[len(prefix) :], second[: -len(suffix)]

    def test_only_extra_keys_are_converted(self):
        keys = key(60, "action", "a") + key(61, "action", "b")
        self.assertEqual(self.run_on(keys)[0], key(60, "output", "a") + key(61, "action", "b"))

    def test_dollar_on_codes_10_and_50_is_always_output(self):
        keys = key(10, "action", "$") + key(50, "action", "$") + key(11, "action", "$")
        self.assertEqual(
            self.run_on(keys)[0],
            key(10, "output", "$") + key(50, "output", "$") + key(11, "action", "$"),
        )
        others = key(10, "action", "a") + key(50, "action", "a")
        self.assertEqual(self.run_on(others)[0], others)

    def test_attributes_around_dollar_are_preserved(self):
        keys = '<key code="10" a="1" action="$" b="2"/><key code="50" c="3" action="$" d="4"/>'
        self.assertEqual(self.run_on(keys)[0], keys.replace("action=", "output="))

    def test_key_8_on_keymap_6_only(self):
        keys = key(8, "action", "j") + key(9, "action", "k")
        first, sixth = self.run_on(keys, keys)
        self.assertEqual(first, keys)
        self.assertEqual(sixth, key(8, "output", "j") + key(9, "action", "k"))

    def test_missing_keymap_6_is_an_error(self):
        with self.assertRaisesRegex(ValueError, 'keyMap index="6"'):
            M.replace_action_to_output_extra_keys(keymap(0, ""), [])


class ShortcutTests(unittest.TestCase):
    def test_accented_letter_shortcuts(self):
        body = "".join(key(code, "output", "é") for code in (6, 7, 50, 12, 8, 60))
        body += key(6, "action", "é")
        expected = "".join(
            key(code, "output", value)
            for code, value in ((6, "c"), (7, "v"), (50, "x"), (12, "z"), (8, "é"), (60, "é"))
        )
        self.assertEqual(
            M.modify_accented_letters_shortcuts(body), expected + key(6, "action", "c")
        )

    def test_ctrl_plus_and_minus(self):
        body = "".join(
            key(code, attribute, "?")
            for code in (24, 27, 240, 25)
            for attribute in ("output", "action")
        )
        expected = "".join(
            key(code, attribute, value)
            for code, value in ((24, "+"), (27, "-"), (240, "?"), (25, "?"))
            for attribute in ("output", "action")
        )
        self.assertEqual(M.fix_ctrl_symbols(body), expected)


if __name__ == "__main__":
    unittest.main()
