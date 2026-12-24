"""Behaviour tests of the generator's console logger (utilities/logger.py)."""

from __future__ import annotations

import io
import logging
import unittest
from contextlib import redirect_stderr

from utilities_mutation_support import load


def record(level: int, message: object = "hello") -> logging.LogRecord:
    """Build a log record of the given level."""
    return logging.LogRecord("t", level, __file__, 1, message, (), None)


class Capture(logging.Handler):
    """Keep the level and rendered message of every record."""

    def __init__(self):
        super().__init__()
        self.seen = []

    def emit(self, entry):
        self.seen.append((entry.levelno, entry.getMessage()))


# ====================================
# ====================================
# ======= 1/ Import time setup =======
# ====================================
# ====================================


class SetupTests(unittest.TestCase):
    def test_an_unconfigured_root_gets_an_info_stream_with_the_emoji_format(self):
        stream = io.StringIO()
        with redirect_stderr(stream):
            loaded = load("logger")
        self.assertEqual(loaded.root_level, logging.INFO)
        self.assertEqual(len(loaded.root_handlers), 1)
        loaded.root_handlers[0].handle(record(logging.INFO))
        self.assertRegex(stream.getvalue(), r"^\d\d:\d\d:\d\d INFO        hello<reset>\n$")

    def test_handlers_already_on_the_root_are_reformatted(self):
        stream = io.StringIO()
        handler = logging.StreamHandler(stream)
        loaded = load("logger", [handler])
        self.assertEqual(loaded.root_handlers, [handler])
        handler.handle(record(logging.ERROR))
        self.assertRegex(stream.getvalue(), r"^\d\d:\d\d:\d\d ❌ ERROR     <red>hello<reset>\n$")

    def test_colorama_is_initialised_with_automatic_reset(self):
        loaded = load("logger", [logging.NullHandler()])
        loaded.colorama.init.assert_called_once_with(autoreset=True)

    def test_the_custom_levels_are_named(self):
        loaded = load("logger", [logging.NullHandler()])
        self.assertEqual(loaded.level_names, {24: "LAUNCH", 25: "SUCCESS"})
        self.assertEqual((loaded.module.SUCCESS_LEVEL, loaded.module.LAUNCH_LEVEL), (25, 24))


# ========================================
# ========================================
# ======= 2/ Levels and formatting =======
# ========================================
# ========================================


class LevelMethodTests(unittest.TestCase):
    def setUp(self):
        self.loaded = load("logger", [logging.NullHandler()])

    def emit(self, threshold: int) -> list:
        # A detached logger caches isEnabledFor, so each threshold needs its own.
        logger = logging.Logger("isolated", threshold)
        capture = Capture()
        logger.addHandler(capture)
        self.loaded.success(logger, "done %s", "a")
        self.loaded.launch(logger, "start %s", "b")
        return capture.seen

    def test_each_method_logs_at_its_level_when_enabled(self):
        self.assertEqual(self.emit(24), [(25, "done a"), (24, "start b")])

    def test_each_method_is_silent_above_its_level(self):
        self.assertEqual(self.emit(25), [(25, "done a")])
        self.assertEqual(self.emit(26), [])


class FormatterTests(unittest.TestCase):
    def setUp(self):
        self.module = load("logger", [logging.NullHandler()]).module
        self.formatter = self.module.EmojiColorFormatter("%(levelcustom)s|%(message)s")

    def test_every_level_has_its_label_and_colour(self):
        expected = {
            logging.CRITICAL: "‼️  CRIT.    |<red>hello<reset>",
            logging.ERROR: "❌ ERROR     |<red>hello<reset>",
            logging.WARNING: "⚠️  WARNING  |\033[38;5;208mhello<reset>",
            25: "✅ SUCCESS  |<green>hello<reset>",
            24: "➡️  LAUNCH   |<blue>hello<reset>",
            logging.INFO: "INFO        |hello<reset>",
            logging.DEBUG: "DEBUG       |hello<reset>",
        }
        for level, line in expected.items():
            with self.subTest(level=level):
                self.assertEqual(self.formatter.format(record(level)), line)

    def test_an_unknown_level_falls_back_to_its_name_without_colour(self):
        self.assertEqual(self.formatter.format(record(33)), "Level 33: |hello<reset>")

    def test_a_non_text_message_is_rendered(self):
        self.assertEqual(self.formatter.format(record(logging.INFO, 42)), "INFO        |42<reset>")


# =================================
# =================================
# ======= 3/ Error counting =======
# =================================
# =================================


class ErrorCountingTests(unittest.TestCase):
    def setUp(self):
        self.loaded = load("logger", [logging.NullHandler()])
        self.module = self.loaded.module

    def test_the_shared_logger_is_the_ergopti_one_with_the_counter_attached(self):
        self.assertIs(self.module.logger, logging.getLogger("ergopti"))
        self.assertEqual(len(self.loaded.named_handlers), 1)
        self.assertIsInstance(self.loaded.named_handlers[0], self.module.ErrorCountingHandler)

    def test_counts_errors_only_and_resets_to_zero(self):
        counter = self.loaded.named_handlers[0]
        self.assertEqual(self.module.get_error_count(), 0)
        for level in (logging.WARNING, logging.CRITICAL, 25, 41, 39):
            counter.handle(record(level))
        self.assertEqual(self.module.get_error_count(), 0)
        counter.handle(record(logging.ERROR))
        counter.handle(record(logging.ERROR))
        self.assertEqual(self.module.get_error_count(), 2)
        self.module.reset_error_count()
        self.assertEqual(self.module.get_error_count(), 0)


if __name__ == "__main__":
    unittest.main()
