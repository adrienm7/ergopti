"""Exact contracts of the shared installer core (layout_package).

test_layout_package.py proves the behaviours behind issue #84. This file pins
the rest of what the installers rely on: the exact text written into the XKB
tree, every refusal of a malformed value, and the bounds of each parser.
"""

from __future__ import annotations

import os
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import layout_package as package  # noqa: E402
from layout_package import LayoutSpec  # noqa: E402

ERGOPTI = LayoutSpec("ergopti")
FRENCH = LayoutSpec("fr")
LEGACY = LayoutSpec("fr", "Ergopti_v2_2_1")


class SandboxedTestCase(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.root = Path(owner.name)

    def write(self, relative, text):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path


# ==================================
# ===== 1/ Published constants =====
# ==================================


class PublishedConstantsTests(unittest.TestCase):
    """Values other programs read: file names, environment names, exit codes."""

    def test_the_names_shared_with_other_programs(self):
        self.assertEqual(package.PACKAGE_NAME, "ergopti")
        self.assertEqual(package.SUPPORTED_VARIANTS, ("ergopti", "ergopti_plus"))
        self.assertEqual(package.ERGOPTI_TYPE_NAME, "ERGOPTI_SEVEN_LEVEL")
        self.assertEqual(package.MAX_XKB_LAYOUTS, 4)
        self.assertEqual(
            (package.EXIT_OK, package.EXIT_VALIDATION, package.EXIT_INSTALL_ABORTED), (0, 3, 4)
        )
        self.assertEqual(package.MIN_LIBXKBCOMMON_CLEAN, (1, 13, 0))
        self.assertEqual(package.MIN_XKEYBOARDCONFIG_CLEAN, (2, 45, 0))
        self.assertEqual(
            package.LEGACY_TOUCHED_FILES,
            (
                ("symbols", "fr"),
                ("types", "extra"),
                ("rules", "evdev.lst"),
                ("rules", "evdev.xml"),
            ),
        )


class ValueObjectTests(unittest.TestCase):
    def test_resolved_values_cannot_be_changed_later(self):
        for value, field in ((package.resolve_roots(), "system_root"), (ERGOPTI, "layout")):
            with self.assertRaises(AttributeError):
                setattr(value, field, "other")


class RootResolutionTests(unittest.TestCase):
    def resolve(self, **environment):
        with mock.patch.dict(os.environ, environment, clear=True):
            return package.resolve_roots()

    def test_the_production_roots(self):
        roots = self.resolve()
        self.assertEqual(roots.extensions_root, Path("/usr/share/xkeyboard-config.d"))
        self.assertEqual(roots.system_root, Path("/usr/share/X11/xkb"))
        self.assertEqual(roots.cache_dir, Path("/var/lib/xkb"))
        self.assertIs(roots.sandboxed, False)
        self.assertEqual(roots.package_dir, Path("/usr/share/xkeyboard-config.d/ergopti"))

    def test_each_override_moves_its_own_root_and_marks_the_sandbox(self):
        for variable, field in (
            ("ERGOPTI_XKB_EXTENSIONS_ROOT", "extensions_root"),
            ("ERGOPTI_XKB_SYSTEM_ROOT", "system_root"),
            ("ERGOPTI_XKB_CACHE_DIR", "cache_dir"),
        ):
            with self.subTest(variable=variable):
                production = self.resolve()
                roots = self.resolve(**{variable: "/sandbox"})
                self.assertIs(roots.sandboxed, True)
                for name in ("extensions_root", "system_root", "cache_dir"):
                    expected = Path("/sandbox") if name == field else getattr(production, name)
                    self.assertEqual(getattr(roots, name), expected)


# ================================
# ===== 2/ Desktop spellings =====
# ================================


class GSettingsTests(unittest.TestCase):
    def test_values_understood(self):
        for text, expected in (
            (None, []),
            ("", []),
            ("  \n", []),
            ("@a(ss) []", []),
            ("[]", []),
            ("[ ]", []),
            ("@a(ss) [('xkb', 'fr')]", [("xkb", "fr")]),
            (" [('xkb', 'fr'), ('ibus', 'anthy')]\n", [("xkb", "fr"), ("ibus", "anthy")]),
        ):
            with self.subTest(text=text):
                self.assertEqual(package.parse_gsettings_sources(text), expected)

    def test_a_value_not_understood_is_never_an_empty_list(self):
        """None forbids the caller to overwrite the user's setting."""
        for text in (
            "[('xkb', 'fr'",
            "[name]",
            "('xkb', 'fr')",
            "{'xkb': 'fr'}",
            "[['xkb', 'fr']]",
            "(('xkb', 'fr'),)",
            "5",
            "[('xkb',)]",
            "[('xkb', 'fr', 'x')]",
            "[('xkb', 1)]",
            "[(1, 'fr')]",
            "['ab']",
        ):
            with self.subTest(text=text):
                self.assertIsNone(package.parse_gsettings_sources(text))

    def test_format_is_read_back_to_the_same_pairs(self):
        self.assertEqual(package.format_gsettings_sources([]), "[]")
        pairs = [("xkb", "fr"), ("xkb", "ergopti")]
        self.assertEqual(
            package.format_gsettings_sources(pairs), "[('xkb', 'fr'), ('xkb', 'ergopti')]"
        )

    def test_merge(self):
        a, b, c = ("xkb", "a"), ("xkb", "b"), ("xkb", "c")
        for current, wanted, primary, expected in (
            ([a, b], [c, c], False, ([a, b, c], True)),
            ([a, b], [b, c], False, ([a, b, c], True)),
            ([a, b], [b, a], False, ([a, b], False)),
            ([a, b], [], False, ([a, b], False)),
            ([a, b, c], [b, b], True, ([b, a, c], True)),
            ([a, b], [a], True, ([a, b], False)),
        ):
            with self.subTest(current=current, wanted=wanted, primary=primary):
                before = list(current)
                self.assertEqual(
                    package.merge_gsettings_source(current, wanted, make_primary=primary), expected
                )
                self.assertEqual(current, before, "the caller's list stays as read")
        self.assertEqual(package.merge_gsettings_source([a], [b]), ([a, b], True))


class LayoutSpecContractTests(unittest.TestCase):
    def test_spellings(self):
        self.assertEqual(ERGOPTI.gnome_id, "ergopti")
        self.assertEqual(LEGACY.gnome_id, "fr+Ergopti_v2_2_1")
        self.assertEqual(ERGOPTI.rmlvo_variant, "")
        self.assertEqual(LEGACY.rmlvo_variant, "Ergopti_v2_2_1")
        self.assertEqual(LayoutSpec.parse("fr+"), FRENCH)

    def test_identifier_alphabet_and_length(self):
        for accepted in ("a", "x" * 80, "Az09._-"):
            self.assertEqual(package.validate_component_identifier(accepted), accepted)
        for refused in (None, "", "x" * 81, "a/b", "a+b", "é", "a\n"):
            with self.subTest(identifier=refused), self.assertRaises(ValueError):
                package.validate_component_identifier(refused)
        with self.assertRaises(ValueError):
            LayoutSpec.parse(None)

    def test_ergopti_ownership(self):
        for identifier, owned in (
            ("ergopti", True),
            ("fr+Ergopti_v2_2_1", True),
            ("fr", False),
            ("", False),
            (None, False),
        ):
            self.assertIs(package.is_ergopti_source(identifier), owned)
        self.assertIs(package.is_ergopti_spec(LEGACY), True)
        self.assertIs(package.is_ergopti_spec(ERGOPTI), True)
        self.assertIs(package.is_ergopti_spec(FRENCH), False)


class LocalectlTests(unittest.TestCase):
    def test_reads_the_x11_pair(self):
        status = (
            "System Locale: LANG=fr_FR.UTF-8\n"
            "    VC Keymap: us\n"
            "   X11 Layout: fr\n"
            "    X11 Model: pc105\n"
            "  X11 Variant: Ergopti_v2_2_1\n"
            "  X11 Options: caps:escape\n"
        )
        self.assertEqual(package.parse_localectl_x11(status), LEGACY)
        self.assertEqual(package.parse_localectl_x11("X11 Layout: us"), LayoutSpec("us"))

    def test_nothing_usable(self):
        for text in (
            None,
            "",
            "VC Keymap: fr",
            "X11 Variant: bepo",
            "X11 Layout: us,fr",
            "X11 Layout: fr\nX11 Variant: a,b",
        ):
            with self.subTest(text=text):
                self.assertIsNone(package.parse_localectl_x11(text))

    def test_only_another_ergopti_install_is_stale(self):
        plus = LayoutSpec("ergopti", "ergopti_plus")
        for layout, variant, installed, stale in (
            ("fr", "Ergopti_v2_2_1", ERGOPTI, True),
            ("Ergopti_old", "", ERGOPTI, True),
            ("ergopti", "", ERGOPTI, False),
            ("ergopti", "ergopti_plus", plus, False),
            ("ergopti", "ergopti", plus, True),
            ("ergopti_plus", "ergopti", LayoutSpec("ergopti", "ergopti"), True),
            ("fr", "bepo", ERGOPTI, False),
            ("us", "", ERGOPTI, False),
            # The package also publishes its variants under fr.
            ("fr", "ergopti_plus", plus, False),
            ("fr", "ergopti", plus, True),
            ("us", "ergopti_plus", plus, True),
            ("fr", "ergopti_plus", LayoutSpec("other", "ergopti_plus"), True),
            ("fr", "ergopti_9", LayoutSpec("ergopti", "ergopti_9"), True),
        ):
            with self.subTest(layout=layout, variant=variant, installed=installed):
                text = "X11 Layout: %s\nX11 Variant: %s\n" % (layout, variant)
                expected = LayoutSpec(layout, variant) if stale else None
                self.assertEqual(package.stale_x11_keymap(text, installed), expected)
        self.assertIsNone(package.stale_x11_keymap("", ERGOPTI))


class KdeListTests(unittest.TestCase):
    def test_layout_list(self):
        self.assertEqual(package.parse_kde_layout_list(None), [])
        self.assertEqual(package.parse_kde_layout_list(" fr, ,us ,"), ["fr", "us"])
        self.assertEqual(
            package.merge_kde_layout_list(["fr"], ["fr", "us", "us"]), (["fr", "us"], True)
        )
        self.assertEqual(
            package.merge_kde_layout_list(["fr", "us"], ["fr", "de"]), (["fr", "us", "de"], True)
        )
        self.assertEqual(package.merge_kde_layout_list(["fr"], ["fr"]), (["fr"], False))

    def test_the_merge_leaves_the_callers_list_alone(self):
        current = ["fr"]
        package.merge_kde_layout_list(current, ["us"])
        self.assertEqual(current, ["fr"])

    def test_aligned_lists(self):
        for layouts, variants, expected in (
            (None, None, []),
            ("fr,us", None, [FRENCH, LayoutSpec("us")]),
            ("fr , us", " bepo ,", [LayoutSpec("fr", "bepo"), LayoutSpec("us")]),
            # A dropped empty layout keeps the later variants aligned.
            (",fr,us", "x,bepo", [LayoutSpec("fr", "bepo"), LayoutSpec("us")]),
        ):
            with self.subTest(layouts=layouts, variants=variants):
                self.assertEqual(package.parse_kde_layouts(layouts, variants), expected)
        self.assertEqual(
            package.format_kde_layouts([LEGACY, LayoutSpec("us")]), ("fr,us", "Ergopti_v2_2_1,")
        )

    def test_spec_lists(self):
        us = LayoutSpec("us")
        self.assertEqual(
            package.merge_layout_specs([us, FRENCH], [FRENCH, FRENCH]), ([FRENCH, us], True)
        )
        self.assertEqual(package.merge_layout_specs([FRENCH, us], [FRENCH]), ([FRENCH, us], False))
        owned = package.is_ergopti_spec
        self.assertEqual(
            package.remove_layout_specs([us, LEGACY, FRENCH], owned), ([us, FRENCH], True)
        )
        self.assertEqual(package.remove_layout_specs([us, FRENCH], owned), ([us, FRENCH], False))


# ==============================
# ===== 3/ Generated files =====
# ==============================


class SymbolsTextTests(unittest.TestCase):
    def test_only_the_first_section_becomes_the_default(self):
        content = (
            "partial alphanumeric_keys\n"
            'xkb_symbols "one" { };\n'
            "partial alphanumeric_keys\n"
            'xkb_symbols "two" { };\n'
        )
        self.assertEqual(
            package.patch_symbols_default(content),
            "default partial alphanumeric_keys\n"
            'xkb_symbols "default" { };\n'
            "partial alphanumeric_keys\n"
            'xkb_symbols "two" { };\n',
        )

    def test_a_section_without_marker_gains_one(self):
        self.assertEqual(
            package.patch_symbols_default('xkb_symbols "one" { };\n'),
            'default partial alphanumeric_keys\nxkb_symbols "default" { };\n',
        )

    def test_the_alias_section(self):
        content = 'xkb_symbols "default" { };'
        expected_alias = (
            "partial alphanumeric_keys\n"
            'xkb_symbols "ergopti_plus" {\n'
            '    include "ergopti(default)"\n'
            "};\n"
        )
        once = package.add_variant_alias(content, "ergopti_plus")
        self.assertEqual(once, content + "\n\n" + expected_alias)
        self.assertEqual(
            package.add_variant_alias(content + "\n", "ergopti_plus"),
            once,
            "a final line break is not doubled",
        )
        self.assertEqual(package.add_variant_alias(once, "ergopti_plus"), once)

    def test_alias_refusals(self):
        with self.assertRaises(ValueError):
            package.add_variant_alias('xkb_symbols "other" { };', "ergopti")
        content = 'xkb_symbols "default" { };\n'
        for variant, layout in (("a b", "ergopti"), ("ergopti", "a b")):
            with self.assertRaises(ValueError):
                package.add_variant_alias(content, variant, layout)
            with self.assertRaises(ValueError):
                package.build_variant_symbols(variant, layout)

    def test_the_french_section_keeps_the_system_default_first(self):
        self.assertEqual(
            package.build_french_variant_symbols("ergopti", "layout"),
            "default partial alphanumeric_keys\n"
            'xkb_symbols "ergopti_system_default" {\n'
            '    include "%S/fr"\n'
            "};\n"
            "\n"
            "partial alphanumeric_keys\n"
            'xkb_symbols "ergopti" {\n'
            '    include "layout(default)"\n'
            "};\n",
        )


class RulesAndRegistryTextTests(unittest.TestCase):
    def test_the_exact_registry_of_a_plain_layout(self):
        self.assertEqual(
            package.build_registry_xml("ergopti", "Français", []),
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            '<!DOCTYPE xkbConfigRegistry SYSTEM "xkb.dtd">\n'
            '<xkbConfigRegistry version="1.1">\n'
            "  <layoutList>\n"
            "    <layout>\n"
            "      <configItem>\n"
            "        <name>ergopti</name>\n"
            "        <shortDescription>Ergo</shortDescription>\n"
            "        <description>Français</description>\n"
            "        <languageList><iso639Id>fra</iso639Id></languageList>\n"
            "      </configItem>\n"
            "    </layout>\n"
            "  </layoutList>\n"
            "</xkbConfigRegistry>\n",
        )

    def test_the_rules_fragment(self):
        layout_rules = "! layout\t=\ttypes\n  ergopti\t=\t+ergopti\n" + "".join(
            "! layout[%d]\t=\ttypes\n  ergopti\t=\t+ergopti\n" % group for group in (1, 2, 3, 4)
        )
        self.assertEqual(package.build_evdev_post("ergopti"), layout_rules)
        variant_rules = "! layout variant\t=\ttypes\n  fr ergopti_plus\t=\t+ergopti\n" + "".join(
            "! layout[%d] variant[%d]\t=\ttypes\n  fr ergopti_plus\t=\t+ergopti\n" % (group, group)
            for group in (1, 2, 3, 4)
        )
        self.assertEqual(
            package.build_evdev_post("ergopti", "ergopti_plus"), layout_rules + variant_rules
        )
        for arguments in (("a b",), ("ergopti", "a b")):
            with self.assertRaises(ValueError):
                package.build_evdev_post(*arguments)

    @staticmethod
    def described(layout):
        """(name, description, short, languages, [(variant, description)]) of one layout."""
        config = layout.find("configItem")
        return (
            config.findtext("name"),
            config.findtext("description"),
            config.findtext("shortDescription"),
            [node.text for node in config.findall("languageList/iso639Id")],
            [
                (node.findtext("name"), node.findtext("description"))
                for node in layout.findall("variantList/variant/configItem")
            ],
        )

    def registry(self, *arguments):
        text = package.build_registry_xml(*arguments)
        self.assertTrue(
            text.startswith(
                '<?xml version="1.0" encoding="UTF-8"?>\n'
                '<!DOCTYPE xkbConfigRegistry SYSTEM "xkb.dtd">\n'
            )
        )
        self.assertTrue(text.endswith("</xkbConfigRegistry>\n"))
        root = ET.fromstring(text.encode("utf-8"))
        self.assertEqual((root.tag, root.attrib), ("xkbConfigRegistry", {"version": "1.1"}))
        # Every element stands on its own line: pickers' text parsers read lines.
        self.assertNotRegex(text, r"</variant> *<|</layout> *<|</variantList> *<")
        return [self.described(layout) for layout in root.findall("layoutList/layout")]

    def test_the_registry_entry(self):
        variants = [("one", "First"), ("two", "Second")]
        own = ("ergopti", "Français", "Ergo", ["fra"], variants)
        self.assertEqual(self.registry("ergopti", "Français", variants), [own])
        self.assertEqual(
            self.registry("ergopti", "Français", variants, "fr"),
            [own, ("fr", None, None, [], variants)],
            "the parent keeps the system's own description",
        )
        # A parent without any variant to add would be an empty duplicate.
        alone = ("ergopti", "Français", "Ergo", ["fra"], [])
        self.assertEqual(self.registry("ergopti", "Français", []), [alone])
        self.assertEqual(self.registry("ergopti", "Français", [], "fr"), [alone])
        self.assertNotIn("variantList", package.build_registry_xml("ergopti", "x", []))

    def test_registry_identifiers_are_validated(self):
        for arguments in (
            ("a b", "x", []),
            ("ergopti", "x", [("a b", "y")]),
            ("ergopti", "x", [("ok", "y")], "a b"),
        ):
            with self.assertRaises(ValueError):
                package.build_registry_xml(*arguments)


class RefusalTextTests(unittest.TestCase):
    """An installer that stops prints this text: it names what is wrong."""

    def test_each_refusal_names_its_cause(self):
        types = 'type "A" { };'
        for reason, action, arguments in (
            ("no xkb_symbols section", package.patch_symbols_default, ("",)),
            ("no default section to alias", package.add_variant_alias, ("", "a")),
            ("identifier: 'a b'", package.validate_component_identifier, ("a b",)),
            ("source types file defines no type", package.insert_type_sections, ("", "")),
            ("destination types file has no", package.insert_type_sections, ("", types)),
        ):
            with self.subTest(reason), self.assertRaisesRegex(ValueError, reason):
                action(*arguments)


class LayoutValidationTests(unittest.TestCase):
    SYMBOLS = 'key <A> { type[Group1] = "ONE", [a] };\nkey <B> { type= "TWO" };\n'

    def test_the_problems_reported(self):
        defined = 'type "ONE" { };\n   type "TWO" { };\n'
        self.assertEqual(package.validate_layout_files(self.SYMBOLS, defined), [])
        self.assertEqual(
            package.validate_layout_files(self.SYMBOLS, 'type "TWO" { };'),
            ["symbols reference undefined key type 'ONE'"],
        )
        self.assertEqual(
            package.validate_layout_files(self.SYMBOLS, " \n"),
            [
                "types file is empty",
                "symbols reference undefined key type 'ONE'",
                "symbols reference undefined key type 'TWO'",
                "types file defines no key type at all",
            ],
        )
        self.assertEqual(
            package.validate_layout_files(" \n", 'type "ONE" { };'), ["symbols file is empty"]
        )
        self.assertEqual(package.validate_layout_files("key <A> { [a] };", "xkb_types { };"), [])

    def test_basenames(self):
        self.assertIsNone(package.variant_for_filename("ERGOPTI_V2_PLUS_PLUS.xkb"))
        self.assertEqual(package.variant_for_filename("ERGOPTI_V2_PLUS.xkb"), "ergopti_plus")
        for variant, plain, ansi in (
            ("ergopti", "Ergopti_v2", "Ergopti_v2_ansi"),
            ("ergopti_plus", "Ergopti_v2_plus", "Ergopti_v2_plus_ansi"),
        ):
            self.assertEqual(package.base_name_for_variant("v2", variant), plain)
            self.assertEqual(package.ansi_base_name_for_variant("v2", variant), ansi)


# ===================================
# ===== 4/ Compiled keymap text =====
# ===================================

XKBCOMMON_KEYMAP = """xkb_types {
    type "SEVEN" {
        modifiers= Shift+LevelThree;
        map[Shift]= 2;
        map[LevelThree]= 13;
        preserve[Shift]= Shift;
        preserve[LevelThree]= Lock;
    };
    type "PLAIN" {
        map[Shift]= 4;
    };
};
xkb_symbols {
    key <AD01> {
        type= "PLAIN",
        type[2]= "SEVEN",
        symbols[1]= [ a, A ],
        symbols[2]= [ egrave, Egrave,, z ]
    };
    key <AD02> { [ b ] };
};
"""
XKBCOMP_KEYMAP = """type "SEVEN" {
    map[ Shift ] = Level3;
    preserve[ Shift ] = ShiftLock;
};
key <AD01> {
    type[ Group1 ]= "SEVEN",
    symbols[ Group1 ]= [ a, A ]
};
"""


class KeymapInspectionContractTests(unittest.TestCase):
    def test_type_definitions(self):
        self.assertIs(package.keymap_defines_type(XKBCOMMON_KEYMAP, "SEVEN"), True)
        self.assertIs(package.keymap_defines_type(XKBCOMMON_KEYMAP, "SEVE."), False)
        self.assertIs(package.keymap_defines_type('type= "SEVEN"', "SEVEN"), False)
        self.assertEqual(
            package.keymap_type_block(XKBCOMMON_KEYMAP, "PLAIN").strip(), "map[Shift]= 4;"
        )
        self.assertIsNone(package.keymap_type_block(XKBCOMMON_KEYMAP, "PLAI."))

    def test_key_types_per_group(self):
        for keymap, key, group, expected in (
            (XKBCOMMON_KEYMAP, "<AD01>", 2, "SEVEN"),
            (XKBCOMMON_KEYMAP, "AD01", 1, "PLAIN"),
            (XKBCOMMON_KEYMAP, " AD01 ", 3, "PLAIN"),
            (XKBCOMMON_KEYMAP, "AD02", 1, None),
            (XKBCOMMON_KEYMAP, "AD99", 1, None),
            (XKBCOMP_KEYMAP, "AD01", 1, "SEVEN"),
            (XKBCOMP_KEYMAP, "AD01", 2, None),
        ):
            with self.subTest(key=key, group=group):
                self.assertEqual(package.keymap_key_type(keymap, key, group), expected)
        self.assertEqual(package.keymap_key_type(XKBCOMP_KEYMAP, "AD01"), "SEVEN")

    def test_key_blocks(self):
        self.assertEqual(package.keymap_key_block(XKBCOMMON_KEYMAP, "AD02"), " [ b ] ")
        self.assertIsNone(package.keymap_key_block(XKBCOMMON_KEYMAP, "AD0."))

    def test_key_symbols(self):
        symbols = package.keymap_key_symbols
        self.assertEqual(symbols(XKBCOMMON_KEYMAP, "AD01"), ["a", "A"])
        self.assertEqual(symbols(XKBCOMMON_KEYMAP, "AD01", 2), ["egrave", "Egrave", "z"])
        self.assertEqual(symbols(XKBCOMMON_KEYMAP, "AD01", 3), [])
        self.assertEqual(symbols(XKBCOMMON_KEYMAP, "AD99"), [])
        self.assertEqual(symbols(XKBCOMP_KEYMAP, "AD01"), ["a", "A"])

    def test_a_statement_is_never_taken_for_another(self):
        """Both compilers print actions beside symbols, and modifier pairs."""
        keymap = (
            'type "FOUR_SEVEN" { map[Shift]= 9; };\n'
            'type "SEVEN" {\n'
            " map[Lock+Shift]= 8;\n map[Shift]= 2;\n preserve[Lock+Shift]= Shift;\n};\n"
            "alias <AD01> { wrong };\n"
            "key <AD01> { actions[1]= [ NoAction() ], symbols[1]= [ a ] };\n"
        )
        self.assertEqual(package.keymap_key_symbols(keymap, "AD01"), ["a"])
        self.assertEqual(package.keymap_type_level(keymap, "SEVEN", "Shift"), 2)
        self.assertIs(package.keymap_type_preserves(keymap, "SEVEN", "Shift"), False)
        for longer in ('type "FOUR_SEVEN" {', 'type "SEVEN_FOUR" {', 'type "SEVEN";'):
            self.assertIs(package.keymap_defines_type(longer, "SEVEN"), False)

    def test_levels_and_preserved_modifiers(self):
        level, preserves = package.keymap_type_level, package.keymap_type_preserves
        self.assertEqual(level(XKBCOMMON_KEYMAP, "SEVEN", "Shift"), 2)
        self.assertEqual(level(XKBCOMMON_KEYMAP, "SEVEN", "LevelThree"), 13)
        self.assertEqual(level(XKBCOMP_KEYMAP, "SEVEN", "Shift"), 3)
        self.assertIsNone(level(XKBCOMMON_KEYMAP, "SEVEN", "Lock"))
        self.assertIsNone(level(XKBCOMMON_KEYMAP, "NONE", "Shift"))
        self.assertIsNone(level(XKBCOMMON_KEYMAP, "SEVEN", "Shif."))
        self.assertIs(preserves(XKBCOMMON_KEYMAP, "SEVEN", "Shift"), True)
        self.assertIs(preserves(XKBCOMMON_KEYMAP, "SEVEN", "LevelThree"), False)
        self.assertIs(preserves(XKBCOMMON_KEYMAP, "PLAIN", "Shift"), False)
        self.assertIs(preserves(XKBCOMMON_KEYMAP, "NONE", "Shift"), False)
        self.assertIs(preserves(XKBCOMMON_KEYMAP, "SEVEN", "Shif."), False)
        self.assertIs(preserves(XKBCOMP_KEYMAP, "SEVEN", "Shift"), False, "a longer name")

    def test_versions(self):
        for text, expected in (
            ("xkbcli 1.13.2", (1, 13, 2)),
            ("2.45", (2, 45, 0)),
            ("version 7", None),
            (None, None),
        ):
            self.assertEqual(package.parse_version(text), expected)
        self.assertEqual(package.format_version((1, 13, 0)), "1.13.0")


# ========================================
# ===== 5/ Earlier installations =====
# ========================================


class TypeInsertionTests(unittest.TestCase):
    def test_the_exact_text_of_an_insertion_then_a_replacement(self):
        source = 'type "A" {\n  one;\n\n};\ntype "B" {\n  two;\n};'
        inserted = package.insert_type_sections(
            'xkb_types "x" {\n};\nxkb_types "y" {\n\n};', source
        )
        self.assertEqual(
            inserted,
            (
                'xkb_types "x" {\n};\nxkb_types "y" {\n\n'
                '    type "A" {\n      one;\n\n    };\n\n'
                '    type "B" {\n      two;\n    };\n};\n',
                ["A", "B"],
            ),
        )
        # A backslash in a replacement is text, not a group reference; of two
        # existing definitions only the first is replaced.
        destination = 'xkb_types {\ntype "A" { old; };\ntype "A" { old; };\n};\n'
        self.assertEqual(
            package.insert_type_sections(destination, 'type "A" { \\1 };'),
            ('xkb_types {\ntype "A" { \\1 };\ntype "A" { old; };\n};\n', ["A"]),
        )

    def test_a_section_closed_at_the_very_start_is_still_a_section(self):
        self.assertEqual(
            package.insert_type_sections("};", 'type "A" { };')[0], '\n\n    type "A" { };\n};\n'
        )


class RuleCleanupTests(unittest.TestCase):
    def test_what_is_removed_and_kept(self):
        for name, rules, expected in (
            ("comment", "// ergopti\n  Ergopti = +x\n  a = b\n", ("// ergopti\n  a = b\n", 1)),
            ("everything", "  ergopti = +ergopti\n", ("", 1)),
            ("no final break", "  a = b\n  ergopti = x", ("  a = b\n", 1)),
            (
                "emptied section holding only a comment",
                "! layout = types\n // old\n\n  ergopti = x\n! model = types\n  * = c\n",
                ("! model = types\n  * = c\n", 2),
            ),
            (
                "an emptied section right before another",
                "! layout = types\n  ergopti = x\n! model = types\n  * = c\n",
                ("! model = types\n  * = c\n", 2),
            ),
            (
                "an emptied section one blank line before another",
                "! layout = types\n  ergopti = x\n\n! model = types\n  * = c\n",
                ("! model = types\n  * = c\n", 2),
            ),
            (
                "an emptied section of another kind",
                "! layout = symbols\n  ergopti = x\n! model = types\n  * = c\n",
                ("! layout = symbols\n! model = types\n  * = c\n", 1),
            ),
            (
                "an entry naming types is no header",
                "  types = a\n\n  ergopti = x\n",
                ("  types = a\n", 1),
            ),
            (
                "a header without assignment",
                "! types\n  ergopti = x\n  a = b\n! types\n",
                ("! types\n  a = b\n! types\n", 1),
            ),
            (
                "a header without assignment and without entry",
                "! types\n  ergopti = x\n",
                ("! types\n", 1),
            ),
            (
                "emptied section at the end",
                "! model = types\n  * = c\n\n\n! layout = types\n  ergopti = x\n",
                ("! model = types\n  * = c\n", 2),
            ),
        ):
            with self.subTest(name):
                self.assertEqual(package.strip_ergopti_rule_lines(rules), expected)


class GenerationTwoTests(SandboxedTestCase):
    def test_links_and_files_of_the_old_installer(self):
        target = self.write("xkeyboard-config.d/other/file", "x")
        plain = self.write("tree/symbols/Ergopti_v2", "x")
        self.write("tree/symbols/fr", "x")
        named_otherwise = self.root / "tree/symbols/other"
        named_otherwise.symlink_to(target)
        (self.root / "tree/symbols/ergopti_folder").mkdir()
        (self.root / "tree/types").mkdir()
        link = self.root / "tree/types/ergopti_link"
        link.symlink_to(target)
        dangling = self.root / "tree/types/ergopti_dangling"
        dangling.symlink_to(self.root / "ergopti_gone")
        foreign = self.root / "tree/types/ergopti_foreign"
        foreign.symlink_to(self.root / "tree/symbols/fr")
        (self.root / "tree/geometry").mkdir()
        self.write("tree/geometry/ergopti", "x")
        tree = self.root / "tree"
        stale = {plain, link, dangling}
        self.assertEqual(set(package.find_stale_bridge_links(tree)), stale)
        self.assertEqual(package.remove_generation_two_links(tree), 3)
        self.assertEqual(package.find_stale_bridge_links(tree), [])
        self.assertTrue(foreign.is_symlink())
        self.assertTrue(named_otherwise.is_symlink())
        self.assertTrue(target.exists(), "only the link goes, never what it names")
        self.assertEqual(package.remove_generation_two_links(tree), 0)

    def test_a_tree_without_symbols_still_cleans_its_types(self):
        types = self.write("types/ergopti", "x")
        self.assertEqual(package.find_stale_bridge_links(self.root), [types])
        self.assertEqual(package.find_stale_bridge_links(self.root / "missing"), [])

    def test_an_unreadable_link_or_a_refused_removal_is_skipped(self):
        self.write("symbols/ergopti_a", "x")
        self.write("symbols/ergopti_b", "x")
        with mock.patch.object(Path, "resolve", side_effect=OSError("loop")):
            self.assertEqual(package.find_stale_bridge_links(self.root), [])
        real = Path.unlink

        def refuse_first(path, *arguments):
            if path.name == "ergopti_a":
                raise OSError("read-only")
            real(path, *arguments)

        with mock.patch.object(Path, "unlink", refuse_first):
            self.assertEqual(package.remove_generation_two_links(self.root), 1)
        self.assertEqual([path.name for path in (self.root / "symbols").iterdir()], ["ergopti_a"])

    def test_the_rules_file_patch(self):
        self.assertEqual(package.strip_legacy_evdev_patch(self.root), 0)
        rules = self.write("rules/evdev", "  a = é\n  ergopti = x\n")
        for method in ("read_text", "write_text"):
            with mock.patch.object(Path, method, side_effect=OSError("denied")):
                self.assertEqual(package.strip_legacy_evdev_patch(self.root), 0)
        self.assertEqual(package.strip_legacy_evdev_patch(self.root), 1)
        self.assertEqual(rules.read_text(encoding="utf-8"), "  a = é\n")
        with mock.patch.object(Path, "write_text", side_effect=AssertionError("no rewrite")):
            self.assertEqual(package.strip_legacy_evdev_patch(self.root), 0)


class LegacyRetirementTests(SandboxedTestCase):
    def test_the_oldest_snapshot(self):
        target = self.write("symbols/fr", "x")
        self.assertIsNone(package.pristine_backup(target))
        self.write("symbols/fr.bak", "x")
        self.assertIsNone(package.pristine_backup(target))
        self.write("symbols/fr.10", "x")
        two = self.write("symbols/fr.2", "x")
        self.assertEqual(package.pristine_backup(target), two)

    def test_every_edited_file_returns_to_its_snapshot(self):
        for parts in package.LEGACY_TOUCHED_FILES:
            name = "/".join(parts)
            self.write(name, "Ergopti section\n")
            self.write(name + ".1", "pristine é\n")
            self.write(name + ".2", "Ergopti older\n")
            self.write(name + ".bak", "the user's own\n")
        self.assertEqual(
            package.retire_legacy_installation(self.root),
            ["symbols/fr", "types/extra", "rules/evdev.lst", "rules/evdev.xml"],
        )
        for parts in package.LEGACY_TOUCHED_FILES:
            target = self.root.joinpath(*parts)
            self.assertEqual(target.read_text(encoding="utf-8"), "pristine é\n")
            self.assertEqual(
                sorted(
                    path.name
                    for path in target.parent.glob(target.name + ".*")
                    if path.name[len(target.name) + 1 :] in ("1", "2", "bak")
                ),
                [target.name + ".bak"],
            )

    def test_files_without_snapshot_or_without_ergopti_are_not_rewritten(self):
        edited = self.write("symbols/fr", "Ergopti, no snapshot\n")
        clean = self.write("types/extra", "distribution\n")
        snapshot = self.write("types/extra.1", "older distribution\n")
        self.assertEqual(package.retire_legacy_installation(self.root), [])
        self.assertEqual(edited.read_text(encoding="utf-8"), "Ergopti, no snapshot\n")
        self.assertEqual(clean.read_text(encoding="utf-8"), "distribution\n")
        self.assertFalse(snapshot.exists(), "a stale snapshot would claim an installation")

    def test_a_file_that_is_not_utf8_is_still_restored(self):
        target = self.write("symbols/fr", "")
        target.write_bytes(b"// \xe9 Ergopti\n")
        (self.root / "symbols/fr.1").write_bytes(b"// \xe9 pristine\n")
        self.assertEqual(package.retire_legacy_installation(self.root), ["symbols/fr"])
        self.assertEqual(target.read_text(encoding="utf-8"), "// \ufffd pristine\n")

    def test_a_refused_file_does_not_stop_the_others(self):
        for name in ("symbols/fr", "types/extra"):
            self.write(name, "Ergopti\n")
            self.write(name + ".1", "pristine\n")
        for method in ("read_text", "write_text"):
            real = getattr(Path, method)

            def refuse(path, *arguments, **options):
                if path == self.root / "symbols" / "fr":
                    raise OSError("denied")
                return real(path, *arguments, **options)

            with self.subTest(method), mock.patch.object(Path, method, refuse):
                self.write("types/extra.1", "pristine\n") if method == "read_text" else None
                retired = package.retire_legacy_installation(self.root)
            self.assertEqual(retired, ["types/extra"] if method == "read_text" else [])
            self.assertTrue((self.root / "symbols/fr.1").exists(), "the snapshot is still needed")

    def test_a_snapshot_that_cannot_be_deleted_is_left(self):
        self.write("symbols/fr", "Ergopti\n")
        self.write("symbols/fr.1", "pristine\n")
        with mock.patch.object(Path, "unlink", side_effect=OSError("denied")):
            self.assertEqual(package.retire_legacy_installation(self.root), ["symbols/fr"])


# ==========================
# ===== 6/ XCompose =====
# ==========================

MARKER = "# Ergopti managed XCompose"
END = "# End of Ergopti managed XCompose"


class XComposeBlockTests(unittest.TestCase):
    def test_include_lines_are_escaped(self):
        self.assertEqual(
            package.compose_include_line(Path('/a "b"\\c')), 'include "/a \\"b\\"\\\\c"'
        )

    def test_only_one_character_outputs_are_repeated(self):
        kept = ['<a> : "é"', '<b> : "\\""', '<c>:"\\\\" # note', '<d> : \t"x" "y z"']
        dropped = ['<a> : "ab"', '<b> : ""', "# comment", 'include "x"', '<c> : "\\\\a"']
        self.assertEqual(package.single_character_rules("\n".join(kept + dropped)), kept)

    def test_the_block_is_added_then_removed_whole(self):
        self.assertEqual(package.inline_xcompose_block(MARKER, []), [])
        block = package.inline_xcompose_block(
            MARKER, [(Path("/one"), '<a> : "x"\n<b> : "xy"'), (Path("/two"), '<c> : "y"')]
        )
        self.assertEqual(
            block,
            [
                MARKER,
                'include "%L"',
                'include "/one"',
                '<a> : "x"',
                'include "/two"',
                '<c> : "y"',
                END,
            ],
        )
        user = ['include "/user/before"', "", 'include "/user/after"']
        content = "\n".join(user[:1] + block + user[1:])
        self.assertEqual(package.strip_xcompose_block(content, MARKER), (user, True))
        self.assertEqual(package.strip_xcompose_block("\n".join(user), MARKER), (user, False))

    def test_an_older_block_without_end_marker(self):
        content = "\n".join(
            ["  " + MARKER + " ", ' include "%L"', 'include "/one"', "<u> : x", 'include "/user"']
        )
        self.assertEqual(
            package.strip_xcompose_block(content, MARKER), (["<u> : x", 'include "/user"'], True)
        )
        for after, kept in (
            ('include "/one"', []),
            ("<u> : x", ["<u> : x"]),
            ('include "/one"\n<u> : x\n<v> : y', ["<u> : x", "<v> : y"]),
        ):
            self.assertEqual(
                package.strip_xcompose_block(MARKER + "\n" + after, MARKER), (kept, True)
            )

    def test_blocks_are_closed_by_the_nearest_end_marker_after_them(self):
        content = "\n".join(["a", END, MARKER, " " + END, "b", MARKER, "c", END, "d"])
        self.assertEqual(
            package.strip_xcompose_block(content, MARKER), (["a", END, "b", "d"], True)
        )


# ==============================
# ===== 7/ Input method =====
# ==============================


class InputMethodContractTests(SandboxedTestCase):
    def test_the_published_files(self):
        self.assertEqual(str(package.IM_ENVIRONMENT_FILE), "environment.d/90-ergopti-ibus.conf")
        self.assertEqual(str(package.IM_AUTOSTART_FILE), "autostart/ergopti-ibus.desktop")
        marker = "# Ergopti: IBus for Compose, written while no input method was active"
        self.assertEqual(package.IM_ENVIRONMENT_TEXT, marker + "\nGTK_IM_MODULE=ibus\n")
        self.assertEqual(
            package.IM_AUTOSTART_TEXT.splitlines(),
            [
                "[Desktop Entry]",
                marker,
                "Type=Application",
                "Name=IBus (Ergopti Compose)",
                "NoDisplay=true",
                "Exec=sh -c 'gsettings set org.freedesktop.ibus.general "
                "use-system-keyboard-layout true; exec ibus-daemon --daemonize'",
            ],
        )

    def test_detection(self):
        detect = package.session_input_method
        for environ, running, expected in (
            ({"GTK_IM_MODULE": " IBus "}, (), "ibus"),
            ({"XMODIFIERS": "@im=ibus"}, (), "ibus"),
            ({"XMODIFIERS": " @IM=Fcitx "}, (), "fcitx"),
            ({"XMODIFIERS": "fcitx"}, (), None),
            ({"XMODIFIERS": "@im=none"}, (), None),
            ({"GTK_IM_MODULE": "none"}, (), None),
            ({"GTK_IM_MODULE": "simple"}, (), None),
            ({"GTK_IM_MODULE": "ibus", "XMODIFIERS": "@im=custom"}, (), "custom"),
            ({"XDG_CURRENT_DESKTOP": "KDE"}, ("plasmashell",), None),
            ({"XDG_CURRENT_DESKTOP": "gnome-flashback"}, (), None),
        ):
            with self.subTest(environ=environ):
                self.assertEqual(detect(environ, set(running)), expected)
        for name in ("fcitx5", "fcitx", "uim-xim", "kime", "nimf", "scim", "hime", "gcin"):
            self.assertEqual(detect({}, {"bash", name}), name)

    def test_process_names_survive_a_vanished_process(self):
        self.write("proc/12/comm", "kime\n")
        (self.root / "proc/13").mkdir()
        self.write("proc/14/comm", "bash\n")
        self.write("proc/version/comm", "not a process\n")
        self.assertEqual(package.running_process_names(self.root / "proc"), {"kime", "bash"})
        self.assertEqual(package.running_process_names(self.root / "missing"), set())

    def test_the_default_process_table_is_the_systems(self):
        with mock.patch.object(Path, "is_dir", autospec=True, return_value=False) as asked:
            package.running_process_names()
        asked.assert_called_once_with(Path("/proc"))

    def publish(self, running=(), ibus="/usr/bin/ibus-daemon", environ=None):
        return package.publish_compose_input_method(
            self.root, True, environ or {}, set(running), ibus, self.record
        )

    def record(self, path, text):
        self.write(path.relative_to(self.root), text)

    def test_both_files_carry_their_own_text(self):
        self.assertEqual(self.publish(), "ibus_enabled")
        environment = self.root / package.IM_ENVIRONMENT_FILE
        autostart = self.root / package.IM_AUTOSTART_FILE
        self.assertEqual(environment.read_text(encoding="utf-8"), package.IM_ENVIRONMENT_TEXT)
        self.assertEqual(autostart.read_text(encoding="utf-8"), package.IM_AUTOSTART_TEXT)
        with mock.patch.object(self, "record", side_effect=AssertionError("already published")):
            self.assertEqual(self.publish(), "ibus_enabled")
        # Half a setting under a session that already runs IBus is left as it is.
        autostart.unlink()
        self.assertEqual(self.publish(environ={"GTK_IM_MODULE": "ibus"}), "ibus_active")
        self.assertTrue(environment.exists())
        self.assertEqual(self.publish(ibus=None), "no_ibus")
        self.assertFalse(environment.exists(), "nothing could start the method it names")

    def test_another_method_withdraws_the_setting(self):
        self.publish()
        self.assertEqual(self.publish(running=["fcitx5"]), "other_active")
        self.assertFalse((self.root / package.IM_ENVIRONMENT_FILE).exists())
        self.assertFalse((self.root / package.IM_AUTOSTART_FILE).exists())

    def test_an_unreadable_file_is_not_ours(self):
        self.write(package.IM_ENVIRONMENT_FILE, package.IM_ENVIRONMENT_TEXT)
        with mock.patch.object(Path, "read_text", side_effect=OSError("denied")):
            with self.assertRaisesRegex(OSError, "90-ergopti-ibus.conf"):
                self.publish()
        self.assertFalse((self.root / package.IM_AUTOSTART_FILE).exists())

    def test_the_states_have_the_names_callers_match(self):
        self.assertEqual(
            (
                package.IM_STATE_NONE,
                package.IM_STATE_IBUS_ACTIVE,
                package.IM_STATE_IBUS_ENABLED,
                package.IM_STATE_OTHER_ACTIVE,
                package.IM_STATE_NO_IBUS,
            ),
            ("none", "ibus_active", "ibus_enabled", "other_active", "no_ibus"),
        )


if __name__ == "__main__":
    unittest.main()
