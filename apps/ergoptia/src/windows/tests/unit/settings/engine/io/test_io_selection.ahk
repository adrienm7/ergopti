; tests/unit/settings/engine/io/test_io_selection.ahk

; ==============================================================================
; MODULE: Bulk selections and full-save rows
; DESCRIPTION:
; What the running features hold after a bulk hotstring selection, when a
; category switch must reload, and which rows a full save still collects.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A private feature tree with every category gate given, restored afterwards.
_TIOB_With(Gates, Body) {
	global Features, CategoryEnabled, _LegacyTopCategoryMap, ScriptInformation, _ReadPersonalTomlCache
	Saved := Map("features", Features, "gates", CategoryEnabled, "cache", _ReadPersonalTomlCache,
		"personal", ScriptInformation.Get("PersonalTomlPath", ""))
	SavedLegacy := IsSet(_LegacyTopCategoryMap) ? _LegacyTopCategoryMap : unset
	State := MasterGateState(), SavedState := State.Clone()
	try {
		State["initialized"] := false
		_LegacyTopCategoryMap := Map("Rolls", "hotstrings.rolls", "SFBsReduction", "hotstrings.sfbs_reduction")
		Features := ManifestBuildFeaturesMap()
		CategoryEnabled := Gates
		Body.Call()
	} finally {
		Features := Saved["features"], CategoryEnabled := Saved["gates"]
		ScriptInformation["PersonalTomlPath"] := Saved["personal"]
		_ReadPersonalTomlCache := Saved["cache"]
		_LegacyTopCategoryMap := IsSet(SavedLegacy) ? SavedLegacy : unset
		State.Clear()
		for Key, Value in SavedState
			State[Key] := Value
	}
}

; The collected rows of one path, without a feature tree. The AI menu counts as not
; loaded yet: a case before that opened it leaves it loaded over the short state of the
; suite, whose missing keys the collection refuses.
_TIOB_Rows(Section, Key) {
	global _LLM_Menu_Loaded
	Loaded := _LLM_Menu_Loaded
	_LLM_Menu_Loaded := false
	Found := []
	try {
		for Row in _ConfigCollectFullSaveUpdates(false) {
			if Row.Section == Section && Row.Key == Key
				Found.Push(Row)
		}
	} finally _LLM_Menu_Loaded := Loaded
	return Found
}





; =======================================
; =======================================
; ======= 2/ Hotstring selections =======
; =======================================
; =======================================

_TIOB_LanguageOpensEveryGate() {
	global CategoryEnabled
	Pack := Map("id", "fixture", "categories", [Map("v1", "Rolls"), Map("v1", "SFBsReduction")])
	Plan := _ConfigBuildHotstringIntentPlan("language", Pack, 1)
	Plan.publish.Call()
	AssertEqual(1, CategoryEnabled["Rolls"], "the first category of the pack stays open")
	AssertEqual(1, CategoryEnabled["SFBsReduction"])
}
Test("io selection: a language switch opens all of its category gates",
	_TIOB_With.Bind(Map("Hotstrings", true, "Rolls", false, "SFBsReduction", false),
		_TIOB_LanguageOpensEveryGate))

_TIOB_ClosedGateSilencesExtensionSections() {
	global Features
	; A section the category's own submenu does not draw, as an extension adds.
	Features["hotstrings"]["rolls"]["from_an_extension"] := Map("enabled", true)
	Plan := _ConfigBuildHotstringIntentPlan("category", "Rolls", 0)
	Plan.publish.Call()
	AssertFalse(Features["hotstrings"]["rolls"]["from_an_extension"]["enabled"],
		"a closed category runs none of its sections")
}
Test("io selection: closing a category silences the sections drawn elsewhere",
	_TIOB_With.Bind(Map("Hotstrings", true, "Rolls", true), _TIOB_ClosedGateSilencesExtensionSections))

; The rows of one plan that name a category switch, as « key=value ».
_TIOB_GateRows(Plan) {
	Rows := ""
	for Row in Plan.updates {
		if Row.Section == "category_enabled"
			Rows .= (Rows == "" ? "" : " ") . Row.Key . "=" . (Row.HasOwnProp("Value") ? Row.Value : "default")
	}
	return Rows
}

; A choice among the dynamic hotstrings must not rewrite the master switch the user
; turned off, and a category switch must save itself: a lost row reopens at restart.
_TIOB_OnlyTheChosenGateIsSaved() {
	AssertEqual("", _TIOB_GateRows(_ConfigBuildHotstringIntentPlan("dynamic", "", 1)))
	AssertEqual("rolls=1", _TIOB_GateRows(_ConfigBuildCategoryIntentPlan("Rolls", true)))
	AssertEqual("hotstrings=1", _TIOB_GateRows(_ConfigBuildCategoryIntentPlan("Hotstrings", true)))
}
Test("io selection: a switch saves its own category and no other",
	_TIOB_With.Bind(Map("Hotstrings", false, "Rolls", true), _TIOB_OnlyTheChosenGateIsSaved))

_TIOB_MissingRuntimeSectionIsNamed() {
	global Features
	State := MasterGateState()
	MasterGateInitialize(Features, Map("keys", Map()), IsCategoryGated)
	Name := ""
	for Path in _HS_CategoryOwnSectionPaths("Rolls") {
		Name := StrSplit(Path, ".")[3]
		break
	}
	Features["hotstrings"]["rolls"].Delete(Name)
	Caught := ""
	try _ConfigBuildHotstringIntentPlan("category", "Rolls", 1)
	catch Error as Err
		Caught := Err.Message
	AssertContains(Caught, "A hotstring runtime path could not be resolved: hotstrings.rolls." . Name)
}
Test("io selection: a section the runtime does not hold is named",
	_TIOB_With.Bind(Map("Hotstrings", true, "Rolls", true), _TIOB_MissingRuntimeSectionIsNamed))

_TIOB_FirstPersonalSectionGoesLive() {
	global Features, ScriptInformation
	Path := TestLongTemp() . "\io_selection_personal_" . A_TickCount . ".toml"
	FileAppend('[_meta]`nsections_order = ["mine"]`n`n[[mine]]`n"zz" = { output = "o", is_word = false, '
		. "auto_expand = true, is_case_sensitive = false, final_result = false }`n", Path, "UTF-8-RAW")
	try {
		ScriptInformation["PersonalTomlPath"] := Path
		if Features["hotstrings"].Has("personal")
			Features["hotstrings"].Delete("personal")
		Plan := _ConfigBuildHotstringIntentPlan("personal", "", 1)
		Plan.publish.Call()
		AssertTrue(Features["hotstrings"]["personal"]["mine"]["enabled"],
			"the first personal section runs without a restart")
	} finally {
		_PersonalTomlInvalidateCaches(Path)
		FileDelete(Path)
	}
}
Test("io selection: the first personal section of a session goes live",
	_TIOB_With.Bind(Map("Hotstrings", true), _TIOB_FirstPersonalSectionGoesLive))





; ==================================
; ==================================
; ======= 3/ Category switch =======
; ==================================
; ==================================

_TIOB_StuckSlotReloads() {
	global KeyboardShortcutAssignments
	Slot := "primary_shift_v"
	Bindings := _KeyboardShortcutBindings()
	SavedBinding := Bindings.Get(Slot, 0)
	SavedAssignments := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	Rebuilds := []
	try {
		KeyboardShortcutAssignments := Map(Slot, "tab_next")
		; A handle the registrar does not know: the slot cannot follow the gate.
		_KeyboardShortcutRecordBinding(Slot, "handle", "io-selection-no-such-handle")
		Before := _MLA_ReloadCount()
		Log := _TIOC_Logged(() => ToggleCategoryAllFeatures("Shortcuts", true, (*) => true, (*) => 0, 0,
			() => (Rebuilds.Push(1), 1)))
		AssertEqual(Before + 1, _MLA_ReloadCount(), "a slot that cannot follow leaves the reload")
		AssertEqual(0, Rebuilds.Length)
		AssertContains(Log, "its keyboard slots could not follow live: reloading.")
	} finally {
		KeyboardShortcutAssignments := IsSet(SavedAssignments) ? SavedAssignments : unset
		if SavedBinding is Map
			Bindings[Slot] := SavedBinding
		else
			Bindings.Delete(Slot)
	}
}
Test("io selection: a Shortcuts switch a slot cannot follow reloads",
	_A1_WithDesiredFixture.Bind(_TIOB_StuckSlotReloads))





; =================================
; =================================
; ======= 4/ Full-save rows =======
; =================================
; =================================

_TIOB_NoFeatureTreeStillCollects() {
	AssertEqual(1, _TIOB_Rows("script", "locale").Length, "the script rows are collected")
	AssertEqual(0, _TIOB_Rows(ConfigLeaf._META, "schema_version").Length,
		"without a feature tree nothing claims a schema version")
}
Test("io selection: rows are collected before the feature tree exists", _TIOB_NoFeatureTreeStillCollects)

; « Ù » is another key than the « ù » an AZERTY layout gives by default.
_TIOB_MagicKeyOfAnotherCaseIsSaved() {
	global ScriptInformation, _IniCache
	Saved := ScriptInformation, SavedCache := IsSet(_IniCache) ? _IniCache : unset
	try {
		_IniCache := Map()
		ScriptInformation := Saved.Clone()
		ScriptInformation["MagicKeyDefault"] := "ù"
		ScriptInformation["MagicKey"] := "ù"
		AssertEqual(0, _TIOB_Rows("hotstrings", ConfigLeaf.TRIGGER_CHAR).Length, "the layout's own key stays unwritten")
		ScriptInformation["MagicKey"] := "Ù"
		Rows := _TIOB_Rows("hotstrings", ConfigLeaf.TRIGGER_CHAR)
		AssertEqual(1, Rows.Length, "the same letter in the other case is the user's choice")
		AssertTrue(Rows[1].Value == "Ù", "written as it was chosen")
	} finally {
		ScriptInformation := Saved
		_IniCache := IsSet(SavedCache) ? SavedCache : unset
	}
}
Test("io selection: a magic key that differs from its default by its case is saved (magic-key-case)",
	_TIOB_MagicKeyOfAnotherCaseIsSaved)

_TIOB_TrayReadoutIsSaved() {
	Saved := WPMTrayReadout.running
	Default := ManifestDefaultFor("metrics." . ConfigLeaf.WPM_MENUBAR_VISIBLE)
	try {
		WPMTrayReadout.running := !Default
		Rows := _TIOB_Rows("metrics", ConfigLeaf.WPM_MENUBAR_VISIBLE)
		AssertEqual(1, Rows.Length)
		AssertEqual(!Default, Rows[1].Value)
	} finally WPMTrayReadout.running := Saved
}
Test("io selection: a full save keeps the tray speed readout", _TIOB_TrayReadoutIsSaved)

_TIOB_UpdateIntervalIsSaved() {
	global UPDATER_CHECK_INTERVAL, UPDATER_INI_SECTION, UPDATER_INI_INTERVAL_KEY
	Saved := IsSet(UPDATER_CHECK_INTERVAL) ? UPDATER_CHECK_INTERVAL : unset
	try {
		UPDATER_CHECK_INTERVAL := 12345
		Rows := _TIOB_Rows(UPDATER_INI_SECTION, UPDATER_INI_INTERVAL_KEY)
		AssertEqual(1, Rows.Length)
		AssertEqual(12345, Rows[1].Value)
	} finally UPDATER_CHECK_INTERVAL := IsSet(Saved) ? Saved : unset
}
Test("io selection: a full save keeps the update check interval", _TIOB_UpdateIntervalIsSaved)

_TIOB_AdmissionIsCounted() {
	Counts := _PerfCountersOwner().Counts
	Before := Counts.Get("config_io.schema_entry_admitted", 0)
	AssertTrue(_ConfigSchemaEntryAdmitted(TestLongTemp() . "\io_selection_other.toml"))
	AssertEqual(Before + 1, Counts.Get("config_io.schema_entry_admitted", 0),
		"the boot performance report counts each admission")
}
Test("io selection: each schema admission is counted", _TIOB_AdmissionIsCounted)
