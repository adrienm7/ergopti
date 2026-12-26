; tests/unit/menu/builder/test_menu_submenus_rows.ahk

; ==============================================================================
; MODULE: Tray Submenu Assembly and Language Writes
; DESCRIPTION:
; The submenus menu/ui/builder/submenus.ahk assembles (flat hotstring categories,
; dynamic hotstrings, shortcuts, tap-holds), their per-category counts, and the
; default writer of menu/ui/builder/language_rows.ahk.
;
; FEATURES & RATIONALE:
; 1. The category menus are read back natively: order and separators come from
;    the category file, so the test reads that file and checks the positions.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Harness ==========
; =============================
; =============================

; Builds every submenu over the manifest's features and hands Body the Map.
_TMSR_WithSubMenus(Body) {
	global SubMenus, _TomlCountCache, PersonalInformation, _FmtCountCache
	SavedMenus := IsSet(SubMenus) ? SubMenus : unset
	SavedCounts := _TomlCountCache
	SavedPersonal := IsSet(PersonalInformation) ? PersonalInformation : unset
	SavedFmt := IsSet(_FmtCountCache) ? _FmtCountCache : unset
	BuildAll() {
		InitSubMenus()
		try Body.Call(SubMenus)
		finally {
			Seen := Map()
			for Key, Child in SubMenus
				_CTC_ReleaseMenu(Child, Seen)
		}
	}
	; The shortcut submenu reads what a boot loads: the slots and the registry.
	Run(Fixture, *) {
		global KeyboardShortcutAssignments, _PersonalShortcutsRegistry
		SavedSlots := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
		SavedRegistry := IsSet(_PersonalShortcutsRegistry) ? _PersonalShortcutsRegistry : unset
		try {
			KeyboardShortcutAssignments := Map(), _PersonalShortcutsRegistry := Map("__Order", [])
			_SCSM_WithState(true, BuildAll)
		} finally {
			KeyboardShortcutAssignments := IsSet(SavedSlots) ? SavedSlots : unset
			_PersonalShortcutsRegistry := IsSet(SavedRegistry) ? SavedRegistry : unset
		}
	}
	try {
		_TomlCountCache := Map(), _FmtCountCache := Map()
		PersonalInformation := Map("phone_number", "", "phone_number_clean", "",
			"social_security_number", "", "iban", "")
		_HSCS_WithLiveConfig("", Map("Hotstrings", true, "Shortcuts", true, "TapHolds", true), Run)
	} finally {
		SubMenus := IsSet(SavedMenus) ? SavedMenus : unset
		_TomlCountCache := SavedCounts
		PersonalInformation := IsSet(SavedPersonal) ? SavedPersonal : unset
		_FmtCountCache := IsSet(SavedFmt) ? SavedFmt : unset
	}
}

_TMSR_Labels(TargetMenu) {
	Labels := []
	loop TrayMenuItemCount(TargetMenu)
		Labels.Push(_CTC_LabelAt(TargetMenu, A_Index - 1))
	return Labels
}

; No separator leads, trails or follows another one.
_TMSR_CleanSeparators(Labels, Name) {
	Assert(Labels.Length > 0, Name . " draws rows")
	Assert(Labels[1] != "", Name . ": no leading separator")
	Assert(Labels[Labels.Length] != "", Name . ": no trailing separator")
	for Position, Label in Labels
		AssertFalse(Position > 1 && Label == "" && Labels[Position - 1] == "", Name . ": double separator")
}





; ===================================
; ===================================
; ======= 2/ Built submenus =========
; ===================================
; ===================================

_TMSR_Flat(SubMenus) {
	global _FLAT_HOTSTRING_V1_CATS, _LegacyTopCategoryMap
	Checked := 0
	for V1Cat in _FLAT_HOTSTRING_V1_CATS {
		Assert(SubMenus.Has(V1Cat), V1Cat . " has its submenu")
		if !_LegacyTopCategoryMap.Has(V1Cat)
			continue
		Entries := Map()
		for Entry in ManifestFeaturesForSection(_LegacyTopCategoryMap[V1Cat]) {
			Parts := StrSplit(Entry["path"], ".")
			Entries[Parts[Parts.Length]] := Entry
		}
		Labels := _TMSR_Labels(SubMenus[V1Cat])
		_TMSR_CleanSeparators(Labels, V1Cat)
		Previous := 0, Boundary := false
		for Section in ReadTomlSectionsOrder(V1Cat, HotstringsBundledTomlPath(V1Cat)) {
			if Section == "-" {
				Boundary := Previous > 0
				continue
			}
			if !Entries.Has(Section) || HotstringsBoundSections(V1Cat).Has(StrLower(Section))
				continue
			Wanted := MenuRowFromManifest(Entries[Section], V1Cat)
			if !(Wanted is Map)
				continue
			Wanted := StrReplace(Wanted["label"], "&", "&&")
			Position := 0
			for Index, Label in Labels
				if Label == Wanted && Index > Previous {
					Position := Index
					break
				}
			Assert(Position > Previous, V1Cat . ": section " . Section . " follows the file's order")
			AssertEqual(MenuFeatureRowChecked(Entries[Section]["path"]),
				_CTC_IsChecked(SubMenus[V1Cat], Position - 1), V1Cat . ": " . Section . " shows its switch")
			if Previous {
				Separated := false
				loop Position - Previous - 1
					Separated := Separated || Labels[Previous + A_Index] == ""
				AssertEqual(Boundary, Separated, V1Cat . ": separator before " . Section)
			}
			Previous := Position, Boundary := false
			Checked += 1
		}
	}
	Assert(Checked > 10, "the category files order the sections that were checked")
}
Test("tray submenus: each category lists its sections in its file's order", _TMSR_WithSubMenus.Bind(_TMSR_Flat))

_TMSR_Others(SubMenus) {
	for Key in ["DynamicHotstrings", "Shortcuts", "TapHolds"] {
		Assert(SubMenus.Has(Key) && TrayMenuItemCount(SubMenus[Key]) > 2, Key . " is built")
		_TMSR_CleanSeparators(_TMSR_Labels(SubMenus[Key]), Key)
	}
	Dynamic := SubMenus["DynamicHotstrings"]
	Labels := _TMSR_Labels(Dynamic)
	Edit := 0
	for Index, Label in Labels
		if Label == t("menu.shortcuts.edit_personal_info")
			Edit := Index
	Assert(Edit > 1, "the personal-information editor follows its expansion switch")
	Item := MenuRowFromManifest(ManifestFindEntryByPath("hotstrings.dynamic.text_expansion_personal_information"),
		"DynamicHotstrings")
	if Item is Map
		AssertEqual(Item["label"], Labels[Edit - 1])
	global _MenuDispatchCallbacks
	Id := DllCall("GetMenuItemID", "ptr", Dynamic.Handle, "int", Edit - 1, "uint")
	AssertTrue(_MenuDispatchCallbacks[Id] == PersonalInformationEditor, "the row opens the editor")
}
Test("tray submenus: the dynamic, shortcut and tap-hold submenus are built", _TMSR_WithSubMenus.Bind(_TMSR_Others))

_TMSR_DynamicBoot() {
	global _DYNAMIC_HOTSTRINGS_ORDER, _LegacyDynamicHotstringsKeyMap
	Order := _DYNAMIC_HOTSTRINGS_ORDER, Keys := _LegacyDynamicHotstringsKeyMap
	try {
		for Bad in [[0, Keys], [Order, 0]] {
			_DYNAMIC_HOTSTRINGS_ORDER := Bad[1], _LegacyDynamicHotstringsKeyMap := Bad[2]
			Said := ""
			try _BuildDynamicHotstringsSubmenu()
			catch as Err
				Said := Err.Message
			AssertContains(Said, "initialized tray boot model")
		}
		; A row with no v2 id, or no manifest entry, is skipped and reported.
		_DYNAMIC_HOTSTRINGS_ORDER := ["NoAlias", "NoEntry"]
		_LegacyDynamicHotstringsKeyMap := Map("NoEntry", "no_such_family")
		Built := ""
		Seen := _TMCR_Observe(() => Built := _BuildDynamicHotstringsSubmenu())
		AssertContains(Seen.log, "no v2 id for 'NoAlias'")
		AssertContains(Seen.log, "no manifest entry for 'NoEntry'")
		for Label in _TMSR_Labels(Built)
			AssertFalse(InStr(Label, "NoAlias") || InStr(Label, "NoEntry"), "neither is drawn")
		_CTC_ReleaseMenu(Built)
	} finally _DYNAMIC_HOTSTRINGS_ORDER := Order, _LegacyDynamicHotstringsKeyMap := Keys
}
Test("tray submenus: the dynamic submenu needs its boot model and skips unknown rows", _TMSR_DynamicBoot)





; =====================================
; =====================================
; ======= 3/ Counts and groups ========
; =====================================
; =====================================

_TMSR_Count() {
	global Features
	Saved := Features
	Counted := []
	for Section in ReadTomlSectionsOrder("Autocorrection", HotstringsBundledTomlPath("Autocorrection"))
		if Section != "-" && CountTomlSection("Autocorrection", Section) > 0
			Counted.Push(Section)
	Assert(Counted.Length >= 2, "two counted sections to tell apart")
	try {
		Sections := Map(Counted[1], Map("enabled", false), Counted[2], Map("enabled", false), "__meta", "x")
		Features := Map("hotstrings", Map("autocorrection", Sections))
		AssertEqual(0, _CountEnabledForCategory("NoSuchCategory"))
		AssertEqual(0, _CountEnabledForCategory("MagicKey"), "a category without switches counts nothing")
		AssertEqual(0, _CountEnabledForCategory("Autocorrection"), "every section off")
		Sections[Counted[1]]["enabled"] := true
		One := CountTomlSection("Autocorrection", Counted[1])
		AssertEqual(One, _CountEnabledForCategory("Autocorrection"), "only the ticked section counts")
		Sections[Counted[2]]["enabled"] := true
		AssertEqual(One + CountTomlSection("Autocorrection", Counted[2]), _CountEnabledForCategory("Autocorrection"))
	} finally Features := Saved
}
Test("tray submenus: a category counts the entries of its ticked sections", _TMSR_Count)

_TMSR_Register() {
	global _FLAT_HOTSTRING_V1_CATS, _V1CatToV2CatMap, _LegacyTopCategoryMap
	Saved := [_FLAT_HOTSTRING_V1_CATS, _V1CatToV2CatMap, _LegacyTopCategoryMap]
	try {
		_FLAT_HOTSTRING_V1_CATS := [], _V1CatToV2CatMap := Map(), _LegacyTopCategoryMap := Map()
		_HS_RegisterLanguageMenuCategories()
		Count := _FLAT_HOTSTRING_V1_CATS.Length
		Assert(Count > 0, "the groups and the language packs register their categories")
		for V1 in _FLAT_HOTSTRING_V1_CATS
			AssertEqual("hotstrings." . _V1CatToV2CatMap[V1], _LegacyTopCategoryMap[V1], V1)
		for Pack in HotstringsLanguageCategories()
			for Cat in Pack["categories"]
				AssertEqual(Cat["v2"], _V1CatToV2CatMap[Cat["v1"]], Cat["v1"])
		_HS_RegisterLanguageMenuCategories()
		AssertEqual(Count, _FLAT_HOTSTRING_V1_CATS.Length, "a rebuild registers nothing twice")
	} finally _FLAT_HOTSTRING_V1_CATS := Saved[1], _V1CatToV2CatMap := Saved[2], _LegacyTopCategoryMap := Saved[3]
}
Test("tray submenus: groups and language packs register their categories once", _TMSR_Register)





; ======================================
; ======================================
; ======= 4/ Language writes ===========
; ======================================
; ======================================

; Without a port a language row writes the live setting and asks the redraw it
; needs: the tray for a language, the hotstrings for a disabled entry.
_TMSR_LanguageWrites(Fixture, *) {
	global _LC_Settings, _TrayRootActive, _TrayRootRequestedGeneration, _HSLR_Active, _HSLR_RequestedGeneration
	Saved := IsSet(_LC_Settings) ? _LC_Settings : unset
	SavedOwners := [_TrayRootActive, _TrayRootRequestedGeneration, _HSLR_Active, _HSLR_RequestedGeneration]
	try {
		_TrayRootActive := true, _HSLR_Active := true
		_LC_Settings := LanguageConflicts_Resolve(Map())
		Tray := _TrayRootRequestedGeneration, Live := _HSLR_RequestedGeneration
		Rows := _HS_TypedLanguageRows()
		for Item in Rows[1]["items"]
			if Item["label"] == HotstringsLanguageName("de")
				AssertTrue(Item["action"].Call(), "the click is stored")
		AssertContains(LanguageConflicts_Join(LanguageConflicts_Settings()["languages"], ","), "de",
			"and published for the next keystroke")
		AssertEqual(Tray + 1, _TrayRootRequestedGeneration, "a language redraws the tray")
		AssertEqual(Live, _HSLR_RequestedGeneration)
		AssertTrue(_HS_LanguageWrite(ConfigKey.HOTSTRINGS_DISABLED_ENTRIES, ["french_autocorrection/accents/cote"]))
		AssertEqual(Live + 1, _HSLR_RequestedGeneration, "a disabled entry registers the hotstrings again")
		Rows := _HS_DisabledEntryRows()
		AssertContains(Rows[Rows.Length]["label"], t("menu.hotstrings.disabled_entries"),
			"the rows read the published settings")
		global ConfigurationFile
		Good := ConfigurationFile
		ConfigurationFile := Fixture.directory
		try AssertFalse(_HS_LanguageWrite(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES, ["es"]), "a refused write")
		finally ConfigurationFile := Good
		AssertFalse(InStr(LanguageConflicts_Join(LanguageConflicts_Settings()["languages"], ","), "es") > 0,
			"publishes nothing")
	} finally {
		_LC_Settings := IsSet(Saved) ? Saved : unset
		_TrayRootActive := SavedOwners[1], _TrayRootRequestedGeneration := SavedOwners[2]
		_HSLR_Active := SavedOwners[3], _HSLR_RequestedGeneration := SavedOwners[4]
	}
}
Test("tray language rows: without a port a click writes, publishes and redraws",
	(*) => _HSCS_WithLiveConfig("", Map("Hotstrings", true), _TMSR_LanguageWrites))
