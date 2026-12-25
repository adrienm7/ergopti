"""A quote or a backslash in the display name stays inside its XKB string.

Root cause encoded: the name was written between quotes without escaping them,
so the symbols file of a name holding a quote no longer parsed.
"""

from __future__ import annotations

import unittest

from xkb_layout_samples import KEY_NAMES, converter, keylayout, output


class QuotedDisplayNameTests(unittest.TestCase):
    def test_quotes_and_backslashes_are_escaped(self):
        text = keylayout([[output("a")]])
        result = converter.convert(
            text, [(KEY_NAMES[0], 0, False)], "sample", 'My "best" \\ one', None
        )
        self.assertIn('name[Group1] = "My \\"best\\" \\\\ one";', result.symbols_text)


if __name__ == "__main__":
    unittest.main()
