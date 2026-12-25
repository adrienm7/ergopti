"""What each step of the macOS generator tells whoever runs it.

The lines are the only trace of a generation: they name the step in progress and
the files written, indented under the file being processed.
"""

import logging
import os
import tempfile
import unittest
from collections import OrderedDict
from pathlib import Path
from unittest import mock

from generator_macos_loader import build_keylayout, load_modules

(generator,) = load_modules("generate_keylayouts")
(bundle_creation,) = load_modules("bundle_creation")
(ansi,) = load_modules("keylayout_ansi_creation")
(correction,) = load_modules("keylayout_correction")
(plus,) = load_modules("keylayout_plus_creation")
(plus_plus,) = load_modules("keylayout_plus_plus_creation")


class LogCase(unittest.TestCase):
    def logged(self, function, *args, **kwargs) -> list[tuple[str, str]]:
        with self.assertLogs("ergopti", level=logging.DEBUG) as logs:
            function(*args, **kwargs)
        return [(record.levelname, record.getMessage()) for record in logs.records]

    def assert_lines(self, logged: list, expected: list) -> None:
        """Each expected (level, indentation, words) appears once, in order."""
        found = []
        for level, indentation, words in expected:
            matching = [
                index
                for index, (name, message) in enumerate(logged)
                if name == level and words in message
            ]
            self.assertEqual(len(matching), 1, f"{words!r} in {logged}")
            message = logged[matching[0]][1]
            self.assertEqual(len(message) - len(message.lstrip("\t")), indentation, message)
            found.append(matching[0])
        self.assertEqual(found, sorted(found))


class VariantLogTest(LogCase):
    def run_step(self, module, function, content: str) -> list[tuple[str, str]]:
        with mock.patch.object(module, "validate_keylayout"):
            return self.logged(function, content, 2)

    def test_correction_steps(self):
        lines = self.run_step(correction, correction.correct_keylayout, build_keylayout({}))
        self.assert_lines(
            lines,
            [
                ("INFO", 1, "Starting keylayout corrections"),
                ("INFO", 2, "Removing XML comments"),
                ("INFO", 2, "Removing empty lines at start and end"),
                ("INFO", 1, "Modifying keymap 4"),
                ("INFO", 0, "Keylayout corrections complete."),
            ],
        )

    def test_ansi_steps(self):
        lines = self.run_step(ansi, ansi.create_keylayout_ansi, build_keylayout({}))
        self.assert_lines(
            lines,
            [
                ("INFO", 1, "Starting keylayout ANSI creation"),
                ("INFO", 1, "Swapping keys for ANSI layout"),
                ("SUCCESS", 0, "creation complete."),
            ],
        )

    def test_plus_steps(self):
        lines = self.run_step(plus, plus.create_keylayout_plus, build_keylayout({}))
        self.assert_lines(
            lines,
            [
                ("INFO", 1, "Starting keylayout plus creation"),
                ("INFO", 1, "Modifying AltGr and ShiftAltGr symbols"),
                ("INFO", 2, "Adding Magic key on key j"),
                ("INFO", 2, "Modifying AltGr symbols in <keyMap index=5>"),
                ("INFO", 2, "Modifying Shift+AltGr symbols in <keyMap index=6,7>"),
                ("SUCCESS", 0, "Keylayout plus creation complete."),
            ],
        )

    def test_plus_plus_steps_name_each_feature_and_mapping(self):
        features = OrderedDict(first={"trigger": ";", "map": [("", "lost"), ("a", "AA")]})
        with mock.patch.object(plus_plus, "plus_mappings", features):
            lines = self.run_step(
                plus_plus, plus_plus.create_keylayout_plus_plus, build_keylayout({})
            )
        self.assert_lines(
            lines,
            [
                ("INFO", 1, "Starting keylayout plus plus creation"),
                ("INFO", 1, "Adding dead key features"),
                ("INFO", 2, "Adding feature 'first' with trigger ';' at layer s"),
                ("DEBUG", 3, "Skipping empty trigger for output 'lost'"),
                ("DEBUG", 3, "Adding output ';' + 'a' ➜ 'AA'"),
                ("SUCCESS", 0, "Keylayout plus plus creation complete."),
            ],
        )


class TemporaryFolderCase(LogCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()


class BundleLogTest(TemporaryFolderCase):
    def test_the_bundle_names_its_logos_localisations_and_archive(self):
        layout = self.root / "x.keylayout"
        layout.write_text("<keyboard/>", encoding="utf-8")
        logo = self.root / "logo.icns"
        logo.write_bytes(b"icns")
        absent = self.root / "absent.icns"
        bundle = self.root / "b.bundle"
        resources = bundle / "Contents" / "Resources"
        lines = self.logged(
            bundle_creation.create_bundle, bundle, "v1.0.0", [layout] * 2, [absent, logo]
        )
        strings = [resources / f"{lang}.lproj" / "InfoPlist.strings" for lang in ("en", "fr")]
        self.assert_lines(
            lines,
            [
                ("INFO", 1, f"Logo file not found: {absent}, continuing without it"),
                ("INFO", 1, "Added logo logo.icns as Ergopti_v1_0_0.icns"),
                ("INFO", 1, f"localization mappings for en: {strings[0]}"),
                ("INFO", 1, f"localization mappings for fr: {strings[1]}"),
                ("INFO", 1, f"Zipped bundle at: {self.root / 'b.bundle.zip'}"),
            ],
        )

    def test_each_info_plist_entry_starts_on_its_own_line(self):
        generated = bundle_creation.generate_info_plist("1", ["<key>a</key>", "<key>b</key>"])
        self.assertIn("<key>a</key>\n\t<key>b</key>", generated)

    def test_a_new_archive_replaces_the_old_file_instead_of_rewriting_it(self):
        bundle = self.root / "b.bundle"
        bundle.mkdir()
        zip_path = self.root / "b.zip"
        zip_path.write_bytes(b"previous release")
        kept = self.root / "kept.zip"
        os.link(zip_path, kept)
        bundle_creation.zip_bundle_folder(bundle, zip_path)
        self.assertEqual(kept.read_bytes(), b"previous release")


class EntryPointLogTest(TemporaryFolderCase):
    def test_a_run_names_the_version_the_step_and_the_file_done(self):
        (self.root / "a_v0.keylayout").write_text(
            '<keyboard name="Ergopti v2.2.1"/>', encoding="utf-8"
        )
        with (
            mock.patch.object(generator, "generate_bundle_with_all_temp_files"),
            mock.patch.object(generator, "show_execution_summary"),
        ):
            lines = self.logged(
                generator.main, input_directory=self.root, output_directory=self.root
            )
        self.assert_lines(
            lines,
            [
                ("INFO", 0, "Layout version: v2.2.1"),
                ("SUCCESS", 0, "Bundle generated successfully for: a_v0.keylayout"),
            ],
        )

    def test_a_bundle_generation_names_what_it_creates(self):
        source = self.root / "Ergopti_v0.keylayout"
        source.write_text("<keyboard/>", encoding="utf-8")
        bundle = self.root / "made.bundle"
        archive = self.root / "made.zip"
        steps = ("correct_keylayout", "create_keylayout_ansi", "create_keylayout_plus")
        with (
            mock.patch.multiple(generator, **{step: mock.DEFAULT for step in steps}) as mocks,
            mock.patch.object(generator, "create_bundle", return_value=(bundle, archive)),
        ):
            for step in mocks.values():
                step.return_value = "<keyboard/>"
            lines = self.logged(
                generator.generate_bundle_with_all_temp_files, source, "v1.0.0", self.root, False
            )
        self.assert_lines(
            lines,
            [
                ("LAUNCH", 0, "Creating bundle with ALL temporary keylayout files"),
                ("INFO", 0, "Created ALL temporary keylayout files:"),
                ("SUCCESS", 0, f"Bundle directory created at: {bundle}"),
                ("SUCCESS", 0, f"Bundle zip created at: {archive}"),
            ],
        )


if __name__ == "__main__":
    unittest.main()
