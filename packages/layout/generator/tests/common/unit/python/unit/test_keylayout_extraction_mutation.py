"""Behaviour tests of the .keylayout readers (utilities/keylayout_extraction.py)."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path
from unittest import mock

from utilities_mutation_support import load

extraction = load("keylayout_extraction").module


def plist(*entries: tuple[str, str]) -> str:
    """Build a version.plist holding the given key and string pairs."""
    body = "".join(f"<key>{key}</key><string>{value}</string>" for key, value in entries)
    return f'<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>{body}</dict></plist>'


class LoggerTestCase(unittest.TestCase):
    """Replace the module logger for the duration of each test."""

    def setUp(self):
        patcher = mock.patch.object(extraction, "logger")
        self.logger = patcher.start()
        self.addCleanup(patcher.stop)


# ===================================
# ===================================
# ======= 1/ Name and version =======
# ===================================
# ===================================


class NameAndVersionTests(unittest.TestCase):
    def test_the_first_name_attribute_is_the_layout_name(self):
        content = '<keyboard name="My Layout"><x name="Other">'
        self.assertEqual(extraction.extract_name(content), "My Layout")

    def test_a_layout_without_a_name_is_unknown(self):
        self.assertEqual(extraction.extract_name('<keyboard name="">'), "Unknown")

    def test_the_version_is_the_tail_after_a_spaced_v(self):
        cases = {
            'name="Ergopti v2.2.0 Beta 4"': "v2.2.0 Beta 4",
            'name="Ergopti v2.2 Plus"': "v2.2 Plus",
            'name="Ergoptiv2"': "",
            'name="Ergopti v"': "",
            'name="Ergopti"': "",
            "<keyboard>": "",
        }
        for content, version in cases.items():
            with self.subTest(content=content):
                self.assertEqual(extraction.extract_version(content), version)

    def test_the_enhanced_reader_accepts_both_naming_styles(self):
        cases = {
            'name="Ergopti v2.1.3"': "v2.1.3",
            'name="Ergopti v 2.1 "': "v2.1",
            'name="Ergopti v2.2 Plus"': "v2.2",
            'name="Ergopti v2.2 Plus Plus"': "v2.2",
            'name="Ergopti v2.2 Plus Beta"': "v2.2 Plus Beta",
            'name="Ergopti_v2_2_0"': "v2.2.0",
            'name="Ergopti_v3_plus"': "v3",
            'name="Ergopti_version"': "",
            'name="Ergopti"': "",
            "<keyboard>": "",
        }
        for content, version in cases.items():
            with self.subTest(content=content):
                self.assertEqual(extraction.extract_version_enhanced(content), version)


# ==========================================
# ==========================================
# ======= 2/ Version from the bundle =======
# ==========================================
# ==========================================


class PlistVersionTests(LoggerTestCase):
    def setUp(self):
        super().setUp()
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)

    def put(self, relative: str, text: str) -> Path:
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def version(self, layout: str) -> str:
        return extraction.extract_version_enhanced('name="E v1"', self.root / layout)

    def test_the_bundle_plist_wins_over_the_layout_name(self):
        self.put("E.bundle/Contents/version.plist", plist(("BuildVersion", " 2.5 ")))
        self.assertEqual(self.version("E.bundle/Contents/Resources/e.keylayout"), "v2.5")

    def test_a_layout_directly_under_the_bundle_finds_the_contents_plist(self):
        self.put("E.bundle/Contents/version.plist", plist(("SourceVersion", "v3.0")))
        self.assertEqual(self.version("E.bundle/Resources/e.keylayout"), "v3.0")

    def test_the_bundle_is_still_recognised_after_the_last_step_up(self):
        self.put("E.bundle/Contents/version.plist", plist(("BuildVersion", "4")))
        self.assertEqual(self.version("E.bundle/a/b/c/e.keylayout"), "v4")

    def test_the_bundle_contents_plist_stops_the_search(self):
        self.put("E.bundle/Contents/version.plist", plist(("BuildVersion", "5")))
        self.put("E.bundle/version.plist", plist(("BuildVersion", "6")))
        self.assertEqual(self.version("E.bundle/Resources/e.keylayout"), "v5")

    def test_the_search_covers_three_folders_and_no_more(self):
        self.put("a/b/version.plist", plist(("BuildVersion", "7")))
        self.assertEqual(self.version("a/b/c/d/e.keylayout"), "v7")
        self.assertEqual(self.version("a/b/c/d/f/e.keylayout"), "v1")
        self.logger.debug.assert_not_called()

    def test_the_nearest_plist_wins(self):
        self.put("a/version.plist", plist(("BuildVersion", "1.1")))
        self.put("a/b/version.plist", plist(("BuildVersion", "2.2")))
        self.assertEqual(self.version("a/b/e.keylayout"), "v2.2")

    def test_other_keys_and_blank_versions_are_skipped(self):
        self.put(
            "version.plist",
            plist(("ProjectName", "x"), ("BuildVersion", "  "), ("SourceVersion", "9")),
        )
        self.assertEqual(self.version("e.keylayout"), "v9")

    def test_a_plist_without_a_usable_version_falls_back_to_the_name(self):
        documents = [
            plist(("ProjectName", "x")),
            "<plist/>",
            "<plist><dict><key>BuildVersion</key></dict></plist>",
        ]
        for document in documents:
            with self.subTest(document=document):
                self.put("version.plist", document)
                self.assertEqual(self.version("e.keylayout"), "v1")
        self.logger.debug.assert_not_called()

    def test_a_broken_plist_is_reported_and_falls_back_to_the_name(self):
        self.put("version.plist", "<plist>")
        self.assertEqual(self.version("e.keylayout"), "v1")
        self.logger.debug.assert_called_once()
        self.assertEqual(
            self.logger.debug.call_args.args[0], "Could not extract version from plist: %s"
        )

    def test_the_file_readers_read_utf8_and_apply_their_own_rule(self):
        layout = self.put("a/e.keylayout", 'name="Ergöpti v2 Plus"')
        self.put("a/version.plist", plist(("BuildVersion", "8")))
        self.assertEqual(extraction.extract_version_from_file(layout), "v2 Plus")
        self.assertEqual(extraction.extract_version_from_file_enhanced(layout), "v8")


# ====================================
# ====================================
# ======= 3/ Blocks and layers =======
# ====================================
# ====================================


class BlockTests(LoggerTestCase):
    BODY = (
        '<keyMap index="1">\n<a/>\n</keyMap><keyMap index="10">ten</keyMap>'
        '<keyMap index="2">two</keyMap>'
    )

    def test_returns_the_inner_body_of_the_requested_keymap(self):
        self.assertEqual(extraction.extract_keymap_body(self.BODY, 1), "\n<a/>\n")
        self.assertEqual(extraction.extract_keymap_body(self.BODY, 2), "two")

    def test_a_missing_keymap_is_an_error(self):
        with self.assertRaisesRegex(ValueError, r'^<keyMap index="3"> block not found\.$'):
            extraction.extract_keymap_body(self.BODY, 3)

    def test_returns_the_first_actions_block_or_nothing(self):
        body = "<actions>\n<x/>\n</actions><actions>no</actions>"
        self.assertEqual(extraction.extract_actions_body(body), "\n<x/>\n")
        self.assertEqual(extraction.extract_actions_body("<x/>"), "")

    def test_the_last_used_layer_is_the_highest_of_states_and_nexts(self):
        for body, layer in (
            ('state="s12_a" next="s3"', 12),
            ('state="s2" next="s30"', 30),
            ('state="s4"', 4),
            ('next="s5"', 5),
            ('state="none" id="s99"', 0),
        ):
            with self.subTest(body=body):
                self.logger.reset_mock()
                self.assertEqual(extraction.get_last_used_layer(body), layer)
                self.assertEqual(self.logger.info.call_args.args[-1], layer)


# ==============================
# ==============================
# ======= 4/ Key symbols =======
# ==============================
# ==============================


class GetSymbolTests(unittest.TestCase):
    KEYS = (
        '<key code="12" output="twelve"/><key code="1" output="&amp;"/>'
        '<key code="2" action="a.b"/><key code="3" action="plain"/>'
        '<key code="5" output="a.b"/>'
    )
    ACTIONS = (
        '<action id="axb"><when state="none" output="wrong"/></action>'
        '<action id="plain"><when state="none" next="s1"/></action>'
        '<action id="a.b">\n<when state="s1" output="later"/>\n'
        '<when state="none" output="&lt;"/>\n</action>'
    )

    def test_a_direct_output_is_unescaped_and_matched_on_the_exact_code(self):
        self.assertEqual(extraction.get_symbol(self.KEYS, 1, self.ACTIONS), "&")
        self.assertEqual(extraction.get_symbol(self.KEYS, 12, ""), "twelve")
        self.assertEqual(extraction.get_symbol(self.KEYS, 5, self.ACTIONS), "a.b")

    def test_an_absent_key_gives_nothing(self):
        self.assertEqual(extraction.get_symbol(self.KEYS, 4, self.ACTIONS), "")

    def test_an_action_resolves_to_its_output_outside_any_dead_key(self):
        self.assertEqual(extraction.get_symbol(self.KEYS, 2, self.ACTIONS), "<")

    def test_an_unresolved_action_gives_its_name(self):
        self.assertEqual(extraction.get_symbol(self.KEYS, 2, ""), "a.b")
        self.assertEqual(extraction.get_symbol(self.KEYS, 3, self.ACTIONS), "plain")
        self.assertEqual(extraction.get_symbol(self.KEYS, 2, '<action id="z"></action>'), "a.b")


if __name__ == "__main__":
    unittest.main()
