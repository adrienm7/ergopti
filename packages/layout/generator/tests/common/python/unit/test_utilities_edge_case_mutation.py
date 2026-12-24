"""Edge cases of the generator utilities: odd triggers, odd folders, load-time report."""

import runpy
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from test_rolls_mappings_mutation import FIXTURE, hotstring_files
from utilities_mutation_support import fake_colorama
from utilities_source_loader import SOURCE_ROOT, load_utility, logged

EXTRACTION = load_utility("keylayout_extraction")
SORTING = load_utility("keylayout_sorting")
MAPPINGS = load_utility("mappings_functions")
NNBSP = "\u202f"


def variants(trigger, replacement):
    return MAPPINGS.generate_case_variants_for_trigger_replacement(trigger, replacement)


def load_rolls(case, contents):
    """Load the dead key mappings from in-memory files and return them with the load report."""
    loaded = []

    def load():
        with hotstring_files(contents):
            loaded.append(load_utility("rolls_mappings"))

    trace = logged(case, load)
    return loaded[0], trace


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


class TriggerEdgeCaseTests(unittest.TestCase):
    def test_trigger_starting_with_a_digit_is_listed_once_per_spelling(self):
        self.assertEqual(variants("1a", "Cd"), [("1a", "cd"), ("1A", "Cd")])

    def test_special_variant_of_a_lowercase_trigger_takes_a_capital(self):
        self.assertIn(("1a" + NNBSP + "?", "Cd"), variants("1a'", "cd"))

    def test_sharp_s_counts_as_one_capital_in_a_special_variant(self):
        self.assertIn(("ß" + NNBSP + "?", "Cd"), variants("ß'", "cd"))

    def test_only_the_lower_then_upper_pattern_fully_capitalises_the_first_letter(self):
        # A sharp s tells upper casing ("SS") from title casing ("Ss").
        apply = MAPPINGS.apply_mixed_case_to_replacement
        self.assertEqual(apply("aB", "ßA"), "SSa")
        for other in ("ab", "Ab", "AB", "aBc"):
            self.assertEqual(apply(other, "ßA"), "Ssa", other)

    def test_lowercase_trigger_processed_on_its_own_gets_the_map_entry(self):
        result = {}
        data = {"trigger": "e", "map": [("a", "x")]}
        MAPPINGS.process_mapping(result, "f", data, set())
        self.assertEqual(
            {name: entry["trigger"] for name, entry in result.items()},
            {"f_map": "e", "f_uppercase": "E"},
        )


class DeadKeyLoadTests(unittest.TestCase):
    def test_loading_reports_success_and_the_number_of_dead_keys(self):
        module, trace = load_rolls(self, FIXTURE)
        tail = "+ mappings hotstrings from rolls.toml and suffixes.toml files"
        loaded = [text for level, text in trace if level == "INFO" and text.endswith(tail)]
        self.assertEqual(len(loaded), 1, trace)
        level, text = trace[-1]
        self.assertEqual(level, "SUCCESS")
        start = f"\t\tProcessed {len(module.plus_mappings)} unique triggers in the "
        self.assertTrue(text.startswith(start), text)
        self.assertTrue(text.endswith("+ mappings."), text)

    def test_a_failed_load_says_it_falls_back_to_no_hotstring(self):
        _, trace = load_rolls(self, {})
        self.assertIn(("INFO", "Falling back to empty hotstrings"), trace)

    def test_an_empty_trigger_is_refused_rather_than_dropped(self):
        module, _ = load_rolls(self, FIXTURE)
        with self.assertRaises(IndexError):
            module._process_mappings({"section": {"": "value"}})


class DeadKeyScriptTests(unittest.TestCase):
    def run_copy(self, run_name):
        """Run a private copy of the script and return its export path and log."""
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        package = Path(temporary.name).resolve() / "utilities"
        shutil.copytree(SOURCE_ROOT / "common" / "utilities", package)
        script = package / "rolls_mappings.py"
        export = script.with_suffix(".json")
        export.unlink(missing_ok=True)

        def run():
            # The copy must be the only `utilities` package the script can resolve.
            path = [str(package.parent), *sys.path]
            with (
                mock.patch.dict(sys.modules, {"colorama": fake_colorama()}),
                mock.patch.object(sys, "path", path),
                hotstring_files(FIXTURE),
            ):
                for name in [n for n in sys.modules if n.split(".")[0] == "utilities"]:
                    del sys.modules[name]
                runpy.run_path(str(script), run_name=run_name)

        return export, logged(self, run)

    def test_the_export_is_reported_with_its_path(self):
        export, trace = self.run_copy("__main__")
        self.assertEqual(trace[-1], ("SUCCESS", f"Mappings exported to {export}"))

    def test_importing_the_script_writes_nothing(self):
        export, _ = self.run_copy("imported")
        self.assertFalse(export.exists())


if __name__ == "__main__":
    unittest.main()
