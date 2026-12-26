; tests/unit/settings/engine/test_io_collection.ahk

; ==============================================================================
; MODULE: What a full save collects
; DESCRIPTION:
; Which rows reach the file: neutral values delete their override, the last
; row on a path wins, an outdated entry is not silently erased, and nothing is
; serialized after a boot that did not load the user's file.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\long_temp.ahk





; =======================
; =======================
; ======= 1/ Rows =======
; =======================
; =======================

_TIOR_LastRowWins() {
	Kept := _ConfigLastRowWins([
		{ Section: "script", Key: "locale", Value: "a" },
		{ Section: "script", Key: "log_level", Value: "b" },
		{ Section: "script", Key: "locale", Value: "c" },
		{ Section: "script", Key: "Locale", Value: "d" }])
	AssertEqual(3, Kept.Length)
	AssertEqual("b", Kept[1].Value)
	AssertEqual("c", Kept[2].Value)
	AssertEqual("d", Kept[3].Value, "a key differing by case is another path")
}
Test("io collection: the last row on one path wins", _TIOR_LastRowWins)

_TIOR_NeutralValueDeletes() {
	Default := ManifestDefaultFor("category_enabled.layout")
	Neutral := _ConfigSparseOperation("category_enabled", "layout", TOML_Bool(Default))
	AssertEqual(1, Neutral.Delete)
	Chosen := _ConfigSparseOperation("category_enabled", "layout", !Default)
	AssertFalse(Chosen.HasOwnProp("Delete"))
	AssertEqual(!Default, Chosen.Value)
	Rows := _ConfigSparseUpdates([
		{ Section: "category_enabled", Key: "layout", Value: Default },
		{ Section: "category_enabled", Key: "shortcuts", Delete: 1 },
		{ Section: "_meta", Key: "schema_version", Value: 0 }])
	AssertEqual(1, Rows[1].Delete)
	AssertEqual(1, Rows[2].Delete)
	AssertFalse(Rows[3].HasOwnProp("Delete"), "schema metadata is never dropped as a default")
	AssertEqual(0, Rows[3].Value)
}
Test("io collection: a value equal to its default deletes the override", _TIOR_NeutralValueDeletes)

_TIOR_UpdateIsNeutral() {
	Default := ManifestDefaultFor("category_enabled.layout")
	Row(Value) => { Section: "category_enabled", Key: "layout", Value: Value }
	AssertTrue(_ConfigUpdateIsNeutral({ Section: "x", Key: "y", Delete: 1 }))
	AssertFalse(_ConfigUpdateIsNeutral({ Section: "x", Key: "y", Delete: 0 }))
	AssertFalse(_ConfigUpdateIsNeutral({ Section: "x", Key: "y", Delete: "1" }))
	AssertTrue(_ConfigUpdateIsNeutral(Row(Default)))
	AssertFalse(_ConfigUpdateIsNeutral(Row(!Default)))
	AssertFalse(_ConfigUpdateIsNeutral({ Section: "no_such_section", Key: "no_such_key", Value: 0 }),
		"a setting without a default is the user's choice")
}
Test("io collection: only a default or a deletion is neutral", _TIOR_UpdateIsNeutral)

_TIOR_OutdatedEntriesSurviveNeutralSaves() {
	global _ConfigBootOutdatedEntries
	Prior := IsSet(_ConfigBootOutdatedEntries) ? _ConfigBootOutdatedEntries : unset
	Default := ManifestDefaultFor("category_enabled.layout")
	Rows := [{ Section: "category_enabled", Key: "layout", Value: Default },
		{ Section: "category_enabled", Key: "shortcuts", Delete: 1 },
		{ Section: "category_enabled", Key: "hotstrings", Value: !Default }]
	try {
		_ConfigBootOutdatedEntries := Map("category_enabled`nlayout", true, "category_enabled`nhotstrings", true)
		Kept := _ConfigKeepOutdatedEntries(Rows)
		AssertEqual(2, Kept.Length)
		AssertEqual("shortcuts", Kept[1].Key, "an entry that is not outdated keeps its deletion")
		AssertEqual("hotstrings", Kept[2].Key, "a new choice replaces the outdated value")
		_ConfigBootOutdatedEntries := Map()
		AssertEqual(3, _ConfigKeepOutdatedEntries(Rows).Length)
	} finally _ConfigBootOutdatedEntries := IsSet(Prior) ? Prior : unset
}
Test("io collection: a neutral row never erases an ignored outdated entry", _TIOR_OutdatedEntriesSurviveNeutralSaves)

_TIOR_CollectFeatureLeaves() {
	Updates := []
	_CollectFeatureUpdates(Updates, "", Map("top_scalar", 1,
		"hotstrings", Map("enabled", true, "my group", Map("n", 2))))
	Seen := Map()
	for Update in Updates
		Seen[Update.Section . "|" . Update.Key] := Update.Value
	AssertEqual(2, Updates.Length, "a scalar at the root has no section and is skipped")
	AssertEqual(true, Seen["hotstrings|enabled"])
	AssertEqual(2, Seen['hotstrings."my group"|n'], "a section name needing quotes is quoted")
	_CollectFeatureUpdates(Updates, "s", "not a Map")
	AssertEqual(2, Updates.Length)
}
Test("io collection: every leaf below a section becomes one row", _TIOR_CollectFeatureLeaves)





; ========================================
; ========================================
; ======= 2/ Gate on a usable boot =======
; ========================================
; ========================================

_TIOR_FullStateRefusedAfterBadBoot() {
	global ConfigurationFile, _ConfigBootReadFailed, _ConfigBootRejectedOverrides
	Prior := [IsSet(ConfigurationFile) ? ConfigurationFile : "",
		IsSet(_ConfigBootReadFailed) ? _ConfigBootReadFailed : false,
		IsSet(_ConfigBootRejectedOverrides) ? _ConfigBootRejectedOverrides : 0]
	try {
		ConfigurationFile := TestLongTemp() . "\io_gate_" . A_TickCount . ".toml"
		AssertEqual("absent", ConfigMigrateBoot(ConfigurationFile)["status"])
		_ConfigBootReadFailed := false, _ConfigBootRejectedOverrides := 0
		AssertTrue(ConfigFullStateCanPersist())
		_ConfigBootReadFailed := true
		AssertFalse(ConfigFullStateCanPersist())
		_ConfigBootReadFailed := false, _ConfigBootRejectedOverrides := 1
		AssertFalse(ConfigFullStateCanPersist())
		_ConfigBootRejectedOverrides := 0
		TOML_RefuseWrites(ConfigurationFile, "test refusal")
		AssertFalse(ConfigFullStateCanPersist(), "a read-only file is never serialized over")
	} finally {
		ConfigurationFile := Prior[1], _ConfigBootReadFailed := Prior[2], _ConfigBootRejectedOverrides := Prior[3]
	}
}
Test("io collection: a boot that did not load the file saves no full state", _TIOR_FullStateRefusedAfterBadBoot)





; ==============================================
; ==============================================
; ======= 3/ Hotstring selection helpers =======
; ==============================================
; ==============================================

_TIOR_CloneIsDetached() {
	Source := Map("a", [Map("b", 1)], "c", "d")
	Copy := _HSDeepCloneMap(Source)
	Copy["a"][1]["b"] := 2
	Copy["a"].Push(3)
	AssertEqual(1, Source["a"][1]["b"])
	AssertEqual(1, Source["a"].Length)
	AssertEqual("d", Copy["c"])
	AssertEqual(5, _HSDeepCloneMap(5))
}
Test("io collection: a candidate shares no container with the live tree", _TIOR_CloneIsDetached)

_TIOR_PersonalSeed() {
	Features := Map()
	AssertFalse(_ConfigSeedPersonalHotstring(Features, "Mine"))
	AssertEqual(0, Features.Count)
	Features["hotstrings"] := Map()
	AssertTrue(_ConfigSeedPersonalHotstring(Features, "Mine"))
	Section := Features["hotstrings"]["personal"]["mine"]
	AssertEqual(ManifestDefaultFor("hotstrings.personal.mine.enabled"), Section["enabled"])
	Section["enabled"] := "kept"
	AssertTrue(_ConfigSeedPersonalHotstring(Features, "MINE"))
	AssertEqual("kept", Features["hotstrings"]["personal"]["mine"]["enabled"], "an existing section is not reset")
}
Test("io collection: a new personal section is seeded once, lowercase", _TIOR_PersonalSeed)

_TIOR_CategoryKeys() {
	for Category, Key in Map("Layout", "layout", "Shortcuts", "shortcuts", "Hotstrings", "hotstrings",
			"TapHolds", "tap_holds", "KeyCombinations", "key_combinations",
			"DistancesReduction", "distances_reduction", "SFBsReduction", "sfbs_reduction",
			"MagicKey", "magic_key", "SomethingElse", "somethingelse")
		AssertEqual(Key, _CategoryEnabledKey(Category), Category)
}
Test("io collection: each category gate has its stored name", _TIOR_CategoryKeys)

_TIOR_AllCategoriesEnabled() {
	global CategoryEnabled
	Prior := CategoryEnabled
	try {
		CategoryEnabled := Map("Layout", true, "Shortcuts", false)
		AssertTrue(IsCategoryAllEnabled([]))
		AssertTrue(IsCategoryAllEnabled(["Layout"]))
		AssertFalse(IsCategoryAllEnabled(["Layout", "Shortcuts"]))
		AssertFalse(IsCategoryAllEnabled(["Shortcuts", "Layout"]))
		AssertEqual(false, _ConfigCandidateCategoryEnabled(CategoryEnabled, "Shortcuts"))
	} finally CategoryEnabled := Prior
}
Test("io collection: all enabled only when every gate is open", _TIOR_AllCategoriesEnabled)

_TIOR_AddedSections() {
	Added := HS_PersonalSectionsAdded(["Old", "-"], ["old", "New", "-", "new", 5, "Other"])
	AssertEqual(2, Added.Length)
	AssertEqual("New", Added[1])
	AssertEqual("Other", Added[2])
	AssertEqual(0, HS_PersonalSectionsAdded(["a"], ["A"]).Length)
	AssertThrows(() => HS_EnableNewPersonalSections([]))
	AssertThrows(() => HS_EnableNewPersonalSections("new"))
}
Test("io collection: only genuinely new personal sections are switched on", _TIOR_AddedSections)

_TIOR_SelectionLive() {
	AssertTrue(_HS_SelectionAppliesLive(["hotstrings.magic_key.a"], []))
	AssertTrue(_HS_SelectionAppliesLive([], ["Hotstrings"]))
	AssertFalse(_HS_SelectionAppliesLive(["hotstrings.a"], []), "a path that is no section reloads")
	AssertFalse(_HS_SelectionAppliesLive(["layout.a.b"], []))
	AssertFalse(_HS_SelectionAppliesLive(["hotstrings.a.b.c"], []))
	AssertFalse(_HS_SelectionAppliesLive([ConfigKey.HOTSTRINGS_DYNAMIC_USER_CODE], []))
	AssertFalse(_HS_SelectionAppliesLive(["hotstrings.magic_key.a"], ["Layout"]))
}
Test("io collection: a selection applies live only when every part can", _TIOR_SelectionLive)

_TIOR_NotABoolean() {
	for Bad in ["1", 2, 1.5]
		AssertThrows(_ConfigCommitHotstringIntent.Bind("dynamic", "", Bad, "x"), "posture " . Bad)
}
Test("io collection: a bulk selection requires an explicit Boolean", _TIOR_NotABoolean)
