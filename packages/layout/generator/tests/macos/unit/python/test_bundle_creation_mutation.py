"""Behaviour of the macOS keyboard layout bundle writer."""

import plistlib
import tempfile
import unittest
import zipfile
from pathlib import Path

from generator_macos_loader import (
    LAYOUT_NAME,
    LAYOUT_PLUS_NAME,
    LAYOUT_PLUS_PLUS_NAME,
    ascii_default_encoding,
    load_modules,
)

(bundle_creation,) = load_modules("bundle_creation")

IDENTIFIER = "com.apple.keyboardlayout.ergopti"

# Source stem -> (name suffix, input source suffix, localised product name).
VARIANTS = {
    "x": ("", "", LAYOUT_NAME),
    "x_plus_plus_ANSI": ("_plus_plus_ansi", ".plus_plus.ansi", f"{LAYOUT_PLUS_PLUS_NAME} ANSI"),
    "x_PLUS_ansi": ("_plus_ansi", ".plus.ansi", f"{LAYOUT_PLUS_NAME} ANSI"),
    "x_plus_plus": ("_plus_plus", ".plus_plus", LAYOUT_PLUS_PLUS_NAME),
    "x_ANSI": ("_ansi", ".ansi", f"{LAYOUT_NAME} ANSI"),
    "x_plus": ("_plus", ".plus", LAYOUT_PLUS_NAME),
}

LAYOUT = (
    '<keyboard group="126" name="Old name" maxout="3">\n'
    '<keyMapSet name="kept" comment="é★"/>\n</keyboard>'
)


class BundleTestCase(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def layout(self, stem: str) -> Path:
        path = self.root / f"{stem}.keylayout"
        path.write_text(LAYOUT, encoding="utf-8")
        return path

    def logo(self) -> Path:
        path = self.root / "logo.icns"
        path.write_bytes(b"icns-bytes")
        return path


class CreateBundleTest(BundleTestCase):
    def build(self, version: str = "v2.2.1 Beta", **kwargs):
        self.bundle = self.root / "out" / "Ergopti_v2.2.1.bundle"
        layouts = [self.layout(stem) for stem in VARIANTS]
        logos = [self.logo()] * len(layouts)
        return bundle_creation.create_bundle(
            self.bundle, version, layouts, logos, cleanup=False, **kwargs
        )

    def resources(self) -> Path:
        return self.bundle / "Contents" / "Resources"

    def test_layouts_are_renamed_by_variant(self):
        self.build()
        for suffix, _source, _label in VARIANTS.values():
            name = f"Ergopti_v2_2_1{suffix}"
            content = (self.resources() / f"{name}.keylayout").read_text(encoding="utf-8")
            self.assertEqual(content, LAYOUT.replace("Old name", name))
            self.assertEqual((self.resources() / f"{name}.icns").read_bytes(), b"icns-bytes")

    def test_info_plist_declares_every_layout(self):
        self.build()
        with (self.bundle / "Contents" / "Info.plist").open("rb") as handle:
            info = plistlib.load(handle)
        expected = {
            "CFBundleIdentifier": IDENTIFIER,
            "CFBundleName": "Ergopti",
            "CFBundleShortVersionString": "2.2.1 Beta",
            "CFBundleVersion": "2.2.1 Beta",
        }
        for suffix, source, _label in VARIANTS.values():
            name = f"Ergopti_v2_2_1{suffix}"
            expected[f"KLInfo_{name}"] = {
                "TICapsLockLanguageSwitchCapable": True,
                "TISIconIsTemplate": False,
                "ICNS": f"{name}.icns",
                "TISInputSourceID": IDENTIFIER + source,
                "TISIntendedLanguage": "fr",
            }
        self.assertEqual(info, expected)

    def test_localisations_are_utf16_and_keyed_by_internal_name(self):
        self.build()
        expected = "".join(
            f'"Ergopti_v2_2_1{suffix}" = "{label} v2.2.1 Beta";\n'
            for suffix, _source, label in VARIANTS.values()
        )
        for language in ("en", "fr"):
            strings = self.resources() / f"{language}.lproj" / "InfoPlist.strings"
            self.assertEqual(strings.read_bytes().decode("utf-16"), expected)
            self.assertIn(strings.read_bytes()[:2], (b"\xff\xfe", b"\xfe\xff"))

    def test_version_plist(self):
        self.build()
        with (self.bundle / "Contents" / "version.plist").open("rb") as handle:
            self.assertEqual(
                plistlib.load(handle),
                {
                    "BuildVersion": "2.2.1 Beta",
                    "ProjectName": "Ergopti",
                    "SourceVersion": "2.2.1 Beta",
                },
            )

    def test_version_without_three_numbers_is_used_whole(self):
        bundle = self.root / "b.bundle"
        bundle_creation.create_bundle(bundle, "3.0", [self.layout("x")], [None], cleanup=False)
        self.assertTrue((bundle / "Contents" / "Resources" / "Ergopti_3_0.keylayout").exists())

    def test_missing_logo_leaves_the_icon_out(self):
        for index, logo in enumerate((None, self.root / "absent.icns")):
            bundle = self.root / f"b{index}.bundle"
            bundle_creation.create_bundle(
                bundle, "v1.0.0", [self.layout("x")], [logo], cleanup=False
            )
            with (bundle / "Contents" / "Info.plist").open("rb") as handle:
                entry = plistlib.load(handle)["KLInfo_Ergopti_v1_0_0"]
            self.assertEqual(
                sorted(entry),
                ["TICapsLockLanguageSwitchCapable", "TISInputSourceID", "TISIntendedLanguage"],
            )
            self.assertEqual(list(bundle.rglob("*.icns")), [])

    def test_stale_bundle_content_is_removed(self):
        stale = self.root / "out" / "Ergopti_v2.2.1.bundle" / "stale.txt"
        stale.parent.mkdir(parents=True)
        stale.write_text("old", encoding="utf-8")
        self.build()
        self.assertFalse(stale.exists())

    def test_default_zip_sits_beside_the_bundle(self):
        result = self.build()
        zip_path = self.root / "out" / "Ergopti_v2.2.1.bundle.zip"
        self.assertEqual(result, (self.bundle, zip_path))
        self.assertTrue(zipfile.is_zipfile(zip_path))

    def test_zip_destination_directory_is_honoured(self):
        destination = self.root / "zips"
        destination.mkdir()
        result = self.build(zip_destination_dir=destination)
        self.assertEqual(result[1], destination / "Ergopti_v2.2.1.bundle.zip")
        self.assertTrue(zipfile.is_zipfile(result[1]))

    def test_cleanup_is_the_default_and_removes_the_directory(self):
        bundle = self.root / "b.bundle"
        result = bundle_creation.create_bundle(bundle, "v1.0.0", [self.layout("x")], [None])
        self.assertEqual(result, (None, self.root / "b.bundle.zip"))
        self.assertFalse(bundle.exists())
        with zipfile.ZipFile(result[1]) as archive:
            self.assertIn("b.bundle/Contents/Info.plist", archive.namelist())

    def test_list_lengths_must_match(self):
        bundle = self.root / "b.bundle"
        for layouts, logos in (([self.layout("x")], []), ([], [None])):
            with self.assertRaisesRegex(
                ValueError, "^keylayout_paths and logo_paths must have the same length$"
            ):
                bundle_creation.create_bundle(bundle, "v1.0.0", layouts, logos)
        self.assertFalse(bundle.exists())

    def test_missing_layout_is_named(self):
        absent = self.root / "absent.keylayout"
        with self.assertRaisesRegex(
            FileNotFoundError, "^Keylayout file not found: .*absent.keylayout$"
        ):
            bundle_creation.create_bundle(self.root / "b.bundle", "v1.0.0", [absent], [None])

    def test_every_file_is_utf8_whatever_the_host_encoding(self):
        bundle = self.root / "b.bundle"
        layout = self.layout("x")
        with ascii_default_encoding():
            bundle_creation.create_bundle(bundle, "v1.0.0 Bêta", [layout], [None], cleanup=False)
        for name in ("Info.plist", "version.plist", "Resources/Ergopti_v1_0_0.keylayout"):
            self.assertTrue((bundle / "Contents" / name).read_text(encoding="utf-8"), name)
        written = bundle / "Contents" / "Resources" / "Ergopti_v1_0_0.keylayout"
        self.assertIn("é★", written.read_text(encoding="utf-8"))

    def test_an_entry_without_logo_has_no_stray_text(self):
        bundle = self.root / "b.bundle"
        bundle_creation.create_bundle(bundle, "v1.0.0", [self.layout("x")], [None], cleanup=False)
        text = (bundle / "Contents" / "Info.plist").read_text(encoding="utf-8")
        self.assertRegex(text, r"<true/>\s*<key>TISInputSourceID</key>")


class HelperTest(BundleTestCase):
    def test_only_leading_v_is_stripped_from_plist_versions(self):
        for generated in (
            bundle_creation.generate_info_plist("v1.0.0-dev", []),
            bundle_creation.generate_version_plist("v1.0.0-dev"),
        ):
            values = plistlib.loads(generated.encode("utf-8")).values()
            self.assertIn("1.0.0-dev", values)
            self.assertNotIn("v1.0.0-dev", values)

    def test_info_plist_keeps_every_entry(self):
        generated = bundle_creation.generate_info_plist(
            "1.0.0", ["<key>a</key><true/>", "<key>b</key><false/>"]
        )
        info = plistlib.loads(generated.encode("utf-8"))
        self.assertEqual((info["a"], info["b"]), (True, False))
        self.assertRegex(generated, r"<true/>\s*<key>b</key>")

    def test_localisations_can_be_written_twice_into_a_new_directory(self):
        bundle = self.root / "new.bundle"
        for internal in ("first", "second"):
            bundle_creation.generate_localizations(bundle, "v1", [(internal, "", False, "id")])
        strings = bundle / "Contents" / "Resources" / "fr.lproj" / "InfoPlist.strings"
        self.assertEqual(strings.read_text(encoding="utf-16"), '"second" = "Ergopti v1";\n')

    def test_zip_holds_the_bundle_folder_compressed_and_replaces_the_old_one(self):
        bundle = self.root / "b.bundle"
        (bundle / "Contents").mkdir(parents=True)
        (bundle / "Contents" / "data").write_text("a" * 1000, encoding="utf-8")
        zip_path = self.root / "b.zip"
        zip_path.write_text("not a zip", encoding="utf-8")
        bundle_creation.zip_bundle_folder(bundle, zip_path)
        with zipfile.ZipFile(zip_path) as archive:
            self.assertEqual(archive.namelist(), ["b.bundle/Contents/data"])
            self.assertEqual(archive.infolist()[0].compress_type, zipfile.ZIP_DEFLATED)
            self.assertEqual(archive.read("b.bundle/Contents/data"), b"a" * 1000)


if __name__ == "__main__":
    unittest.main()
