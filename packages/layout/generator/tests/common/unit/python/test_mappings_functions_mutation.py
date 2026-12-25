"""Behavioural tests for utilities/mappings_functions.py (case variants and XML escaping)."""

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


M = _load("utilities.mappings_functions")
NNBSP = "\u202f"
NBSP = "\xa0"


def variants(trigger, replacement):
    return M.generate_case_variants_for_trigger_replacement(trigger, replacement)


# ===============================
# ===== Case variant basics =====
# ===============================


class SpecialAndMixedTests(unittest.TestCase):
    def test_only_apostrophe_and_comma_have_special_uppercase(self):
        self.assertEqual(M.get_special_uppercase_variants("'"), [NNBSP + "?"])
        self.assertEqual(M.get_special_uppercase_variants(","), [NNBSP + ";"])
        for other in ["a", ".", ";", "?", ""]:
            self.assertEqual(M.get_special_uppercase_variants(other), [])

    def test_mixed_case_exists_only_for_two_letters(self):
        self.assertEqual(M.generate_mixed_case_variants("hc"), ["hC"])
        self.assertEqual(M.generate_mixed_case_variants("HC"), ["hC"])
        for trigger in ["", "a", "abc", "a'", "'b", "a1", "1a", "12"]:
            self.assertEqual(M.generate_mixed_case_variants(trigger), [], trigger)


class CaseVariantTests(unittest.TestCase):
    def test_two_letter_trigger(self):
        self.assertEqual(
            variants("Ab", "cD eF"),
            [("ab", "cd ef"), ("Ab", "Cd ef"), ("AB", "CD EF"), ("aB", "Cd ef")],
        )

    def test_long_trigger_has_no_mixed_case(self):
        self.assertEqual(variants("abc", "de"), [("abc", "de"), ("Abc", "De"), ("ABC", "DE")])

    def test_single_letter_gets_title_case_not_upper(self):
        self.assertEqual(variants("a", "bc de"), [("a", "bc de"), ("A", "Bc de")])

    def test_uncased_trigger_is_not_duplicated(self):
        self.assertEqual(variants("1", "Ab"), [("1", "ab")])

    def test_empty_trigger(self):
        self.assertEqual(variants("", "Ab"), [("", "ab")])

    def test_sharp_s_is_one_character_so_gets_no_uppercase_entry(self):
        self.assertEqual([t for t, _ in variants("ß", "xy")], ["ß", "Ss"])

    def test_apostrophe_variants(self):
        self.assertEqual(
            variants("p'", "ct"),
            [
                ("p'", "ct"),
                ("P'", "Ct"),
                ("p" + NNBSP + "?", "Ct"),
                ("P" + NNBSP + "?", "CT"),
            ],
        )

    def test_long_apostrophe_variants_keep_the_case_pattern(self):
        self.assertEqual(
            variants("ab'", "cd ef"),
            [
                ("ab'", "cd ef"),
                ("Ab'", "Cd ef"),
                ("AB'", "CD EF"),
                ("ab" + NNBSP + "?", "Cd ef"),
                ("Ab" + NNBSP + "?", "Cd ef"),
                ("AB" + NNBSP + "?", "CD EF"),
            ],
        )

    def test_comma_alone_capitalises(self):
        self.assertEqual(variants(",", "oui"), [(",", "oui"), (NNBSP + ";", "Oui")])

    def test_each_special_character_is_substituted_one_at_a_time(self):
        triggers = [t for t, _ in variants("a,'", "x")]
        self.assertIn("a" + NNBSP + ";'", triggers)
        self.assertIn("a," + NNBSP + "?", triggers)
        self.assertNotIn("a" + NNBSP + ";" + NNBSP + "?", triggers)
        self.assertEqual(len(triggers), len(set(triggers)))

    def test_special_in_the_middle_keeps_the_tail(self):
        self.assertIn(("a" + NNBSP + ";b", "X y"), variants("a,b", "x y"))


class ApplyCaseTests(unittest.TestCase):
    def test_patterns(self):
        cases = [
            ("123", "aB cD", "aB cD"),
            (";", "aB cD", "aB cD"),
            ("A", "bon JOUR", "Bon jour"),
            ("A1", "bon JOUR", "Bon jour"),
            ("AB", "bon jour", "BON JOUR"),
            ("A;B", "bon jour", "BON JOUR"),
            ("Ab", "bon JOUR", "Bon jour"),
            ("aB", "bon JOUR", "bon jour"),
            ("a", "bon JOUR", "bon jour"),
            ("a;", "bon JOUR", "Bon jour"),
            ("a?", "bon JOUR", "Bon jour"),
            ("a!", "bon JOUR", "bon jour"),
        ]
        for trigger, text, expected in cases:
            with self.subTest(trigger=trigger):
                self.assertEqual(M.apply_case_to_replacement_text(trigger, text), expected)

    def test_mixed_case_replacement(self):
        self.assertEqual(M.apply_mixed_case_to_replacement("aB", "cD"), "Cd")
        self.assertEqual(M.apply_mixed_case_to_replacement("Ab", "cD eF"), "Cd ef")
        self.assertEqual(M.apply_mixed_case_to_replacement("aB", "q"), "Q")
        self.assertEqual(M.apply_mixed_case_to_replacement("aBc", "xY"), "Xy")
        self.assertEqual(M.apply_mixed_case_to_replacement("aB", ""), "")


# ======================================
# ===== Dead key case combinations =====
# ======================================


class CaseMapTests(unittest.TestCase):
    def test_output_for_each_case_combination(self):
        value = "ab cd"
        self.assertEqual(M.get_output_for_case(False, False, value), "ab cd")
        self.assertEqual(M.get_output_for_case(False, True, value), "Ab Cd")
        self.assertEqual(M.get_output_for_case(True, False, value), "Ab Cd")
        self.assertEqual(M.get_output_for_case(True, True, value), "AB CD")

    def test_trigger_variants(self):
        self.assertEqual(M.get_trigger_variants("Ab"), [("Ab", False), ("AB", True)])

    def test_letters_get_both_key_cases(self):
        self.assertEqual(M.build_case_map([("E", "ab")], False), [("e", "ab"), ("E", "Ab")])
        self.assertEqual(M.build_case_map([("e", "ab")], True), [("e", "Ab"), ("E", "AB")])

    def test_lower_trigger_omits_the_spaced_question_mark_and_colon(self):
        self.assertEqual(
            M.build_case_map([(",", "ab")], False),
            [(",", "ab"), (";", "Ab"), (NNBSP + ";", "Ab")],
        )
        self.assertEqual(M.build_case_map([("'", "ab")], False), [("'", "ab"), ("?", "Ab")])

    def test_special_keys_with_spaced_variants_for_upper_trigger(self):
        self.assertEqual(
            M.build_case_map([(",", "ab")], True),
            [(",", "Ab"), (";", "AB"), (NNBSP + ";", "AB"), (NBSP + ":", "AB")],
        )
        self.assertEqual(
            M.build_case_map([("'", "ab")], True), [("'", "Ab"), ("?", "AB"), (NNBSP + "?", "AB")]
        )

    def test_explicit_entry_wins_over_generated_variant_in_both_orders(self):
        for mapping in ([(";", "mine"), (",", "ab")], [(",", "ab"), (";", "mine")]):
            self.assertEqual(dict(M.build_case_map(mapping, False))[";"], "mine")

    def test_other_uncased_key_has_one_entry(self):
        self.assertEqual(M.build_case_map([(".", "ab")], True), [(".", "Ab")])


class CaseSensitiveMappingsTests(unittest.TestCase):
    def test_letter_trigger_adds_uppercase_entry(self):
        source = {"f": {"trigger": "e", "map": [("a", "xy")]}}
        self.assertEqual(
            M.add_case_sensitive_mappings(source),
            {
                "f": {"trigger": "e", "map": [("a", "xy"), ("A", "Xy")]},
                "f_uppercase": {"trigger": "E", "map": [("a", "Xy"), ("A", "XY")]},
            },
        )

    def test_uncased_trigger_adds_nothing(self):
        result = M.add_case_sensitive_mappings({"f": {"trigger": "★", "map": [("a", "x")]}})
        self.assertEqual(list(result), ["f"])

    def test_comma_trigger_adds_numbered_uppercase_entries(self):
        result = M.add_case_sensitive_mappings({"f": {"trigger": ",", "map": [("a", "xy")]}})
        self.assertEqual(
            {k: v["trigger"] for k, v in result.items()},
            {
                "f": ",",
                "f_uppercase": ";",
                "f_uppercase_2": NNBSP + ";",
                "f_uppercase_3": NBSP + ":",
            },
        )
        for key in ("f_uppercase", "f_uppercase_2", "f_uppercase_3"):
            self.assertEqual(result[key]["map"], [("a", "Xy"), ("A", "XY")])

    def test_apostrophe_trigger(self):
        result = M.add_case_sensitive_mappings({"f": {"trigger": "'", "map": [("a", "x")]}})
        self.assertEqual(
            {k: v["trigger"] for k, v in result.items()},
            {"f": "'", "f_uppercase": "?", "f_uppercase_2": NNBSP + "?"},
        )

    def test_triggers_already_taken_are_skipped_without_consuming_a_number(self):
        source = {
            "f": {"trigger": ",", "map": [("a", "x")]},
            "g": {"trigger": ";", "map": [("b", "y")]},
        }
        result = M.add_case_sensitive_mappings(source)
        self.assertEqual(result["f_uppercase"]["trigger"], NNBSP + ";")
        self.assertEqual(result["f_uppercase_2"]["trigger"], NBSP + ":")
        self.assertNotIn("f_uppercase_3", result)
        self.assertEqual(result["g"]["trigger"], ";")

    def test_entry_without_map_is_copied_and_still_reserves_its_trigger(self):
        empty = {"trigger": "q", "map": [], "note": "kept"}
        result = M.add_case_sensitive_mappings(
            {"empty": empty, "f": {"trigger": "Q", "map": [("a", "x")]}}
        )
        self.assertEqual(result["empty"], empty)
        self.assertIsNot(result["empty"], empty)
        self.assertEqual(sorted(result), ["empty", "f"])
        self.assertEqual(M.add_case_sensitive_mappings({"empty": empty}), {"empty": empty})

    def test_generated_trigger_is_not_generated_twice(self):
        source = {
            "f": {"trigger": "e", "map": [("a", "x")]},
            "g": {"trigger": "e", "map": [("b", "y")]},
        }
        result = M.add_case_sensitive_mappings(source)
        self.assertEqual(sorted(result), ["f", "f_uppercase", "g"])


# ========================
# ===== XML escaping =====
# ========================


class EscapingTests(unittest.TestCase):
    def test_every_special_character(self):
        self.assertEqual(
            M.escape_xml_characters("&<>\"'a"),
            "&#x0026;&#x003C;&#x003E;&#x0022;&#x0027;a",
        )

    def test_existing_numeric_entities_are_preserved(self):
        self.assertEqual(
            M.escape_xml_characters("<&#x003C;>&#xAbf1;&"),
            "&#x003C;&#x003C;&#x003E;&#xAbf1;&#x0026;",
        )
        self.assertEqual(M.escape_xml_characters("&amp;"), "&#x0026;amp;")

    def test_unescape_known_entities_only(self):
        self.assertEqual(
            M.unescape_xml_characters("a&#x0026;&#x003C;b&#x003E;&#x0022;&#x0027;"),
            "a&<b>\"'",
        )
        self.assertEqual(M.unescape_xml_characters("x&#x0041;y&amp;"), "x&#x0041;y&amp;")

    def test_empty_values_pass_through(self):
        for value in ("", None):
            self.assertIs(M.escape_xml_characters(value), value)
            self.assertIs(M.unescape_xml_characters(value), value)

    def test_mappings_are_escaped_in_every_field(self):
        source = {
            "<f": {"trigger": "&", "map": [("<", ">"), ('"', "'")]},
            "g'": {"trigger": ">", "map": []},
            "h": {"trigger": "h", "map": None},
        }
        self.assertEqual(
            M.escape_symbols_in_mappings(source),
            {
                "&#x003C;f": {
                    "trigger": "&#x0026;",
                    "map": [("&#x003C;", "&#x003E;"), ("&#x0022;", "&#x0027;")],
                },
                "g&#x0027;": {"trigger": "&#x003E;", "map": []},
                "h": {"trigger": "h", "map": []},
            },
        )


if __name__ == "__main__":
    unittest.main()
