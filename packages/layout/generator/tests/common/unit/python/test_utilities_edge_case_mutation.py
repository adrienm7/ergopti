"""Edge cases of the generator utilities: odd triggers, odd folders, load-time report."""

import tempfile
import unittest
from pathlib import Path

from utilities_source_loader import load_utility

EXTRACTION = load_utility("keylayout_extraction")
SORTING = load_utility("keylayout_sorting")
NNBSP = "\u202f"


class VersionLookupTests(unittest.TestCase):
    def folder(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        return Path(temporary.name)

    def plist(self, path, version):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(
            f"<plist><dict><key>BuildVersion</key><string>{version}</string></dict></plist>",
            encoding="utf-8",
        )

    def version_at(self, keylayout):
        return EXTRACTION.extract_version_enhanced('name="Layout v1.0"', keylayout)

    def test_no_path_means_no_plist_lookup_at_all(self):
        with self.assertNoLogs("ergopti", "DEBUG"):
            self.assertEqual(self.version_at(None), "v1.0")

    def test_contents_folder_outside_a_bundle_is_not_a_bundle_version(self):
        root = self.folder()
        self.plist(root / "plain" / "Contents" / "version.plist", "9.9")
        self.assertEqual(self.version_at(root / "plain" / "a" / "b" / "k.keylayout"), "v1.0")

    def test_bundle_without_contents_plist_keeps_searching_upward(self):
        root = self.folder()
        self.plist(root / "version.plist", "3.4")
        resources = root / "L.bundle" / "Resources"
        resources.mkdir(parents=True)
        self.assertEqual(self.version_at(resources / "k.keylayout"), "v3.4")


class SortingTests(unittest.TestCase):
    def test_an_action_without_id_sorts_before_every_named_action(self):
        named = '<action id="a"><when/></action>'
        nameless = "<action ><when/></action>"
        result = SORTING.sort_actions(f"<actions>{named}{nameless}</actions>")
        self.assertEqual(result, f"<actions>{nameless}{named}\n\t</actions>")


if __name__ == "__main__":
    unittest.main()
