# tools/build/remap-runtime/source/tests/remap_runtime_macho_refusal_mutation_test.py
"""The refusal of the Mach-O comparison carries its category however it is built."""

import unittest

from remap_runtime_macho_mutation_support import SUBJECT


class Refusal(unittest.TestCase):
    def test_the_message_is_the_category(self):
        for refusal in (SUBJECT.MachORefusal("shape"), SUBJECT.MachORefusal(code="shape")):
            self.assertEqual((refusal.code, str(refusal)), ("shape", "shape"))


if __name__ == "__main__":
    unittest.main()
