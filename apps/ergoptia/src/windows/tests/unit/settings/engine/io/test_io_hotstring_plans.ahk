; tests/unit/settings/engine/io/test_io_hotstring_plans.ahk

; ==============================================================================
; MODULE: Bulk hotstring selections, refusal by refusal
; DESCRIPTION:
; Which sections a bulk selection takes from the menu or from the personal file,
; what the running features hold afterwards, when the driver reloads instead,
; and the sentence each refused selection leaves.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A personal hotstring file declaring Order, active for the time of Body.
_TIHP_WithPersonal(Order, Body) {
	global ScriptInformation
	Path := TestLongTemp() . "\io_plans_personal_" . A_TickCount . "_" . Random(1, 999999) . ".toml"
	List := "", Tables := ""
	for Name in Order {
		List .= (List == "" ? "" : ", ") . '"' . Name . '"'
		Tables .= "[[" . Name . ']]`n"z' . Name . '" = { output = "o", is_word = false, auto_expand = true, '
			. "is_case_sensitive = false, final_result = false }`n"
	}
	FileAppend("[_meta]`nsections_order = [" . List . "]`n`n" . Tables, Path, "UTF-8-RAW")
	ScriptInformation["PersonalTomlPath"] := Path
	try Body.Call()
	finally {
		_PersonalTomlInvalidateCaches(Path)
		FileDelete(Path)
	}
}

_TIHP_Paths(Plan) {
	Text := ""
	for Path in Plan.paths
		Text .= (Text == "" ? "" : ",") . Path
	return Text
}
_TIHP_Refuses(Kind, Selector, Words) =>
	_RCA_Refuses(() => _ConfigBuildHotstringIntentPlan(Kind, Selector, 1), Words)

_TIHP_Case(Name, Body, Gates := unset) {
	Test("io hotstring plan: " . Name, () => _TIOB_With(IsSet(Gates) ? Gates.Clone()
		: Map("Hotstrings", true, "Rolls", true, "SFBsReduction", true), Body))
}





; ======================================
; ======================================
; ======= 2/ Sections of a scope =======
; ======================================
; ======================================

_TIHP_PersonalInventory() {
	_TIHP_WithPersonal(["mine", "-", "Two"], _TIHP_PersonalRows)
}
_TIHP_PersonalRows() {
	AssertEqual("hotstrings.personal.mine,hotstrings.personal.two",
		_TIHP_Paths(_ConfigBuildHotstringIntentPlan("personal", "", 1)), "a separator is no section, even with a table of its own")
	AssertEqual("hotstrings.personal.two", _TIHP_Paths(_ConfigBuildHotstringIntentPlan("personal", ["TWO"], 1)),
		"a section is found whatever its case")
	_TIHP_Refuses("personal", ["mine", "gone"], "A selected personal section is not in the personal file.")
}
_TIHP_Case("the personal file names its own sections", _TIHP_PersonalInventory)

_TIHP_Refusals() {
	global ScriptInformation
	for Path in ["", TestLongTemp() . "\io_plans_absent.toml"] {
		ScriptInformation["PersonalTomlPath"] := Path
		_TIHP_Refuses("personal", "", "Personal hotstring configuration is unavailable.")
	}
	_TIHP_Refuses("bogus", "", "Unknown hotstring scope: bogus")
	_TIHP_Refuses("language", Map("categories", []), "The hotstring scope contains no configurable sections.")
	_TIHP_Refuses("category", "Bogus", "Unknown hotstring category: Bogus")
}
_TIHP_Case("a scope nobody can enumerate is refused by name", _TIHP_Refusals)

_TIHP_MissingFeature() {
	global Features
	Features["hotstrings"].Delete("rolls")
	_TIHP_Refuses("category", "Rolls", "A hotstring scope feature could not be resolved.")
}
_TIHP_Case("a section the settings do not hold is refused", _TIHP_MissingFeature)

_TIHP_UnknownGate() => _TIHP_Refuses("category", "Rolls", "Unknown category gate: Rolls")
_TIHP_Case("a category without a gate is refused", _TIHP_UnknownGate, Map("Hotstrings", true))

; A category whose sections an extension draws all: its gate still flips, so the
; running features must hold it.
_TIHP_GateWithoutState() {
	global Features
	MasterGateInitialize(Features, Map("keys", Map()), IsCategoryGated)
	Features["hotstrings"].Delete("sfbs_reduction")
	Pack := Map("id", "fixture", "categories", [Map("v1", "Rolls"), Map("v1", "SFBsReduction")])
	Bound := Map()
	for Entry in ManifestFeaturesForSection("hotstrings.sfbs_reduction")
		Bound[StrLower(StrSplit(Entry["path"], ".")[3])] := true
	_TICA_Watch(HotstringsBoundSections, (Count, Category) => { answer: Category == "Rolls" ? Map() : Bound },
		() => _TIHP_Refuses("language", Pack, "Unknown hotstring category state: SFBsReduction"))
}
_TIHP_Case("a gate over features the driver does not run is refused", _TIHP_GateWithoutState,
	Map("Hotstrings", true, "Rolls", true, "SFBsReduction", false))





; ======================================
; ======================================
; ======= 3/ What then runs live =======
; ======================================
; ======================================

_TIHP_ExistingSections() {
	global Features, CategoryEnabled
	Features["hotstrings"].Delete("personal")
	Gates := CategoryEnabled
	Path := _HS_CategoryOwnSectionPaths("Rolls")[1], Name := StrSplit(Path, ".")[3]
	for On in [1, 0] {
		Plan := _ConfigBuildHotstringIntentPlan("category", "Rolls", On)
		Plan.publish.Call()
		AssertEqual(On, Features["hotstrings"]["rolls"][Name]["enabled"])
		if On {
			AssertEqual(Plan.paths.Length, Plan.updates.Length, "a gate already open is not written again")
			AssertTrue(CategoryEnabled == Gates, "nor published again")
		}
	}
	AssertFalse(Features["hotstrings"].Has("personal"), "a selection adds no other section")
}
_TIHP_Case("a selected category runs, and nothing else changes", _TIHP_ExistingSections)

_TIHP_NewSection() {
	global Features
	Personal := Features["hotstrings"]["personal"] := Map("old", Map("enabled", true))
	_TIHP_WithPersonal(["mine"], () => _ConfigBuildHotstringIntentPlan("personal", "", 1).publish.Call())
	AssertTrue(Features["hotstrings"]["personal"] == Personal, "the running sections stay the same object")
	AssertEqual(1, Personal["mine"]["enabled"])
	AssertEqual(1, Personal["old"]["enabled"])
}
_TIHP_Case("a new personal section joins the running ones", _TIHP_NewSection)

_TIHP_StagedProperty() {
	Tree := Map("hotstrings", Map("rolls", Map("hc", Map("enabled", true, "time_activation_seconds", 0.5))))
	Rows := []
	Log := _TIFW_Logged(() => AssertEqual(1, _ConfigStageFeatureEntries(Tree, [
		Map("path", "hotstrings.rolls.hc", "prop", "time_activation_seconds", "value", 0.75),
		Map("path", "hotstrings.rolls.gone", "value", 1)], Rows)))
	AssertEqual(0.75, Tree["hotstrings"]["rolls"]["hc"]["time_activation_seconds"])
	AssertEqual(1, Tree["hotstrings"]["rolls"]["hc"]["enabled"], "a named property changes alone")
	AssertEqual("time_activation_seconds", Rows[1].Key)
	AssertContains(Log, "Could not stage unresolved feature path 'hotstrings.rolls.gone'.")
}
Test("io hotstring plan: a named property is staged alone, an unknown path is logged", _TIHP_StagedProperty)





; ==================================
; ==================================
; ======= 4/ The menu's rows =======
; ==================================
; ==================================

; Each bulk row, refused by its writer: the log names the row the user clicked.
_TIHP_RefusedRows() {
	_TIHP_WithPersonal(["mine"], _TIHP_RefusedRowsBody)
}
_TIHP_RefusedRowsBody() {
	global ConfigurationFile
	Saved := ConfigurationFile, Path := _TIOC_File()
	ConfigurationFile := Path . ".config"
	AssertEqual("absent", ConfigMigrateBoot(ConfigurationFile)["status"])
	Options := Map("writer", (*) => 0, "notify", (*) => 0)
	Pack := Map("id", "fixture", "categories", [Map("v1", "Rolls")])
	try {
		for Row in [[() => ToggleCategoryAllSections("Rolls", 1, Options), "the 'Rolls' section toggle"],
				[() => ToggleDynamicAllSections(1, Options), "the dynamic-hotstring section toggle"],
				[() => ToggleLanguageAllSections(Pack, 1, Options), "the 'fixture' language toggle"],
				[() => HS_TogglePersonalAllSections(1, Options), "the personal-hotstring section toggle"],
				[() => HS_EnableNewPersonalSections(["mine"], Options), "the new personal-hotstring section"]] {
			Toggle := Row[1]
			Log := _TIFW_Logged(() => AssertEqual(0, Toggle.Call()))
			AssertContains(Log, "Could not persist " . Row[2] . ": the configuration writer refused")
		}
	} finally {
		ConfigurationFile := Saved
		FileDelete(Path)
	}
	_RCA_Refuses(() => HS_EnableNewPersonalSections([]), "New personal sections are required.")
	_RCA_Refuses(() => _ConfigCommitHotstringIntent("dynamic", "", "1", "x"),
		"A hotstring selection requires an explicit Boolean posture.")
}
_TIHP_Case("a refused bulk row is named after what was clicked", _TIHP_RefusedRows)

; With no option given, the driver's own writer and rebuild serve the row.
_TIHP_LiveOrReload(Path) {
	Rebuilt := [], Done := (*) => (Rebuilt.Push(1), { answer: "rebuilt" })
	Log := _TICA_Watch(RebuildHotstringsLive, Done, () => _TIFW_Logged(() =>
		AssertEqual("rebuilt", _ConfigCommitHotstringIntent("category", "Rolls", 1, "the rolls"))))
	AssertEqual(1, Rebuilt.Length)
	AssertContains(Log, "Hotstring selection (the rolls) of " . _HS_CategoryOwnSectionPaths("Rolls").Length
		. " section(s) applied in-process.")
	AssertContains(FSReadUtf8Exact(Path), "[hotstrings.rolls")
	; A category no live rebuild covers leaves the reload as its only owner.
	Asked := [], Options := Map("reload", () => (Asked.Push("reload"), "reloaded"),
		"live", () => (Asked.Push("live"), "live"))
	Log := _TICA_Watch(_MG_LoadSubCategories, (*) => { answer: Map() },
		() => _TIFW_Logged(() => AssertEqual("reloaded", ToggleCategoryAllSections("Rolls", 0, Options))))
	AssertEqual(1, Asked.Length)
	AssertFalse(InStr(Log, "applied in-process"))
}
_TIHP_Case("a selection applies in place, or reloads when it cannot",
	() => _CFGFS_DurableDebtFixture(_TIHP_LiveOrReload))
