; apps/ergoptia/src/windows/tests/unit/shortcuts/engine/test_menu_blocks.ahk

; ==============================================================================
; MODULE: Shortcuts Menu Blocks And Tap Keys
; DESCRIPTION:
; Two reported defects of the Shortcuts submenu.
;
; 1. The rows acting on typed or selected text (wrap a selection, type a framed
;    symbol) ran straight into the user's Alt / Ctrl / Ctrl+Shift / Win groups
;    with no separator: the "---" between them was declared for Linux only.
; 2. The instant-screenshot row read « Capture d'ecran instantanee » without
;    naming its key. The key left of 1 is one of three tap keys now, each row
;    named by the character the key types under the layout in use.
; ==============================================================================

_SMB_SeparatorBeforeModifierGroups() {
	Def := _MR_GetMenuDef("shortcuts_menu")
	Index := 0
	for Position, Item in Def {
		if (_MR_Get(Item, "id") == "keyboard_slots") {
			Index := Position
		}
	}
	Assert(Index > 2, "shortcuts_menu must declare the keyboard_slots list")
	; The groups open with their section header, right after the separator.
	AssertEqual("section_header", _MR_Get(Def[Index - 1], "type"), "the modifier groups are titled")
	AssertEqual("menu.shortcuts.header_modifier_groups", _MR_Get(Def[Index - 1], "i18n"))
	Before := Def[Index - 2]
	Assert(_MR_Get(Before, "type") == "---",
		"a '---' must separate the text rows from the modifier shortcut groups")
	Assert(!Before.Has("platforms"),
		"that separator must apply on every platform, not on Linux only")
}
Test("shortcuts menu: a separator splits text rows from modifier groups (shortcuts-menu-blocks)",
	_SMB_SeparatorBeforeModifierGroups)

; The key left of 1 used to be one fixed row, "instant screenshot", labelled by
; a legend written for two layouts. It is one of three tap keys now: the
; manifest lists them, and the provider names each by what it types (see
; unit/platform/remap/keys/test_tap_keys.ahk for the labels themselves).
_SMB_TapKeysReplaceTheScreenshotRow() {
	Assert(!(ManifestFindEntryByPath("shortcuts.screen_instant") is Map),
		"the fixed instant-screenshot feature must be gone: the key is a tap key")
	for _, Id in ["number_row_left", "number_row_right_1", "number_row_right_2"] {
		Entry := ManifestFindEntryByPath("shortcuts.tap_keys." . Id)
		Assert(Entry is Map, "shortcuts.tap_keys." . Id . " must be declared in the features manifest")
		Assert(Entry["type"] == "action", "a tap key holds an action")
	}
	Def := _MR_GetMenuDef("shortcuts_menu")
	Found := false
	for _, Row in Def {
		if (_MR_Get(Row, "type") == "list" && _MR_Get(Row, "id") == "tap_keys")
			Found := true
	}
	Assert(Found, "the shortcuts menu must list the tap keys through a provider")
}
Test("shortcuts menu: the tap keys replace the fixed screenshot row (shortcuts-menu-blocks)",
	_SMB_TapKeysReplaceTheScreenshotRow)


/** Exercises the real extension allocator, physical scan and native fallback submenu. */
_SMB_ExtensionBoundary() {
	global _ExtensionsDir, _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\menus\shortcut_extension_boundary.json", "UTF-8"))
	Root := A_Temp . "\ergopti-shortcut-boundary-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount
	Saved := _ExtensionsDir
	Definition := _MM_GetManifestRoot()
	Frame := _MR_GetMenuDef(Corpus["section"])
	Heading := Frame[2]
	Native := 0, Submenus := [], Released := Map()
	ReadRows() {
		Rows := _SC_ExtensionRows()
		for Row in Rows {
			if Row.Has("submenu")
				Submenus.Push(Row["submenu"])
		}
		return Rows
	}
	try {
		_ExtensionsDir := Root
		DirCreate(Root)
		AssertEqual(0, ReadRows().Length, "an empty real source has no presentation boundary")
		DirCreate(Root . "\boundary-missing-builder\shortcuts")
		FileAppend("; This physical source intentionally has no compiled extension builder.`n",
			Root . "\boundary-missing-builder\shortcuts\menu.ahk", "UTF-8")
		FileAppend('name = "Boundary fixture"`n', Root . "\boundary-missing-builder\manifest.toml", "UTF-8")
		Rows := ReadRows()
		AssertEqual(3, Rows.Length)
		AssertTrue(Rows[1]["separator"])
		AssertEqual(MenuSectionTitle(t(Corpus["caption_key"])), Rows[2]["label"])
		AssertTrue(Rows[2]["disabled"])
		AssertFalse(Rows[2].Has("action"))
		; An extension that built nothing keeps its bare name: only a populated
		; one counts its entries (maintainer, 2026-12-21).
		AssertEqual("Boundary fixture", Rows[3]["label"])
		AssertEqual(1, DllCall("GetMenuItemCount", "ptr", Rows[3]["submenu"].Handle, "int"))
		AssertEqual(t("menu.extensions.empty"), _CTC_LabelAt(Rows[3]["submenu"], 0))
		Native := Menu()
		MenuRenderer_AppendRows(Native, "shortcuts_menu", "extensions_shortcuts", Rows)
		AssertEqual(3, DllCall("GetMenuItemCount", "ptr", Native.Handle, "int"))
		Flags := DllCall("GetMenuState", "ptr", Native.Handle, "uint", 0, "uint", 0x400, "uint")
		Assert(Flags != 0xFFFFFFFF && (Flags & 0x800) != 0, "the native boundary starts with a separator")
		Frame[2] := Map("type", "section_header", "id", Corpus["heading_id"], "i18n", Corpus["published_marker_key"],
			"platforms", Heading["platforms"], "unavailable", "hide")
		Rows := ReadRows()
		AssertEqual(MenuSectionTitle(t(Corpus["published_marker_key"])), Rows[2]["label"],
			"the actual native provider consumes its current declared heading")
		AssertTrue(Rows[2]["disabled"])
		AssertEqual("Boundary fixture", Rows[3]["label"])
		Definition.Delete(Corpus["section"])
		AssertEqual(0, ReadRows().Length, "a withdrawn boundary has no native fallback")
		Definition[Corpus["section"]] := [Map("type", "command", "id", "unowned_extension_boundary", "i18n", Corpus["caption_key"])]
		AssertEqual(0, ReadRows().Length, "an unbound command cannot become a heading")
		Definition[Corpus["section"]] := Frame
		Frame[2] := Heading
		Rows := ReadRows()
		AssertEqual(3, Rows.Length, "repair retains the same real source allocator")
		AssertEqual(MenuSectionTitle(t(Corpus["caption_key"])), Rows[2]["label"])
		AssertEqual("Boundary fixture", Rows[3]["label"])
		Assert(FileExist(Root . "\boundary-missing-builder\shortcuts\menu.ahk"), "presentation preserves the source")
	} finally {
		Definition[Corpus["section"]] := Frame
		Frame[2] := Heading
		_ExtensionsDir := Saved
		if Native is Menu
			_CTC_ReleaseMenu(Native, Released)
		for Submenu in Submenus
			_CTC_ReleaseMenu(Submenu, Released)
		if DirExist(Root)
			DirDelete(Root, true)
	}
}
Test("shortcut extension boundary: authentic allocator and native submenu (extension-boundary)", _SMB_ExtensionBoundary)


; « — Raccourcis personnels — » (maintainer, 2026-12-20): the list's rows are one
; switch per part RegisterPersonalFeature registered, in registration order and
; labelled by its description, or the declared greyed hint when there is none.
_SMB_PersonalShortcutRows() {
	global _PersonalShortcutsRegistry, Features, CategoryEnabled
	SavedRegistry := IsSet(_PersonalShortcutsRegistry) ? _PersonalShortcutsRegistry : unset
	SavedFeatures := Features, SavedCategories := CategoryEnabled
	State := MasterGateState(), SavedState := State.Clone()
	try {
		State["initialized"] := false
		Features := Map("shortcuts", Map("personal", Map()))
		CategoryEnabled := Map("Shortcuts", true)
		_PersonalShortcutsRegistry := Map("__Order", [])
		Rows := _PersonalShortcutRows()
		AssertEqual(1, Rows.Length, "no registered part draws the one hint row")
		AssertEqual(t("menu.shortcuts.personal_empty"), Rows[1]["label"])
		AssertTrue(Rows[1].Get("disabled", false), "the hint row is greyed")
		AssertFalse(Rows[1].Has("action"), "the hint row runs nothing")
		RegisterPersonalFeature("Lock_Screen", true, "Lock the workstation")
		RegisterPersonalFeature("music")
		Rows := _PersonalShortcutRows()
		AssertEqual(2, Rows.Length, "one switch per registered part")
		AssertEqual("Lock the workstation", Rows[1]["label"])
		AssertEqual("music", Rows[2]["label"], "a part without description shows its name")
		AssertFalse(Rows[1]["checked"], "a new part starts off")
		Assert(Rows[1]["action"] is Func, "each switch toggles its part")
		_PersonalShortcutsRegistry := Map()
		Refused := false
		try _PersonalShortcutRows()
		catch Error
			Refused := true
		AssertTrue(Refused, "a registry without its order is an invalid state, not an empty list")
	} finally {
		_PersonalShortcutsRegistry := IsSet(SavedRegistry) ? SavedRegistry : unset
		Features := SavedFeatures, CategoryEnabled := SavedCategories
		State.Clear()
		for Key, Value in SavedState
			State[Key] := Value
	}
}
Test("personal shortcuts: one switch per registered part, or the greyed hint (personal-shortcuts-section)",
	_SMB_PersonalShortcutRows)

; « Raccourcis personnels » became a submenu on 2026-12-21 (maintainer): the
; inline section with its title mixed the parts with « Éditer le fichier… ». The
; submenu row now follows « Combinaisons de touches » and « Raccourcis de gestion
; du script » in one group, with no separator, and « ↳ Éditer le fichier… » is
; its child row just under it, prefixed like « ↳ Symboles encadrant la
; sélection ». The submenu holds the part switches only, ticked from their
; saved switch.
_SMB_PersonalShortcutsSubmenu() {
	global _PersonalShortcutsRegistry, Features, CategoryEnabled
	Root := _MR_GetManifestRoot()
	Rows := Root["shortcuts_menu"]
	At := 0
	for Index, Row in Rows {
		AssertFalse(Row.Get("type", "") == "section_header" && Row.Get("i18n", "") == "menu.shortcuts.personal",
			"the « — Raccourcis personnels — » section title is gone")
		if Row.Get("id", "") == "script_control"
			At := Index
	}
	AssertTrue(At > 1 && At + 2 <= Rows.Length, "shortcuts_menu declares the script-control group")
	AssertEqual("key_combinations", Rows[At - 1].Get("id", ""), "the three submenus share one group")
	AssertEqual("group", Rows[At + 1]["type"], "« Raccourcis personnels » is a submenu row")
	AssertEqual("personal_shortcuts", Rows[At + 1]["id"])
	AssertEqual("menu.shortcuts.personal", Rows[At + 1]["i18n"])
	AssertEqual("command", Rows[At + 2]["type"], "the file editor follows the submenu row")
	AssertEqual("edit_shortcuts", Rows[At + 2]["id"])
	Wrap := t("menu.shortcuts.wrap_symbols_title"), Edit := t("menu.shortcuts.edit_personal_file")
	AssertTrue(InStr(Edit, "↳") > 0, "the file editor is drawn as a child row")
	AssertEqual(SubStr(Wrap, 1, InStr(Wrap, "↳")), SubStr(Edit, 1, InStr(Edit, "↳")),
		"the child prefix is the one of « ↳ Symboles encadrant la sélection »")
	Group := Root["personal_shortcuts_group"]
	AssertEqual(1, Group.Length, "the submenu holds the part switches only")
	AssertEqual("personal_shortcut_parts", Group[1]["id"])
	Builders := _SC_GroupBuilders()
	Assert(Builders.Has("personal_shortcuts"), "the Shortcuts menu builds the personal submenu")

	SavedRegistry := IsSet(_PersonalShortcutsRegistry) ? _PersonalShortcutsRegistry : unset
	SavedFeatures := Features, SavedCategories := CategoryEnabled
	State := MasterGateState(), SavedState := State.Clone()
	Built := ""
	try {
		State["initialized"] := false
		CategoryEnabled := Map("Shortcuts", true)
		Features := Map("shortcuts", Map("personal", Map()))
		_PersonalShortcutsRegistry := Map("__Order", [])
		Built := Builders["personal_shortcuts"]()
		Assert(Built is Menu, "the submenu is built without any part")
		AssertEqual(1, TrayMenuItemCount(Built), "the empty submenu shows the one hint")
		AssertEqual(t("menu.shortcuts.personal_empty"), _CTC_LabelAt(Built, 0))
		_CTC_ReleaseMenu(Built), Built := ""
		Features := Map("shortcuts", Map("personal", Map("lock_screen", true)))
		RegisterPersonalFeature("lock_screen", false, "Lock the workstation")
		RegisterPersonalFeature("music")
		Built := Builders["personal_shortcuts"]()
		AssertEqual(2, TrayMenuItemCount(Built), "one switch per part, nothing else")
		AssertEqual("Lock the workstation", _CTC_LabelAt(Built, 0))
		AssertEqual("music", _CTC_LabelAt(Built, 1))
		AssertTrue(_CTC_IsChecked(Built, 0), "a part saved on is drawn ticked")
		AssertFalse(_CTC_IsChecked(Built, 1), "a part never switched on is drawn off")
		; « Raccourcis personnels (1) »: the title counts the parts switched on.
		AssertTrue(_MR_ReadTranslatedCountCaption(Rows[At + 1], _SC_Getters(), &Caption),
			"the personal title reads its count")
		AssertEqual(t("menu.shortcuts.personal") . " (1)", Caption)
	} finally {
		if Built is Menu
			_CTC_ReleaseMenu(Built)
		_PersonalShortcutsRegistry := IsSet(SavedRegistry) ? SavedRegistry : unset
		Features := SavedFeatures, CategoryEnabled := SavedCategories
		State.Clear()
		for Key, Value in SavedState
			State[Key] := Value
	}
}
Test("personal shortcuts: a submenu beside the script shortcuts, its file editor a child row (personal-shortcuts-submenu)",
	_SMB_PersonalShortcutsSubmenu)

; « Combinaisons de touches (n) » and « Raccourcis de gestion du script (n) »
; (maintainer, 2026-12-21): each title counts what its submenu has set, the
; pairs with a tap, hold or chord and the chords that run an action, with the
; thousands separator « Hotstrings (3 459) » shows.
_SMB_ShortcutGroupCounts() {
	global ScriptShortcutAssignments, SCRIPT_SHORTCUT_SLOTS, GESTURE_ACTIONS
	Rows := _MR_GetManifestRoot()["shortcuts_menu"]
	Declared := Map()
	for _, Row in Rows
		if Row.Get("type", "") == "group"
			Declared[Row["id"]] := Row
	for _, Id in ["key_combinations", "script_control", "personal_shortcuts"]
		Assert(Declared.Has(Id) && Declared[Id].Has("caption_count_policy"), Id . " declares its count")
	Getters := _SC_Getters()
	Ticked := 0
	for _, Hand in ["left", "right"]
		for _, Key in KeyCombinationRows(Hand)
			for _, Pair in Key["items"]
				Ticked += Pair["checked"] ? 1 : 0
	AssertEqual(Ticked, Getters["key_combinations_total"].Call(), "the count is the ticked pair rows")
	AssertTrue(_MR_ReadTranslatedCountCaption(Declared["key_combinations"], Getters, &Caption),
		"the key-combination title reads its count")
	AssertEqual(t("menu.shortcuts.key_combinations") . " (" . FmtCount(Ticked) . ")", Caption)

	; The unit runner does not load feature_state.ahk, which declares the script
	; chords: the probe declares two of them for its run.
	Had := IsSet(ScriptShortcutAssignments), Saved := Had ? ScriptShortcutAssignments : 0
	HadSlots := IsSet(SCRIPT_SHORTCUT_SLOTS), SavedSlots := HadSlots ? SCRIPT_SHORTCUT_SLOTS : 0
	try {
		SCRIPT_SHORTCUT_SLOTS := ["script_altgr_enter", "script_altgr_backspace"]
		Action := ""
		for Id in GESTURE_ACTIONS {
			if Id != "none" {
				Action := Id
				break
			}
		}
		AssertTrue(Action != "", "the probe needs an action")
		ScriptShortcutAssignments := Map(SCRIPT_SHORTCUT_SLOTS[1], Action, SCRIPT_SHORTCUT_SLOTS[2], "none")
		AssertTrue(_MR_ReadTranslatedCountCaption(Declared["script_control"], Getters, &Caption),
			"the script-shortcut title reads its count")
		AssertEqual(t("menu.shortcuts.script_shortcuts") . " (1)", Caption, "a chord set to none is not counted")
	} finally {
		if Had
			ScriptShortcutAssignments := Saved
		else
			ScriptShortcutAssignments := unset
		if HadSlots
			SCRIPT_SHORTCUT_SLOTS := SavedSlots
		else
			SCRIPT_SHORTCUT_SLOTS := unset
	}
}
Test("shortcut groups: key combinations and script shortcuts count what they set (shortcut-group-counts)",
	_SMB_ShortcutGroupCounts)

; « Anti-veille (n) » and « CapsWord (n) » (maintainer, 2026-12-21): the first
; counts the presets of its list, the user's own included; the second the
; delimiters and pointer kinds that end CapsWord now, the rows its submenu
; ticks. macOS and Linux show the same counts.
_SMB_ActionGroupCounts() {
	Rows := _MR_GetManifestRoot()["shortcuts_menu"]
	Declared := Map()
	for _, Row in Rows
		if Row.Get("type", "") == "group"
			Declared[Row["id"]] := Row
	for _, Id in ["keep_awake", "caps_word_auto_off"]
		Assert(Declared.Has(Id) && Declared[Id].Has("caption_count_policy"), Id . " declares its count")
	Getters := _SC_Getters()

	SavedDoc := AutoClickOwner.doc
	try {
		AutoClickOwner.doc := Map("active", "a", "presets", [
			Map("id", "a", "name", "A"), Map("id", "b", "name", "B"), Map("id", "c", "name", "C")])
		AssertEqual(3, Getters["keep_awake_total"].Call(), "the count is the presets of the list")
		AssertTrue(_MR_ReadTranslatedCountCaption(Declared["keep_awake"], Getters, &Caption),
			"the anti-sleep title reads its count")
		AssertEqual(t("menu.keep_awake.title") . " (3)", Caption)
	} finally AutoClickOwner.doc := SavedDoc

	Ticked := 0
	for Provider in [_SC_CapsWordTerminatorRows,
			_SC_CapsWordSwitchRows.Bind("shortcuts.caps_word.keys", "key_kinds"),
			_SC_CapsWordSwitchRows.Bind("shortcuts.caps_word.pointer", "pointer")]
		for Row in Provider()
			if (Row is Map) && Row.Get("checked", false)
				Ticked += 1
	AssertTrue(Ticked > 0, "the shipped delimiters end CapsWord")
	AssertEqual(Ticked, Getters["caps_word_auto_off_total"].Call(), "the count is the ticked rows")
	AssertTrue(_MR_ReadTranslatedCountCaption(Declared["caps_word_auto_off"], Getters, &Caption),
		"the CapsWord title reads its count")
	AssertEqual(t("menu.caps_word.title") . " (" . FmtCount(Ticked) . ")", Caption)
}
Test("shortcut groups: Anti-veille counts its presets, CapsWord its ticked rows (action-group-counts)",
	_SMB_ActionGroupCounts)

; « ↳ Symboles encadrant la sélection (n) » (maintainer, 2026-12-21): the title
; counts the symbols that wrap now, the catalogue symbols switched on plus the
; ones the user added, so switching one off or adding one moves the count.
_SMB_WrapFrameCountsEnabledSymbols() {
	global _WS_BUILTIN_PAIRS, _WS_BUILTIN_GROUPS, _WS_DEFAULT_OFF, _WS_SHOW_CODEPOINT, _WS_Disabled, _WS_Custom
	SavedDisabled := _WS_Disabled, SavedCustom := _WS_Custom
	SavedCatalogue := {pairs: _WS_BUILTIN_PAIRS, groups: _WS_BUILTIN_GROUPS, off: _WS_DEFAULT_OFF,
		codepoint: _WS_SHOW_CODEPOINT}
	try {
		; The unit runner starts with no catalogue: count over the shipped one.
		_WS_LoadBuiltinCatalogue()
		_WS_Disabled := Map(), _WS_Custom := []
		Expected := 0
		for _, Group in _WS_BUILTIN_GROUPS
			for _, Pair in Group["pairs"]
				Expected += WrapSymbols_IsEnabled(Pair["left"]) ? 1 : 0
		Assert(Expected > 0, "the catalogue enables some symbols by default")
		Title := (N) => t("menu.shortcuts.wrap_symbols_title") . " (" . FmtCount(N) . ")"
		AssertEqual(Title(Expected), _SC_WrapSymbolRows()[1]["label"], "the default symbols are counted")
		First := _WS_BUILTIN_GROUPS[1]["pairs"][1]["left"]
		Assert(WrapSymbols_IsEnabled(First), "the probe symbol is on by default")
		_WS_Disabled := Map(First, true)
		AssertEqual(Title(Expected - 1), _SC_WrapSymbolRows()[1]["label"], "a symbol switched off leaves the count")
		_WS_Custom := [Map("left", "§", "right", "§")]
		AssertEqual(Title(Expected), _SC_WrapSymbolRows()[1]["label"], "a user-added symbol is counted")
	} finally {
		_WS_Disabled := SavedDisabled, _WS_Custom := SavedCustom
		_WS_BUILTIN_PAIRS := SavedCatalogue.pairs, _WS_BUILTIN_GROUPS := SavedCatalogue.groups
		_WS_DEFAULT_OFF := SavedCatalogue.off, _WS_SHOW_CODEPOINT := SavedCatalogue.codepoint
	}
}
Test("shortcut wrap frame: the title counts the enabled and user-added symbols (wrap-symbol-count)",
	_SMB_WrapFrameCountsEnabledSymbols)

_SMB_WrapFrameUsesCurrentDeclaration() {
	Root := _MR_GetManifestRoot()
	Original := Root["shortcut_wrap_frame"]
	try {
		Current := _SC_WrapSymbolRows()
		AssertEqual(1, Current.Length)
		AssertEqual(t("menu.shortcuts.wrap_symbols_title") . " (" . FmtCount(WrapSymbols_EnabledCount()) . ")",
			Current[1]["label"])
		Assert(Current[1]["items"] is Array && Current[1]["items"].Length > 0,
			"the actual canonical wrap catalogue and controls remain reachable")
		Root.Delete("shortcut_wrap_frame")
		AssertEqual(0, _SC_WrapSymbolRows().Length, "no undeclared fixed parent is fabricated")
		Root["shortcut_wrap_frame"] := Original
		AssertEqual(1, _SC_WrapSymbolRows().Length, "the actual repaired source restores the parent")
	} finally {
		Root["shortcut_wrap_frame"] := Original
	}
}
Test("shortcut wrap frame: actual native children, current declaration withdrawal and repair", _SMB_WrapFrameUsesCurrentDeclaration)

/** Native late declaration refusal keeps borrowed children and primary failure. */
_SMB_ExtensionMarkerLifetime(CleanupRefuses := false) {
	global _ExtensionsDir, _MenuDispatchCallbacks
	global _SMB_MarkerBuildCalls, _SMB_MarkerMenus, _SMB_MarkerBorrowed, _SMB_MarkerCleanupRefuses
	Root := A_Temp . "\ergopti-shortcut-marker-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount
	SavedDir := _ExtensionsDir
	SavedCalls := IsSet(_SMB_MarkerBuildCalls) ? _SMB_MarkerBuildCalls : unset
	SavedMenus := IsSet(_SMB_MarkerMenus) ? _SMB_MarkerMenus : unset
	SavedBorrowed := IsSet(_SMB_MarkerBorrowed) ? _SMB_MarkerBorrowed : unset
	SavedCleanup := IsSet(_SMB_MarkerCleanupRefuses) ? _SMB_MarkerCleanupRefuses : unset
	Definition := _MM_GetManifestRoot()
	ErrorFrame := _MR_GetMenuDef("shortcut_extension_error_frame")
	EmptyFrame := _MR_GetMenuDef("shortcut_extension_empty_frame")
	Borrowed := Menu(), Menus := [], Failure := "", ResultReturned := false
	try {
		_ExtensionsDir := Root
		_SMB_MarkerBuildCalls := 0, _SMB_MarkerMenus := Menus
		_SMB_MarkerBorrowed := Borrowed, _SMB_MarkerCleanupRefuses := CleanupRefuses
		DirCreate(Root . "\g1-shortcut-marker\shortcuts")
		FileAppend("; Uses the real compiled BuildExtMenu_g1_shortcut_marker below.`n",
			Root . "\g1-shortcut-marker\shortcuts\menu.ahk", "UTF-8")
		RegisterMenuItem(Borrowed, "Borrowed native callback", _SMB_MarkerBorrowedCallback)
		BorrowedId := DllCall("GetMenuItemID", "ptr", Borrowed.Handle, "int", 0, "uint")
		BorrowedCallback := _MenuDispatchCallbacks[BorrowedId]
		Definition.Delete("shortcut_extension_empty_frame")
		AssertEqual(0, _SC_ExtensionRows().Length, "missing complete marker refuses before native allocation or builder")
		AssertEqual(0, _SMB_MarkerBuildCalls)
		AssertEqual(0, Menus.Length)
		Definition["shortcut_extension_empty_frame"] := EmptyFrame
		try {
			_SC_ExtensionRows()
			ResultReturned := true
		} catch as Err {
			Failure := Err.Message
		}
		AssertFalse(ResultReturned, "late refusal must not publish a partial extension list")
		AssertEqual("Shortcut extension error marker was withdrawn during its native builder", Failure,
			"cleanup failure must preserve the actual primary declaration refusal")
		AssertEqual(1, _SMB_MarkerBuildCalls, "actual physical source invokes the genuine compiled builder once")
		AssertEqual(1, Menus.Length)
		AssertEqual(CleanupRefuses ? 1 : 0, _ExtMenuItemCount(Menus[1]),
			"only the explicitly allocated owner is deleted; a forced cleanup failure remains observable")
		AssertEqual(1, _ExtMenuItemCount(Borrowed), "borrowed child remains intact")
		AssertTrue(_MenuDispatchCallbacks.Has(BorrowedId))
		Assert(_MenuDispatchCallbacks[BorrowedId] == BorrowedCallback, "borrowed native callback identity remains exact")
	} finally {
		Definition["shortcut_extension_error_frame"] := ErrorFrame
		Definition["shortcut_extension_empty_frame"] := EmptyFrame
		_ExtensionsDir := SavedDir
		_SMB_MarkerBuildCalls := IsSet(SavedCalls) ? SavedCalls : unset
		_SMB_MarkerMenus := IsSet(SavedMenus) ? SavedMenus : unset
		_SMB_MarkerBorrowed := IsSet(SavedBorrowed) ? SavedBorrowed : unset
		_SMB_MarkerCleanupRefuses := IsSet(SavedCleanup) ? SavedCleanup : unset
		for Owned in Menus {
			if Owned.HasOwnProp("Delete")
				Owned.DeleteProp("Delete")
			try Owned.Delete()
			finally MenuDispatcher_PruneMenu(Owned)
		}
		_CTC_ReleaseMenu(Borrowed)
		if DirExist(Root)
			DirDelete(Root, true)
	}
}

BuildExtMenu_g1_shortcut_marker(ExtMenu, ExtName) {
	global _SMB_MarkerBuildCalls, _SMB_MarkerMenus, _SMB_MarkerBorrowed, _SMB_MarkerCleanupRefuses
	_SMB_MarkerBuildCalls += 1
	_SMB_MarkerMenus.Push(ExtMenu)
	ExtMenu.Add("Borrowed child", _SMB_MarkerBorrowed)
	if _SMB_MarkerCleanupRefuses
		ExtMenu.DefineProp("Delete", {Call: _SMB_MarkerDeleteRefuses})
	_MM_GetManifestRoot().Delete("shortcut_extension_error_frame")
	throw Error("The real fixture builder fails after attaching a borrowed child")
}

_SMB_MarkerDeleteRefuses(OwnedMenu, *) {
	throw Error("The real owned native menu cleanup refuses")
}
_SMB_MarkerBorrowedCallback(*) => 7

Test("shortcut extension frame: genuine late refusal preserves borrowed native menus", (*) => _SMB_ExtensionMarkerLifetime())
Test("shortcut extension frame: genuine cleanup failure preserves primary refusal", (*) => _SMB_ExtensionMarkerLifetime(true))
