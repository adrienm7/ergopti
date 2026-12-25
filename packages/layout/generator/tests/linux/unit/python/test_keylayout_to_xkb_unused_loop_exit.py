"""A looping layout converts when an unused action leads out of the loop.

Root cause encoded: the chain lengths are measured over the actions a placed key
uses, but the sequences are walked over every action, so a state only an unused
action enters had no length and raised KeyError.
"""

import unittest

from xkb_layout_samples import action, convert, dead


class UnusedLoopExitTests(unittest.TestCase):
    def test_a_state_only_an_unused_action_enters_gets_no_sequence(self):
        result = convert(
            [[action("one"), action("two")]],
            {
                "one": {**dead("s1"), "s2": (None, "s1")},
                "two": {**dead("s2"), "s1": (None, "s2")},
                "unused": {"s1": (None, "s3")},
            },
            {"s1": "a", "s2": "b"},
        )
        self.assertNotIn("s3", result.dead_sequences)
        self.assertEqual(sorted(result.dead_sequences), ["s1", "s2"])


if __name__ == "__main__":
    unittest.main()
