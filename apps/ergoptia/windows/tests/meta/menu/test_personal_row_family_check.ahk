; tests/meta/menu/test_personal_row_family_check.ahk

; ==============================================================================
; MODULE: The « Personnels » Hotstrings Row Follows The Family Rule
; DESCRIPTION:
; Regression personal-family-check: the personal hotstrings row of the
; Hotstrings submenu was ticked only while every personal section was on, so a
; file with one section of two on read « Personnels (12) » unticked beside a
; partly ticked « Autocorrection » that read checked. It is now counted and
; ticked like every other category: its gate open and one hotstring active
; (HS_FamilyChecked), as the macOS and Linux menus draw it.
; ==============================================================================

#Requires AutoHotkey v2.0

; One personal file: « alpha » holds two hotstrings, « beta » one.
; @param On {Array} The sections switched on.
; @param Gates {Map} CategoryEnabled, the two gates of the row.
; @returns {Object} { Checked, Count }: the row's tick and the « (n) » of its label.
_PRFC_Row(On, Gates) {
	global ScriptInformation, Features, CategoryEnabled, ConfigurationFile
	global _ReadPersonalTomlCache, _PersonalExtTree, _FmtCountCache, _PrevDefaultLabel, _TomlUnreadableFiles
	Fixture := _ScopeOwnerFixture(), PersonalPath := Fixture.path . ".personal.toml"
	SavedInfo := ScriptInformation, SavedFeatures := Features, SavedCategories := CategoryEnabled
	SavedConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	SavedCache := _ReadPersonalTomlCache, SavedUnreadable := _TomlUnreadableFiles
	SavedTree := IsSet(_PersonalExtTree) ? _PersonalExtTree : unset
	SavedCounts := IsSet(_FmtCountCache) ? _FmtCountCache : unset
	SavedDefaultLabel := IsSet(_PrevDefaultLabel) ? _PrevDefaultLabel : unset
	State := MasterGateState(), SavedState := State.Clone(), Owned := []
	try {
		Assert(FSWriteDurable(Fixture.path, _CMJFixtureCurrentSource(Chr(0xFEFF) . '[private]`nkeep = "personal-family"`n')))
		Assert(FSWriteDurable(PersonalPath, '[[alpha]]`n"abcd" = { output = "first", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false }`n'
			. '"efgh" = { output = "second", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false }`n'
			. '[[beta]]`n"qwer" = { output = "third", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false }`n'))
		ConfigurationFile := Fixture.path
		ScriptInformation := ScriptInformation.Clone()
		ScriptInformation["PersonalTomlPath"] := PersonalPath
		_ReadPersonalTomlCache := false, _TomlUnreadableFiles := Map()
		_PersonalExtTree := Map(), _FmtCountCache := Map()
		Features := ManifestBuildFeaturesMap()
		for Name in ["alpha", "beta"] {
			_ConfigSeedPersonalHotstring(Features, Name)
			Features["hotstrings"]["personal"][Name]["enabled"] := false
		}
		for Name in On
			Features["hotstrings"]["personal"][Name]["enabled"] := true
		CategoryEnabled := Gates
		; The sections stay on whatever the gates say, so the row itself must read them.
		State["initialized"] := false
		MasterGateInitialize(Features, Map("keys", Map()), (*) => true)
		Rows := _HS_PersonalRows(Fixture.options)
		for Row in Rows
			if Row is Map && Row.Has("submenu") && Row["submenu"] is Menu
				Owned.Push(Row["submenu"])
		AssertEqual(1, Rows.Length, "the personal file draws the one « Personnels » row")
		Label := Rows[1]["label"]
		AssertEqual(1, InStr(Label, GetCategoryTitle("Personal") . " ("), "the row is the « Personnels » one: " . Label)
		AssertTrue(RegExMatch(Label, " \((\d+)\)$", &Count) > 0, "the row names its count: " . Label)
		return { Checked: Rows[1]["checked"] ? true : false, Count: Integer(Count[1]) }
	} finally {
		try _HS_PersonalReleaseMenus(Owned)
		finally {
			ScriptInformation := SavedInfo, Features := SavedFeatures, CategoryEnabled := SavedCategories
			ConfigurationFile := IsSet(SavedConfig) ? SavedConfig : unset
			_ReadPersonalTomlCache := SavedCache, _TomlUnreadableFiles := SavedUnreadable
			_PersonalExtTree := IsSet(SavedTree) ? SavedTree : unset
			_FmtCountCache := IsSet(SavedCounts) ? SavedCounts : unset
			_PrevDefaultLabel := IsSet(SavedDefaultLabel) ? SavedDefaultLabel : unset
			State.Clear()
			for Key, Value in SavedState
				State[Key] := Value
			try FileDelete(PersonalPath)
			_ScopeOwnerCleanup(Fixture)
		}
	}
}

_PRFC_PersonalRowUsesFamilyRule() {
	Open := Map("Hotstrings", true, "Personal", true)
	for Scenario in [
		{ Name: "one section of two on", On: ["alpha"], Gates: Open, Checked: true, Count: 2 },
		{ Name: "every section on", On: ["alpha", "beta"], Gates: Open, Checked: true, Count: 3 },
		{ Name: "no section on", On: [], Gates: Open, Checked: false, Count: 0 },
		{ Name: "its own gate closed", On: ["alpha"], Gates: Map("Hotstrings", true, "Personal", false), Checked: false, Count: 0 },
		{ Name: "the Hotstrings gate closed", On: ["alpha"], Gates: Map("Hotstrings", false, "Personal", true), Checked: false, Count: 0 }] {
		Row := _PRFC_Row(Scenario.On, Scenario.Gates.Clone())
		AssertEqual(Scenario.Count, Row.Count, Scenario.Name . ": the count is gated like every other category")
		AssertEqual(Scenario.Checked, Row.Checked, Scenario.Name . ": the row is ticked by the family rule")
	}
}
Test("hotstring menu: « Personnels » is ticked by the family rule (personal-family-check)",
	_PRFC_PersonalRowUsesFamilyRule)
