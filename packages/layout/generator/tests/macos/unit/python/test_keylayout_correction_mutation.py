"""Behaviour of the KbdEdit export correction pipeline."""

import re
import unittest
import xml.etree.ElementTree as ET
from unittest import mock

from generator_macos_loader import build_keylayout, key, keymap, load_modules

(correction,) = load_modules("keylayout_correction")


def source_layout() -> str:
    """A KbdEdit-like export carrying one witness for every correction."""
    base = [
        key(3, "action", "a"),
        key(6, "action", "a"),
        key(7, "output", "é"),
        key(10, "output", "ê"),
        key(12, "output", "è"),
        key(24, "output", "="),
        key(27, "output", "/"),
        key(50, "action", "$"),
        key(51, "action", "a"),
        key(52, "output", "&lt;"),
    ]
    content = build_keylayout(
        {
            0: base,
            4: [key(3, "output", "stale")],
            6: [key(8, "action", "a"), key(9, "action", "a")],
        },
        actions={"a": "a", "$": "$"},
    )
    content = content.replace(
        "\t<layouts>", "<!-- generated\nby KbdEdit -->\n<!-- second -->\n\t<layouts>"
    )
    return "\n\n" + content + "\n  \n\n"


class TrimBoundaryEmptyLinesTest(unittest.TestCase):
    def test_boundaries(self):
        cases = {
            "": "",
            "a": "a",
            "\n\n  a\n": "  a",
            "  a": "  a",
            " \n \n\tb  ": "\tb  ",
            "a \n\n \n": "a",
            "a\n\nb\n": "a\n\nb",
            "  x\ny": "  x\ny",
            "\n\n": "",
            "   ": "   ",
            "\n  ": "  ",
            "  \n": "",
        }
        for source, expected in cases.items():
            with self.subTest(source=source):
                self.assertEqual(correction.trim_boundary_empty_lines(source), expected)


class CorrectKeylayoutTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with mock.patch.object(correction, "validate_keylayout") as validator:
            cls.result = correction.correct_keylayout(source_layout(), 7)
        cls.validated = validator.call_args_list
        cls.root = ET.fromstring(cls.result.encode("utf-8"))

    def test_the_returned_content_is_what_was_validated(self):
        self.assertEqual(self.validated, [mock.call(self.result)])

    def test_comments_and_boundary_lines_are_removed(self):
        self.assertNotIn("<!--", self.result)
        self.assertNotIn("KbdEdit", self.result)
        self.assertTrue(self.result.startswith("<?xml"))
        self.assertTrue(self.result.endswith("</keyboard>"))
        self.assertRegex(self.result, r'maxout="3">\n\s*<layouts>')

    def test_control_option_selectors_are_rewritten(self):
        expected = {
            "4": [
                "anyControl anyOption? anyShift? caps? command?",
                "anyControl? anyOption? anyShift? caps? command",
            ],
            "5": ["anyOption caps?"],
            "6": ["anyOption anyShift caps?"],
        }
        selects = {
            select.get("mapIndex"): [m.get("keys") for m in select]
            for select in self.root.find("modifierMap")
        }
        self.assertEqual(
            [s.get("mapIndex") for s in self.root.find("modifierMap")],
            ["0", "1", "2", "3", "4", "5", "6"],
        )
        for index, keys in expected.items():
            self.assertEqual(selects[index], keys, index)

    def test_rewritten_selectors_leave_no_stray_text(self):
        for element in self.root.find("modifierMap"):
            self.assertEqual((element.text.strip(), element.tail.strip()), ("", ""))

    def test_keymaps_seven_and_eight_are_deleted(self):
        indexes = [m.get("index") for m in self.root.find("keyMapSet")]
        self.assertEqual(indexes, ["0", "1", "2", "3", "4", "5", "6"])

    def test_identifiers_are_normalised(self):
        self.assertEqual(self.root.find("modifierMap").get("id"), "commonModifiers")
        self.assertEqual(self.root.find("keyMapSet").get("id"), "layout")
        layout = self.root.find("layouts/layout")
        self.assertEqual(layout.get("modifiers"), "commonModifiers")
        self.assertEqual(layout.get("mapSet"), "layout")
        self.assertRegex(self.root.get("id"), r"^-\d{6}7$")

    def test_base_layer_swaps_and_extra_keys(self):
        base = keymap(self.result, 0)
        self.assertEqual(base[50], ("output", "ê"))
        self.assertEqual(base[10], ("output", "$"))
        self.assertEqual(base[3], ("action", "a"))
        self.assertEqual(base[51], ("output", "a"))
        self.assertEqual(base[52], ("output", "&#x003C;"))
        self.assertEqual(keymap(self.result, 6), {8: ("output", "a"), 9: ("action", "a")})

    def test_layer_names_come_from_terminators(self):
        states = [when.attrib for when in self.root.find("terminators")]
        self.assertEqual(states, [{"state": "s1_circumflex", "output": "^"}])

    def test_control_layer_is_derived_from_the_base_layer(self):
        control = keymap(self.result, 4)
        self.assertEqual(
            control,
            {
                3: ("output", "a"),
                6: ("output", "c"),
                7: ("output", "v"),
                10: ("output", "$"),
                12: ("output", "z"),
                24: ("output", "+"),
                27: ("output", "-"),
                50: ("output", "x"),
                51: ("output", "a"),
                52: ("output", "&#x003C;"),
            },
        )

    def test_output_is_sorted(self):
        codes = [int(k) for k in re.findall(r'code="(\d+)"', self.result.split("</keyMap>")[0])]
        self.assertEqual(codes, sorted(codes))
        self.assertIn('encoding="UTF-8"', self.result)
        self.assertEqual([a.get("id") for a in self.root.find("actions")], ["a", "$"])

    def test_a_validation_failure_reaches_the_caller(self):
        failure = ValueError("broken layout")
        with mock.patch.object(correction, "validate_keylayout", side_effect=failure):
            with self.assertRaisesRegex(ValueError, "broken layout"):
                correction.correct_keylayout(source_layout(), 1)


if __name__ == "__main__":
    unittest.main()
