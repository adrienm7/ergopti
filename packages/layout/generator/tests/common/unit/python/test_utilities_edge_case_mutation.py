"""Edge cases of the generator utilities: odd triggers, odd folders, load-time report."""

import unittest

from utilities_source_loader import load_utility

SORTING = load_utility("keylayout_sorting")
NNBSP = "\u202f"


class SortingTests(unittest.TestCase):
    def test_an_action_without_id_sorts_before_every_named_action(self):
        named = '<action id="a"><when/></action>'
        nameless = "<action ><when/></action>"
        result = SORTING.sort_actions(f"<actions>{named}{nameless}</actions>")
        self.assertEqual(result, f"<actions>{nameless}{named}\n\t</actions>")


if __name__ == "__main__":
    unittest.main()
