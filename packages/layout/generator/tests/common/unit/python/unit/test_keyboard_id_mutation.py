"""Behaviour tests of the keyboard id generator (utilities/keyboard_id.py)."""

from __future__ import annotations

import unittest
from datetime import datetime
from unittest import mock

from utilities_mutation_support import load

keyboard_id = load("keyboard_id").module

TODAY = "-260309"


class FixedDatetime(datetime):
    """A clock frozen on 9 March 2026, so that every date field is padded."""

    @classmethod
    def now(cls, tz=None):
        return cls(2026, 3, 9, 14, 5, 6)


# =============================
# =============================
# ======= 1/ Compact id =======
# =============================
# =============================


class CompactIdTests(unittest.TestCase):
    def test_keeps_the_last_two_digits_of_the_millisecond_timestamp(self):
        with mock.patch.object(keyboard_id.time, "time", return_value=1700000000.125):
            self.assertEqual(keyboard_id.generate_compact_id(), "25")

    def test_milliseconds_are_truncated_not_rounded(self):
        with mock.patch.object(keyboard_id.time, "time", return_value=12.3459):
            self.assertEqual(keyboard_id.generate_compact_id(), "45")


# ==============================
# ==============================
# ======= 2/ Keyboard id =======
# ==============================
# ==============================


class SetUniqueKeyboardIdTests(unittest.TestCase):
    def setUp(self):
        self.logger = mock.patch.object(keyboard_id, "logger").start()
        mock.patch.object(keyboard_id, "datetime", FixedDatetime).start()
        self.addCleanup(mock.patch.stopall)

    def test_replaces_only_the_keyboard_id_and_keeps_the_other_attributes(self):
        content = '<?xml id="x"?>\n<keyboard group="0" id="-12" name="E">\n<keyMapSet id="layout">'
        self.assertEqual(
            keyboard_id.set_unique_keyboard_id(content, 3),
            f'<?xml id="x"?>\n<keyboard group="0" id="{TODAY}3" name="E">\n<keyMapSet id="layout">',
        )
        self.logger.success.assert_called_once_with(f"Unique id set for <keyboard>: {TODAY}3")
        self.logger.error.assert_not_called()
        self.logger.warning.assert_not_called()

    def test_only_the_first_id_of_the_first_keyboard_tag_is_rewritten(self):
        content = '<keyboard id="1" uuid="9"><keyboard id="2">'
        self.assertEqual(
            keyboard_id.set_unique_keyboard_id(content, 0),
            f'<keyboard id="{TODAY}0" uuid="9"><keyboard id="2">',
        )

    def test_returns_the_content_unchanged_and_warns_without_a_keyboard_id(self):
        content = '<keyboard name="E"><keyMapSet id="a">'
        self.assertEqual(keyboard_id.set_unique_keyboard_id(content, 1), content)
        self.logger.warning.assert_called_once()
        self.assertIn("No <keyboard ... id=...> tag", self.logger.warning.call_args.args[0])
        self.logger.success.assert_not_called()

    def test_reports_an_id_that_did_not_change(self):
        content = f'<keyboard group="0" id="{TODAY}2">'
        self.assertEqual(keyboard_id.set_unique_keyboard_id(content, 2), content)
        self.logger.error.assert_called_once()
        self.assertIn(f"identical to the old one: {TODAY}2.", self.logger.error.call_args.args[0])


if __name__ == "__main__":
    unittest.main()
