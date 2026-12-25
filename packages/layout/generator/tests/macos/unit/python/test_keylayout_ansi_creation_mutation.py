"""Behaviour of the ANSI variant creation."""

import unittest
from unittest import mock

from generator_macos_loader import build_keylayout, key, keymap, load_modules

(ansi,) = load_modules("keylayout_ansi_creation")


def create(content: str, variant_number: int):
    with mock.patch.object(ansi, "validate_keylayout") as validator:
        result = ansi.create_keylayout_ansi(content, variant_number)
    return result, validator


class CreateKeylayoutAnsiTest(unittest.TestCase):
    def setUp(self):
        keys = [
            key(42, "output", "diaeresis"),
            key(10, "output", "e-circumflex"),
            key(30, "output", "circumflex"),
            key(50, "output", "dollar"),
            key(11, "output", "untouched"),
        ]
        self.content = build_keylayout({0: keys, 1: keys})

    def test_name_gets_the_ansi_suffix(self):
        result, _ = create(self.content, 2)
        self.assertIn('name="Ergopti v2.2.0 ANSI"', result)

    def test_both_key_pairs_are_swapped_in_every_layer_and_sorted(self):
        result, _ = create(self.content, 2)
        for index in (0, 1):
            self.assertEqual(
                list(keymap(result, index).items()),
                [
                    (10, ("output", "dollar")),
                    (11, ("output", "untouched")),
                    (30, ("output", "diaeresis")),
                    (42, ("output", "circumflex")),
                    (50, ("output", "e-circumflex")),
                ],
            )

    def test_id_carries_the_variant_number_and_result_is_validated(self):
        result, validator = create(self.content, 4)
        self.assertRegex(result, r'<keyboard group="126" id="-\d{6}4"')
        validator.assert_called_once_with(result)

    def test_a_validation_failure_reaches_the_caller(self):
        with mock.patch.object(ansi, "validate_keylayout", side_effect=ValueError("bad")):
            with self.assertRaisesRegex(ValueError, "bad"):
                ansi.create_keylayout_ansi(self.content, 2)


if __name__ == "__main__":
    unittest.main()
