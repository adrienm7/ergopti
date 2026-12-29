; tests/unit/menu/builder/test_menu_engine_rows.ahk

; ==============================================================================
; MODULE: Tray Menu Engine Rows and Switches
; DESCRIPTION:
; The feature rows, letter pickers, titles and the switch dispatcher of
; menu/ui/builder/engine.ahk: what each row shows, what its click stores and
; which follow-up (live rebuild, hotstring registration or reload) it asks.
;
; FEATURES & RATIONALE:
; 1. Switches are clicked over a configuration fixture; a refused write is made
;    by pointing the configuration at a folder.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Harness ==========
; =============================
; =============================

; Runs Body over a live configuration fixture with every rebuild only queued.
_TMER_Live(Body, Source := "") {
	global _TrayRootActive, _TrayRootRequestedGeneration, _HSLR_Active, _HSLR_RequestedGeneration, _TrayTitleCache
	SavedActive := _TrayRootActive, SavedGeneration := _TrayRootRequestedGeneration
	SavedLive := _HSLR_Active, SavedLiveGeneration := _HSLR_RequestedGeneration
	SavedTitles := _TrayTitleCache
	try {
		_TrayRootActive := true, _HSLR_Active := true, _TrayTitleCache := Map()
		_HSCS_WithLiveConfig(Source, Map("Hotstrings", true, "Layout", true, "Shortcuts", true),
			(Fixture, *) => Body.Call(Fixture))
	} finally {
		_TrayRootActive := SavedActive, _TrayRootRequestedGeneration := SavedGeneration
		_HSLR_Active := SavedLive, _HSLR_RequestedGeneration := SavedLiveGeneration
		_TrayTitleCache := SavedTitles
	}
}

_TMER_Reloads() {
	global _Stub_SentText
	Count := 0
	for Entry in _Stub_SentText
		if IsObject(Entry) && Entry.HasOwnProp("kind") && Entry.kind == "reload_preserving_suspend"
			Count += 1
	return Count
}





; =================================
; =================================
; ======= 2/ Feature rows =========
; =================================
; =================================

_TMER_ManifestRow(Fixture) {
	Path := ConfigKey.LAYOUT_EMULATE_TOP_ROW
	Entry := ManifestFindEntryByPath(Path)
	Before := MenuFeatureRowChecked(Path)
	Row := MenuRowFromManifest(Entry, "Layout")
	AssertContains(Row["label"], MenuLabelFromManifestEntry(Entry))
	AssertEqual(Before, Row["checked"], "the row shows the switch")
	AssertFalse(Row.Has("disabled"))
	Row["action"].Call()
	AssertEqual(!Before, MenuFeatureRowChecked(Path), "the click toggles that switch")
	AssertEqual(!Before, Row["checked_fn"].Call(), "a late click reads the live tick")
	Target := Menu()
	MenuAddItemFromManifest(Target, Entry, "Layout")
	AssertEqual(1, TrayMenuItemCount(Target))
	AssertEqual(!Before, _CTC_IsChecked(Target, 0))
	Missing := Map("path", "layout.no_such_switch", "id", "no_such_switch", "section", "layout")
	AssertEqual("", MenuRowFromManifest(Missing, "Layout"), "a feature that does not resolve has no row")
	MenuAddItemFromManifest(Target, Missing, "Layout")
	AssertEqual(1, TrayMenuItemCount(Target), "nothing is added for it")
	_CTC_ReleaseMenu(Target)
}
Test("menu engine rows: a manifest row shows and toggles its switch", _TMER_Live.Bind(_TMER_ManifestRow))

_TMER_LabelRow(Fixture) {
	Path := ConfigKey.LAYOUT_EMULATE_HOME_ROW
	Before := MenuFeatureRowChecked(Path)
	Row := MenuRowWithLabel(Path, "My label", "Layout")
	AssertEqual("My label", Row["label"])
	AssertEqual(Before, Row["checked"])
	Row["action"].Call()
	AssertEqual(!Before, MenuFeatureRowChecked(Path))
	AssertEqual(!Before, Row["checked_fn"].Call())
	Target := Menu()
	MenuAddItemWithLabel(Target, Path, "My label", "Layout")
	AssertEqual(1, TrayMenuItemCount(Target))
	AssertEqual("My label", _CTC_LabelAt(Target, 0))
	AssertEqual("", MenuRowWithLabel("shortcuts.personal.no_such_part", "x", "Shortcuts"))
	MenuAddItemWithLabel(Target, "shortcuts.personal.no_such_part", "x", "Shortcuts")
	AssertEqual(1, TrayMenuItemCount(Target))
	_CTC_ReleaseMenu(Target)
}
Test("menu engine rows: a labelled row shows and toggles its switch", _TMER_Live.Bind(_TMER_LabelRow))

; With another layout emulated, a row only the default layout has is greyed and
; says why.
_TMER_Superseded(Fixture) {
	global Features
	Entry := 0
	for Candidate in ManifestFeaturesForSection("layout")
		if Candidate.Get("superseded_reason_key", "") != "" && Candidate["id"] == ConfigLeaf.ERGOPTI_VARIANT
			Entry := Candidate
	if !Entry
		for Candidate in ManifestFeaturesForSection("shortcuts")
			if Candidate.Get("superseded_reason_key", "") != ""
				Entry := Candidate
	Assert(Entry is Map, "the manifest declares a superseded switch")
	Features["layout"][ConfigLeaf.EMULATED_LAYOUT] := "ergol"
	Row := MenuRowFromManifest(Entry, "Layout")
	Reason := LayoutSupersededReason(Entry)
	Assert(Reason != "", "the emulation supersedes it")
	AssertTrue(Row.Get("disabled", false), "the superseded row is greyed")
	AssertContains(Row["label"], " (" . t(Reason) . ")", "and says why")
}
Test("menu engine rows: a superseded switch is greyed with its reason", _TMER_Live.Bind(_TMER_Superseded))





; ================================
; ================================
; ======= 3/ Letter rows =========
; ================================
; ================================

_TMER_Picker(Fixture) {
	global Features, _TrayTitleCache, _MenuDispatchCallbacks
	Path := "shortcuts.e_grave"
	Host := Menu()
	try {
		for Letter in ["", "k"] {
			Assert(WriteFeatureV2(Features, Path . ".letter", Letter) || Letter == "")
			Features["shortcuts"]["e_grave"]["letter"] := Letter
			_TrayTitleCache := Map()
			Host.Delete()
			MenuAddLetterPicker(Host, Path, "Shortcuts")
			AssertEqual(1, TrayMenuItemCount(Host))
			AssertEqual(GetMenuTitleByPath(Path), _CTC_LabelAt(Host, 0))
			AssertEqual(Letter != "", _CTC_IsChecked(Host, 0), "the parent is ticked while a letter is picked")
			Letters := MenuFromHandle(DllCall("GetSubMenu", "ptr", Host.Handle, "int", 0, "ptr"))
			AssertEqual(28, TrayMenuItemCount(Letters), "the default, a separator and 26 letters")
			AssertEqual("A", _CTC_LabelAt(Letters, 2))
			AssertEqual("Z", _CTC_LabelAt(Letters, 27))
			Ticked := []
			loop 28
				if _CTC_IsChecked(Letters, A_Index - 1)
					Ticked.Push(A_Index - 1)
			AssertEqual(1, Ticked.Length, "one choice is ticked")
			AssertEqual(Letter == "" ? 0 : 12, Ticked[1], "the current one")
			Default := AccentedShortcutEmulatedLayoutLetter("e_grave")
			AssertEqual(Default == "" ? t("menu.shortcuts.accented_layout_default")
				: StrReplace(t("menu.shortcuts.accented_layout_default_letter"), "{1}", StrUpper(Default)),
				_CTC_LabelAt(Letters, 0))
		}
		_MenuDispatchCallbacks[DllCall("GetMenuItemID", "ptr", Letters.Handle, "int", 4, "uint")].Call()
		AssertEqual("c", AccentedShortcutTargetLetter("e_grave"), "a letter row picks its own letter")
		_MenuDispatchCallbacks[DllCall("GetMenuItemID", "ptr", Letters.Handle, "int", 0, "uint")].Call()
		AssertEqual("", AccentedShortcutTargetLetter("e_grave"), "the default row unsets it")
		Host.Delete()
		MenuAddLetterPicker(Host, "shortcuts.no_such_key", "Shortcuts")
		AssertEqual(0, TrayMenuItemCount(Host), "an unresolved path adds no picker")
	} finally _CTC_ReleaseMenu(Host)
}
Test("menu engine rows: the letter picker ticks, picks and unsets", _TMER_Live.Bind(_TMER_Picker))

_TMER_LetterWrites(Fixture) {
	global ConfigurationFile, _TrayTitleCache
	Path := "shortcuts.e_grave"
	Rebuilds := []
	Rebuild() {
		Rebuilds.Push(1)
		return 1
	}
	_TrayTitleCache[Path] := "stale"
	_TrayTitleCache["other"] := "kept"
	AssertTrue(SetFeatureLetter(Path, "q", Rebuild))
	AssertFalse(_TrayTitleCache.Has(Path), "the renamed row's title is read again")
	AssertEqual("kept", _TrayTitleCache["other"])
	AssertEqual(1, Rebuilds.Length)
	MenuTitlesForget()
	AssertFalse(_TrayTitleCache.Has("other"), "every title is forgotten")
	Good := ConfigurationFile
	ConfigurationFile := Fixture.directory
	try {
		AssertFalse(SetFeatureLetter(Path, "w", Rebuild), "a refused write is reported")
		AssertFalse(SetFeatureLetterDefault(Path, Rebuild))
	} finally ConfigurationFile := Good
	AssertEqual("q", AccentedShortcutTargetLetter("e_grave"), "and changes nothing")
	AssertEqual(1, Rebuilds.Length, "nothing is rebuilt for it")
}
Test("menu engine rows: a refused letter write changes nothing", _TMER_Live.Bind(_TMER_LetterWrites))

_TMER_Titles(Fixture) {
	global Features
	Entry := ManifestFindEntryByPath(ConfigKey.LAYOUT_EMULATE_TOP_ROW)
	AssertEqual(MenuLabelFromManifestEntry(Entry), GetMenuTitleByPath(ConfigKey.LAYOUT_EMULATE_TOP_ROW))
	AssertEqual("nothing.at.all", GetMenuTitleByPath("nothing.at.all"), "an unknown path names itself")
	Features["shortcuts"]["e_grave"]["letter"] := "m"
	Picked := GetMenuTitleByPath("shortcuts.e_grave")
	AssertEqual("M", SubStr(Picked, -1), "the title ends with the picked letter")
	Features["shortcuts"]["e_grave"]["letter"] := "n"
	AssertEqual(Picked, GetMenuTitleByPath("shortcuts.e_grave"), "a title is read once")
	MenuTitlesForget()
	AssertEqual("N", SubStr(GetMenuTitleByPath("shortcuts.e_grave"), -1))
}
Test("menu engine rows: titles carry the letter and are cached until forgotten", _TMER_Live.Bind(_TMER_Titles))

; The dynamic count reads the personal values: none, with a fresh cache.
_TMER_Substitutions() {
	global _TomlCountCache, PersonalInformation
	SavedCache := _TomlCountCache
	Saved := IsSet(PersonalInformation) ? PersonalInformation : unset
	try {
		_TomlCountCache := Map()
		PersonalInformation := Map("phone_number", "", "phone_number_clean", "",
			"social_security_number", "", "iban", "")
		_TMER_AssertSubstitutions()
	} finally {
		_TomlCountCache := SavedCache
		PersonalInformation := IsSet(Saved) ? Saved : unset
	}
}

_TMER_AssertSubstitutions() {
	AssertEqual("D " . _DateLongFr(), StrReplace(_ApplyMenuLabelDynamicSubstitutions("D {date}",
		ConfigKey.HOTSTRINGS_DYNAMIC_DATE_LONG_FR), " (" . CountDynamicSection("date_long_fr") . ")"),
		"the long French date")
	for Pack in HotstringsLanguageCategories() {
		for Cat in Pack["categories"] {
			Group := Cat["v2"]
			if !HotstringsIsLanguageGroup(Group)
				continue
			for Section in ReadTomlSectionsOrder(Cat["v1"], HotstringsBundledTomlPath(Cat["v1"])) {
				N := Section == "-" ? 0 : CountTomlSection(Group, Section)
				if N == 0
					continue
				AssertEqual("L (" . N . ")", _ApplyMenuLabelDynamicSubstitutions("L",
					"hotstrings." . Group . "." . Section), "a language section carries its count")
				AssertEqual("L", _ApplyMenuLabelDynamicSubstitutions("L",
					"hotstrings." . Group . ".no_such_section"), "no entry, no count")
				return
			}
		}
	}
	Assert(false, "a language pack ships a counted section")
}
Test("menu engine rows: the long date and a language section's count", _TMER_Substitutions)





; =====================================
; =====================================
; ======= 4/ The switch owner =========
; =====================================
; =====================================

_TMER_ToggleFollowUps(Fixture) {
	global ConfigurationFile, Features, _PersonalShortcutsRegistry
	Rebuilds := [], Emulations := []
	Rebuild() {
		Rebuilds.Push(1)
		return 1
	}
	Follow(Answer) {
		Emulations.Push(1)
		return Answer
	}
	Base := ConfigKey.LAYOUT_ERGOPTI_BASE
	Reloads := _TMER_Reloads()
	ToggleFeatureV2(Base, "", Rebuild, Follow.Bind(true))
	AssertEqual(1, Emulations.Length, "the emulation switch turns its hotkeys on or off")
	AssertEqual(1, Rebuilds.Length, "then the tray follows live")
	AssertEqual(Reloads, _TMER_Reloads())
	ToggleFeatureV2(Base, "", Rebuild, Follow.Bind(false))
	AssertEqual(Reloads + 1, _TMER_Reloads(), "hotkeys that cannot follow leave the reload")
	AssertEqual(1, Rebuilds.Length)
	ToggleFeatureV2(ConfigKey.LAYOUT_EMULATE_TOP_ROW, "", Rebuild, Follow.Bind(true))
	AssertEqual(2, Emulations.Length, "another switch leaves the emulation alone")
	AssertEqual(2, Rebuilds.Length)
	Personal := "shortcuts.personal.probe"
	SavedRegistry := IsSet(_PersonalShortcutsRegistry) ? _PersonalShortcutsRegistry : unset
	_PersonalShortcutsRegistry := Map("__Order", [])
	try {
		RegisterPersonalFeature("probe")
		ToggleFeatureV2(Personal, "probe", Rebuild, Follow.Bind(true))
		AssertTrue(MenuFeatureRowChecked(Personal), "the personal part is stored on")
		AssertEqual(Reloads + 2, _TMER_Reloads(), "a switch read once at boot reloads")
		AssertEqual(2, Rebuilds.Length)
	} finally _PersonalShortcutsRegistry := IsSet(SavedRegistry) ? SavedRegistry : unset
	Before := MenuFeatureRowChecked(ConfigKey.LAYOUT_EMULATE_TOP_ROW)
	Good := ConfigurationFile
	ConfigurationFile := Fixture.directory
	try AssertFalse(ToggleFeatureV2(ConfigKey.LAYOUT_EMULATE_TOP_ROW, "x", Rebuild), "a refused write is reported")
	finally ConfigurationFile := Good
	AssertEqual(Before, MenuFeatureRowChecked(ConfigKey.LAYOUT_EMULATE_TOP_ROW))
	AssertEqual(2, Rebuilds.Length)
}
Test("menu engine rows: a switch is applied live, or reloads", _TMER_Live.Bind(_TMER_ToggleFollowUps))

_TMER_HotstringSwitch(Fixture) {
	global ConfigurationFile, _HSLR_RequestedGeneration
	Path := "hotstrings.rolls.hc"
	Before := MenuFeatureRowChecked(Path)
	Generation := _HSLR_RequestedGeneration
	AssertTrue(ToggleFeatureV2(Path, "label"))
	AssertEqual(!Before, MenuFeatureRowChecked(Path))
	AssertEqual(Generation + 1, _HSLR_RequestedGeneration, "the hotstrings are registered again")
	Good := ConfigurationFile
	ConfigurationFile := Fixture.directory
	try AssertFalse(ToggleFeatureV2(Path, "label"), "a refused write is reported")
	finally ConfigurationFile := Good
	AssertEqual(!Before, MenuFeatureRowChecked(Path))
	AssertEqual(Generation + 1, _HSLR_RequestedGeneration, "nothing is registered again for it")
	for Unhandled in [ConfigKey.LAYOUT_EMULATE_TOP_ROW, "layout.a.b", "hotstrings.enabled"]
		AssertFalse(_HS_TryLiveToggleV2(Unhandled).handled, Unhandled . " is no hotstring section")
}
Test("menu engine rows: a hotstring section switches live", _TMER_Live.Bind(_TMER_HotstringSwitch))

_TMER_PausedSwitches(Fixture) {
	global _HSLR_RequestedGeneration
	Generation := _HSLR_RequestedGeneration
	Suspend(true)
	try {
		for Path in [ConfigKey.HOTSTRINGS_DICTIONARY_AUTOCORRECT, ConfigKey.HOTSTRINGS_DICTIONARY_COMPLETION,
				ConfigKey.HOTSTRINGS_DICTIONARY_LEARN, ConfigKey.HOTSTRINGS_TYPOGRAPHY . ".enabled", ConfigKey.HOTSTRINGS_DYNAMIC_USER_CODE] {
			Result := _HS_TryLiveToggleV2(Path)
			AssertTrue(Result.handled && !Result.ok && Result.paused, Path . " waits for the resume")
			AssertFalse(ToggleFeatureV2(Path, "label"), Path)
		}
	} finally Suspend(false)
	AssertEqual(Generation, _HSLR_RequestedGeneration)
}
Test("menu engine rows: the switches that wait for the resume refuse while paused",
	_TMER_Live.Bind(_TMER_PausedSwitches))

_TMER_ProgrammableGatedOff(Fixture) {
	global CategoryEnabled
	CategoryEnabled := Map("Hotstrings", false)
	State := MasterGateState()
	State["initialized"] := false
	MasterGateInitialize(Features, Map("keys", Map()), IsCategoryGated)
	Result := _HS_ToggleProgrammableHotstrings(ConfigKey.HOTSTRINGS_DYNAMIC_USER_CODE)
	AssertTrue(Result.handled && !Result.ok, "with the hotstrings off the programmable ones stay as stored")
	AssertFalse(Result.HasOwnProp("paused"))
}
Test("menu engine rows: programmable hotstrings need the Hotstrings category",
	_TMER_Live.Bind(_TMER_ProgrammableGatedOff))

; A dynamic family switched on while the dynamic master is off turns the master
; on with it; switching it off leaves the master alone.
_TMER_DynamicMaster(Fixture) {
	global Features
	Family := "hotstrings.dynamic.date"
	Master := ConfigKey.HOTSTRINGS_DYNAMIC_ENABLED
	Assert(WriteFeatureV2(Features, Master, false))
	Assert(WriteFeatureV2(Features, Family, false))
	AssertTrue(_HS_WriteHotstringFamily(Family, true))
	AssertTrue(ReadFeatureStateV2(Master)["enabled"], "the master comes on with the family")
	AssertTrue(_HS_WriteHotstringFamily(Family, false))
	AssertTrue(ReadFeatureStateV2(Master)["enabled"], "switching a family off keeps the master")
	Assert(WriteFeatureV2(Features, Master, false))
	AssertTrue(_HS_WriteHotstringFamily("hotstrings.rolls.hc", true))
	AssertFalse(ReadFeatureStateV2(Master)["enabled"], "another section leaves the dynamic master off")
}
Test("menu engine rows: a dynamic family brings its master with it", _TMER_Live.Bind(_TMER_DynamicMaster))
