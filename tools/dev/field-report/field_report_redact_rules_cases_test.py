#!/usr/bin/env python3
# tools/dev/field-report/field_report_redact_rules_cases_test.py
"""Each redaction rule of field-report-redact.py on its own, with made-up values."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))

from script_loading_mutation_test import DEV, load_script  # noqa: E402

SCRIPT = DEV / "field-report/field-report-redact.py"
MODULE = load_script(SCRIPT, "field_report_redact_rules_cases_m")


def pairs(**values):
    empty = {key: set() for key in ("homes", "logins", "domains", "hosts", "names")}
    return MODULE.replacements(dict(empty, **{k: set(v) for k, v in values.items()}))


class SpellingTests(unittest.TestCase):
    def test_a_home_is_replaced_in_every_spelling(self) -> None:
        unix = pairs(homes=["/srv/zq"])
        self.assertEqual(MODULE.redact_text('"\\/srv\\/zq\\/a" /srv/zq/b', unix), '"~\\/a" ~/b')
        windows = pairs(homes=["D:\\zq"])
        self.assertEqual(MODULE.redact_text('"D:\\\\zq\\\\a" D:\\zq\\b', windows), '"~\\\\a" ~\\b')

    def test_the_longest_home_goes_first(self) -> None:
        nested = pairs(homes=["/srv/zq", "/srv/zq/profile"])
        self.assertEqual(MODULE.redact_text("/srv/zq/profile/a /srv/zq/b", nested), "~/a ~/b")

    def test_a_home_is_a_whole_path(self) -> None:
        home = pairs(homes=["/srv/zq"])
        for text in ("/mnt/srv/zq", "x/srv/zq", "/srv/zqx", "/srv/zq-old", "/srv/zq.bak"):
            with self.subTest(text=text):
                self.assertEqual(MODULE.redact_text(text, home), text)

    def test_a_serial_the_machine_reports_leaves_unlabelled(self) -> None:
        known = pairs(serials=["ZQSER123"])
        self.assertEqual(MODULE.redact_text("seen ZQSER123.", known), "seen <serial>.")

    def test_a_token_is_not_cut_out_of_a_word(self) -> None:
        login = pairs(logins=["ana"])
        self.assertEqual(MODULE.redact_text("banana anas Ana", login), "banana anas <user>")

    def test_a_windows_profile_keeps_its_drive_and_loses_its_owner(self) -> None:
        self.assertEqual(
            MODULE.redact_text("E:\\Users\\someone\\a C:/Users/other b", []),
            "E:\\Users\\<user>\\a C:/Users/<user> b",
        )


class LeakTests(unittest.TestCase):
    """The verification must see each kind on its own, whatever the rewrite did."""

    def test_each_rule_reports_its_fragment(self) -> None:
        for text, fragment in (
            ("to other.person@example.org now", "other.person@example.org"),
            ("at 02:11:22:33:44:55 now", "02:11:22:33:44:55"),
            ("Serial Number: QQ12345", "QQ12345"),
            ("in /home/someone/x", "/home/someone"),
            ("in /Users/someone/x", "/Users/someone"),
            ("was <user>@corp.example", "<user>@corp.example"),
        ):
            with self.subTest(text=text):
                self.assertIn(fragment, MODULE.leaks(text, []))

    def test_redacted_text_is_clean_and_stays_the_same(self) -> None:
        known = pairs(logins=["zelda.quux"], hosts=["zeldabox"], homes=["/home/zelda.quux"])
        text = (
            "zelda.quux@acme.example zeldabox /home/zelda.quux/a /home/other/b "
            "Serial Number: QQ12345 02:11:22:33:44:55"
        )
        once = MODULE.redact_text(text, known)
        self.assertEqual(once, "<email> <host> ~/a /home/<user>/b Serial Number: <serial> <mac>")
        self.assertEqual(MODULE.redact_text(once, known), once)
        self.assertEqual(MODULE.leaks(once, known), [])


if __name__ == "__main__":
    unittest.main()
