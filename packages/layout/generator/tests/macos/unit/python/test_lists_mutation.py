"""The key codes treated as extra keys, seen through the rewrite that uses them."""

import re
import unittest

from generator_macos_loader import load_modules

lists, output_modification = load_modules("data.lists", "utilities.output_modification")

CODES = range(200)


class ExtraKeysTest(unittest.TestCase):
    def test_control_and_keypad_codes_output_directly(self):
        keys = "".join(f'<key code="{code}" action="a"/>' for code in CODES)
        content = f'<keyMap index="0">{keys}</keyMap><keyMap index="6"></keyMap>'
        rewritten = output_modification.replace_action_to_output_extra_keys(
            content, lists.EXTRA_KEYS
        )
        direct = {int(code) for code in re.findall(r'code="(\d+)" output=', rewritten)}
        self.assertEqual(direct, {24, 27} | set(range(51, 151)))


if __name__ == "__main__":
    unittest.main()
