"""A doubly escaped output names the same layer as the character itself.

Root cause encoded: the alias table holds lists, and one was added to a string,
so naming the layer raised TypeError.
"""

from __future__ import annotations

import unittest

from utilities_mutation_support import load


class DoubleEscapedOutputTests(unittest.TestCase):
    def test_every_aliased_entity_names_the_layer_of_its_character(self):
        module = load("layer_names").module
        for character in "<>&\"'":
            escaped = "&amp;#x%04X;" % ord(character)
            with self.subTest(character=character):
                self.assertEqual(
                    module.create_layer_name(3, escaped),
                    module.create_layer_name(3, character),
                )


if __name__ == "__main__":
    unittest.main()
