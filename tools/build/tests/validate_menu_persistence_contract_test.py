"""Every rule of the menu persistence contract validator, on a temporary tree."""

import unittest

from validate_ai_catalog_mutation_support import PATHS, ValidatorCase, rel

ANCHORS = (
    "_LLM_Menu_SyncToFeatures(",
    "_LLM_Menu_AppendOwnedPersistedUpdates(",
    "LLM_Menu_BuildSavedOpts(",
)
KEYS = 'class ConfigLeaf {\n\tstatic Temp := "temp_é"\n}\n'
TRAY_KEY_ERROR = "{}: tray_key {} missing from persist sync/append"
OPTS_ERROR = '{}: BuildSavedOpts missing opts["{}"]'
SHOW_ALL = "show_all_at_once"


def ahk(tray_key="temp_é", **more):
    base = {"tray_key": tray_key, "section": "s", "key": "k", "sample": 1, "features": "f"}
    return {**base, **more}


def entry(eid="temp", ahk_side=None, hs=None):
    return {"id": eid, "ahk": ahk() if ahk_side is None else ahk_side, "hs": hs}


class Case(ValidatorCase):
    script = "validate_menu_persistence_contract.py"
    data = "menu_persistence_contract.json"

    def setUp(self):
        super().setUp()
        self.keys = self.put(rel("ergoptia.windows", "_generated", "config_keys.ahk"), KEYS)
        self.persist = self.tmp / rel("ergoptia.windows", "ai", "ui", "menu", "persist.ahk")
        self.prefs = self.put(
            rel("ergoptia.macos", "settings", "engine", "preferences", "preferences.lua"),
            "-- é\nflat_one flat_two\n",
        )
        self.source(["ConfigLeaf.Temp"], ["ConfigLeaf.Temp"])

    def source(self, saved, restored, anchors=ANCHORS, before=()):
        """Writes persist.ahk: the keys it syncs, then those it restores."""
        sync, append, build = anchors
        lines = [*before, sync, append, *saved, build, *restored]
        text = "; é\n" + "".join(f"{line}\n" for line in lines)
        self.put(str(self.persist.relative_to(self.tmp)), text)

    def judged(self, *entries):
        self.put_data({"entries": list(entries)})
        return self.run_validator()

    def accepted(self, *entries):
        self.assertEqual(
            self.judged(*entries), (0, f"ok: {len(entries)} contract entries validated\n", [])
        )

    def refused(self, errors, *entries):
        self.assertEqual(self.judged(*entries), (1, "", list(errors)))

    def crashed(self, *entries):
        status, out, lines = self.judged(*entries)
        self.assertEqual((status, out), (1, ""), lines)


class Contract(Case):
    def test_accepted(self):
        self.accepted()
        self.accepted(entry(), entry("other"))

    def test_import_runs_nothing_and_main_answers_a_status(self):
        self.put_data({"entries": []})
        self.assertEqual(self.import_validator(), (0, "ok: 0 contract entries validated\n"))

    def test_a_stray_module_cannot_stand_for_the_resolver(self):
        self.plant_stray_resolver()
        self.accepted(entry())

    def test_entries_must_be_a_list(self):
        for value in ({}, {"entries": {}}):
            self.put_data(value)
            self.assertEqual(self.run_validator(), (1, "", ["contract must have entries[]"]))

    def test_entry_shape(self):
        # Such an entry is refused; the report itself is lost in a later traceback.
        self.crashed("temp")
        self.refused(
            [
                "entry missing ['ahk']: {'id': 'bare'}",
                "duplicate id: temp",
            ],
            {"id": "bare"},
            entry(),
            entry(),
        )
        self.refused(["entry missing ['ahk', 'id']: {}"], {})

    def test_refusals_reported_without_the_driver_sources(self):
        # The searches of the sources are what a malformed entry breaks.
        self.persist.unlink()
        self.prefs.unlink()
        side = ahk(persist="extra")
        del side["tray_key"]
        self.refused(
            [
                "entry must be object",
                "temp: ahk.tray_key required for persist=extra",
                f"AHK driver file missing: {self.persist}",
                f"HS driver file missing: {self.prefs}",
            ],
            "temp",
            entry(ahk_side=side),
        )

    def test_reading_goes_on_after_a_refused_entry(self):
        self.refused(
            ["entry missing ['ahk']: {'id': 'x'}", "temp: hs must be object or null"],
            {"id": "x"},
            entry(hs=1),
        )

    def test_outside_a_repository(self):
        (self.tmp / PATHS).unlink()
        status, _, lines = self.judged()
        script = next(self.tmp.rglob(self.script))
        self.assertEqual(
            (status, lines[-1]),
            (1, f"FileNotFoundError: No manifest/paths.json above {script}"),
        )


class Hammerspoon(Case):
    def test_accepted_forms(self):
        self.accepted(
            entry("a", hs={"flat_key": "flat_one", "section": "s", "key": "k"}),
            entry("b", hs={"flat_key": "flat_two", "persist": "nested", "nested_key": "n"}),
            entry(
                "c",
                hs={
                    "flat_key": "flat_one",
                    "section": "s",
                    "key": "k",
                    "toml_array": True,
                    "sample": [],
                },
            ),
        )

    def test_refusals(self):
        flat = {"flat_key": "flat_one"}
        section = "temp: hs needs section+key or section+path+key"
        self.refused([section], entry(hs={**flat, "section": "s"}))
        self.refused([section], entry(hs={**flat, "key": "k"}))
        self.refused([section], entry(hs={**flat, "section": "s", "path": "p"}))
        self.refused(
            ["temp: hs.nested_key required for persist=nested"],
            entry(hs={**flat, "persist": "nested", "section": "s", "key": "k"}),
        )
        self.refused(
            ["temp: hs.flat_key required when hs is set"],
            entry(hs={"section": "s", "key": "k"}),
        )
        self.refused(
            ["temp: hs.sample required for toml_array"],
            entry(hs={**flat, "section": "s", "key": "k", "toml_array": True}),
        )

    def test_no_unnamed_field_stands_for_a_section_or_a_key(self):
        spare = {"flat_key": "flat_one", "path": "p", "": "x"}
        section = "temp: hs needs section+key or section+path+key"
        self.refused([section], entry(hs={**spare, "key": "k"}))
        self.refused([section], entry(hs={**spare, "section": "s"}))

    def test_preferences_must_name_each_flat_key(self):
        sides = {"section": "s", "key": "k"}
        self.refused(
            ["b: preferences.lua missing flat_key absent"],
            entry("a", hs={"flat_key": "flat_one", **sides}),
            entry("b", hs={"flat_key": "absent", **sides}),
        )

    def test_entries_without_a_flat_key_are_not_looked_up(self):
        sides = {"section": "s", "key": "k"}
        self.refused(
            [
                "a: hs.flat_key required when hs is set",
                "b: preferences.lua missing flat_key absent",
            ],
            entry("a", hs=sides),
            entry("b", hs={"flat_key": "absent", **sides}),
        )
        self.refused(
            ["c: preferences.lua missing flat_key absent"],
            entry("a", hs={"flat_key": "", **sides}),
            entry("c", hs={"flat_key": "absent", **sides}),
        )

    def test_missing_preferences(self):
        self.prefs.unlink()
        self.refused([f"HS driver file missing: {self.prefs}"], entry())


class AutoHotkey(Case):
    def test_side_must_be_an_object(self):
        self.refused(["temp: ahk must be object"], entry(ahk_side=[1]))

    def test_required_fields(self):
        side = ahk()
        del side["section"], side["sample"], side["features"]
        self.refused(
            [
                "temp: ahk missing ['sample', 'section']",
                "temp: ahk.features required unless persist=extra",
            ],
            entry(ahk_side=side),
        )

    def test_only_extra_persistence_waives_the_features(self):
        side = ahk(persist="")
        del side["features"]
        self.refused(["temp: ahk.features required unless persist=extra"], entry(ahk_side=side))

    def test_extra_entries(self):
        side = ahk(persist="extra")
        del side["features"]
        # An extra entry is synced but never restored.
        self.source(["ConfigLeaf.Temp"], [])
        self.accepted(entry(ahk_side=side))
        del side["section"], side["key"], side["sample"]
        self.refused(
            [
                f"temp: ahk.{name} required for persist=extra"
                for name in ("section", "key", "sample")
            ],
            entry(ahk_side=side),
        )

    def test_a_missing_tray_key_is_refused(self):
        for side in (ahk(), ahk(persist="extra")):
            del side["tray_key"]
            self.crashed(entry(ahk_side=side))

    def test_inverse_wire_sample(self):
        eid, key = "streaming_multi", SHOW_ALL
        self.source([f'"{key}"'], [f'"{key}"'])
        self.accepted(entry(eid, ahk(key, sample=True, persisted_sample=False)))
        self.accepted(entry(eid, ahk(key, sample=False, persisted_sample=True)))
        belongs = "{}: inverse wire sample belongs only to native show-all"
        self.refused(
            [belongs.format("other")],
            entry("other", ahk(key, sample=True, persisted_sample=False)),
        )
        for sample, wire in ((1, False), (True, 0), ("a", "b")):
            self.refused(
                [f"{eid}: inverse native and wire samples must both be boolean"],
                entry(eid, ahk(key, sample=sample, persisted_sample=wire)),
            )
        for value in (True, False):
            self.refused(
                [f"{eid}: progressive and show-all samples must be opposite"],
                entry(eid, ahk(key, sample=value, persisted_sample=value)),
            )

    def test_inverse_wire_sample_on_another_key(self):
        self.refused(
            ["streaming_multi: inverse wire sample belongs only to native show-all"],
            entry("streaming_multi", ahk(sample=True, persisted_sample=False)),
        )


class PersistSource(Case):
    def test_each_key_is_synced_and_restored(self):
        wanted = entry(ahk_side=ahk("wanted"))
        missing = [TRAY_KEY_ERROR.format("temp", "wanted"), OPTS_ERROR.format("temp", "wanted")]
        # A key named before the first function, or unquoted, does not count.
        self.source(["wanted"], [], before=['"wanted"'])
        self.refused(missing, wanted)
        self.source(['"wanted"'], [])
        self.refused(missing[1:], wanted)
        self.source([], ['"wanted"'])
        self.refused(missing[:1], wanted)

    def test_the_keys_of_the_sync_function_count(self):
        sync, append, build = ANCHORS
        text = f'x\n{sync}\n"wanted"\n{append}\n{build}\n"wanted"\n'
        self.put(str(self.persist.relative_to(self.tmp)), text)
        self.accepted(entry(ahk_side=ahk("wanted")))

    def test_the_keys_of_the_append_function_count(self):
        sync, append, build = ANCHORS
        text = f'x\n{sync}\n{append}\n"wanted"\n{build}\n"wanted"\n'
        self.put(str(self.persist.relative_to(self.tmp)), text)
        self.accepted(entry(ahk_side=ahk("wanted")))

    def test_every_entry_is_searched(self):
        self.refused(
            [
                "a: ahk must be object",
                TRAY_KEY_ERROR.format("b", "gone"),
                OPTS_ERROR.format("b", "gone"),
            ],
            entry("a", ahk_side=3),
            entry("b", ahk("gone")),
        )

    def test_functions_must_all_be_defined_in_order(self):
        message = f"persist.ahk no longer defines, in order: {', '.join(ANCHORS)}"
        one, two, three = ANCHORS
        orders = [(two, one, three), (one, three, two)]
        orders += [tuple("  " + a if a == gone else a for a in ANCHORS) for gone in ANCHORS]
        for anchors in orders:
            self.source(['"temp_é"'], ['"temp_é"'], anchors=anchors)
            self.refused([message], entry())

    def test_missing_sources(self):
        self.persist.unlink()
        self.refused([f"AHK driver file missing: {self.persist}"], entry())

    def test_generated_names(self):
        self.keys.unlink()
        self.refused(
            [
                f"AHK driver file missing: {self.keys}",
                TRAY_KEY_ERROR.format("temp", "temp_é"),
                OPTS_ERROR.format("temp", "temp_é"),
            ],
            entry(),
        )

    def test_an_unknown_name_stays_as_written(self):
        self.source(['"ConfigLeaf.Zzz"'], ['"ConfigLeaf.Zzz"'])
        self.accepted(entry(ahk_side=ahk("ConfigLeaf.Zzz")))


if __name__ == "__main__":
    unittest.main()
