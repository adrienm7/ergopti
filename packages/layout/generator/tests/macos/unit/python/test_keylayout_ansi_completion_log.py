"""The ANSI step names itself when it ends.

Root cause encoded: its completion line was copied from the plus step, so the
build log claimed the plus variant had been created.
"""

import unittest
from unittest import mock

from generator_macos_loader import build_keylayout, key, load_modules

(ansi,) = load_modules("keylayout_ansi_creation")


class AnsiCompletionLogTests(unittest.TestCase):
    def test_the_completion_line_names_the_ansi_variant(self):
        content = build_keylayout({0: [key(10, "output", "a"), key(50, "output", "b")]})
        with mock.patch.object(ansi, "validate_keylayout"):
            with mock.patch.object(ansi.logger, "success") as success:
                ansi.create_keylayout_ansi(content, 1)
        self.assertEqual(success.call_args, mock.call("Keylayout ANSI creation complete."))


if __name__ == "__main__":
    unittest.main()
