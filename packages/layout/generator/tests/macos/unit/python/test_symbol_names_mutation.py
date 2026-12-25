"""Symbol tables, seen through layer naming and attribute normalisation."""

import unittest

from generator_macos_loader import load_modules

layer_names, output_modification = load_modules(
    "utilities.layer_names", "utilities.output_modification"
)

NAMES = (
    "˙ abovedot|˚ abovering|' apostrophe|\\ backslash|˘ breve|ˇ caron|^ circumflex|"
    ": colon|, comma|¤ currency|¨ diaeresis|$ dollar|. dot|= equal|! exclamation|"
    "µ greek|# hashtag|? interrogation|[ left_bracket|< left_chevron|"
    '( left_parenthesis|¯ macron|- minus|˛ ogonek|+ plus|" quote|] right_bracket|'
    "> right_chevron|) right_parenthesis|ℝ RR|; semicolon|/ slash|ᵢ subscript|"
    "ᵉ superscript|~ tilde"
)
# The narrow and the ordinary no-break space, invisible in a literal.
SPACES = {"\u202f": "nnbsp", "\u00a0": "nbsp"}


class SymbolNameTest(unittest.TestCase):
    def test_each_symbol_names_its_layer(self):
        expected = dict(entry.split(" ", 1) for entry in NAMES.split("|")) | SPACES
        for symbol, name in expected.items():
            with self.subTest(name=name):
                self.assertEqual(layer_names.create_layer_name(3, symbol), f"s3_{name}")


class EntityTest(unittest.TestCase):
    def test_characters_and_named_entities_become_hex_entities(self):
        cases = {
            "<": "&#x003C;",
            "&lt;": "&#x003C;",
            ">": "&#x003E;",
            "&gt;": "&#x003E;",
            "&": "&#x0026;",
            "&amp;": "&#x0026;",
            "&quot;": "&#x0022;",
            "&apos;": "&#x0027;",
        }
        for source, expected in cases.items():
            with self.subTest(source=source):
                self.assertEqual(
                    output_modification.normalize_attribute_entities(f'output="{source}"'),
                    f'output="{expected}"',
                )

    def test_raw_quotes_are_escaped_inside_the_other_quote(self):
        self.assertEqual(
            output_modification.normalize_attribute_entities("output='\"'"),
            'output="&#x0022;"',
        )
        self.assertEqual(
            output_modification.normalize_attribute_entities('output="\'"'),
            'output="&#x0027;"',
        )


if __name__ == "__main__":
    unittest.main()
