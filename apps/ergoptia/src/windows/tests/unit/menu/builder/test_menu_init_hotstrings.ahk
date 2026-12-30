; tests/unit/menu/builder/test_menu_init_hotstrings.ahk

; ==============================================================================
; MODULE: Tray Hotstrings Row Stage
; DESCRIPTION:
; Stages the top-level « Hotstrings » row of menu/ui/builder/menu_init.ahk and
; clicks the rows its submenu draws from that file's command table: the switch,
; the quick search and every parameter, each asserted by the setting it changes.
;
; FEATURES & RATIONALE:
; 1. The setters run for real over a configuration fixture; the tray and
;    hotstring rebuilds they ask are only queued, the owners being marked busy.
; 2. The command table is wired nowhere else: a row bound to its neighbour's
;    setter changes the wrong setting here.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Harness ==========
; =============================
; =============================

; Stages the row over a configuration fixture and hands Body its parent record,
; its submenu and the fixture.
_TMIH_WithStage(Body) {
	global SubMenus, _FmtCountCache, _I18nFlagExistsCache, _TrayRootActive, _TrayRootRequestedGeneration
	global _HSLR_Active, _HSLR_RequestedGeneration, _MI_HotstringsDeferred
	SavedDeferred := _MI_HotstringsDeferred
	SavedMenus := IsSet(SubMenus) ? SubMenus : unset
	SavedCounts := IsSet(_FmtCountCache) ? _FmtCountCache : unset
	SavedFlags := IsSet(_I18nFlagExistsCache) ? _I18nFlagExistsCache : unset
	SavedActive := _TrayRootActive, SavedGeneration := _TrayRootRequestedGeneration
	SavedLive := _HSLR_Active, SavedLiveGeneration := _HSLR_RequestedGeneration
	Gates := Map("Hotstrings", true)
	for Pack in HotstringsLanguageCategories()
		for Cat in Pack["categories"]
			Gates[Cat["v1"]] := false
	Run(Fixture, *) {
		Records := _TMIS_Staged(_MI_StageHotstrings)
		try Body.Call(Records, Records[1]["target"], Fixture)
		finally _CTC_ReleaseMenu(Records[1]["target"])
	}
	try {
		SubMenus := Map(), _FmtCountCache := Map(), _I18nFlagExistsCache := Map()
		_TrayRootActive := true, _HSLR_Active := true
		_HSCS_WithLiveConfig("[category_enabled]`nhotstrings = true`n", Gates, Run)
	} finally {
		_TrayRootActive := SavedActive, _TrayRootRequestedGeneration := SavedGeneration
		_MI_HotstringsDeferred := SavedDeferred
		_HSLR_Active := SavedLive, _HSLR_RequestedGeneration := SavedLiveGeneration
		SubMenus := IsSet(SavedMenus) ? SavedMenus : unset
		_FmtCountCache := IsSet(SavedCounts) ? SavedCounts : unset
		_I18nFlagExistsCache := IsSet(SavedFlags) ? SavedFlags : unset
	}
}

; The choices of the submenu row an i18n key names, as [{checked, id, label}].
_TMIH_Choices(Parent, Key) {
	Row := _TMCR_Find(Parent, Key)
	Assert(IsObject(Row), "the menu draws " . Key)
	Child := MenuFromHandle(DllCall("GetSubMenu", "ptr", Row.menu.Handle, "int", Row.position, "ptr"))
	Choices := []
	loop TrayMenuItemCount(Child) {
		Id := DllCall("GetMenuItemID", "ptr", Child.Handle, "int", A_Index - 1, "uint")
		if _CTC_LabelAt(Child, A_Index - 1) != ""
			Choices.Push({checked: _CTC_IsChecked(Child, A_Index - 1), id: Id,
				label: _CTC_LabelAt(Child, A_Index - 1)})
	}
	return Choices
}

_TMIH_Click(Id) {
	global _MenuDispatchCallbacks
	Assert(_MenuDispatchCallbacks.Has(Id), "the choice is clickable")
	_MenuDispatchCallbacks[Id].Call("", 1, 0)
}





; ==============================================
; ==============================================
; ======= 2/ Parent, switch and search =========
; ==============================================
; ==============================================

_TMIH_Parent(Records, Child, Fixture) {
	global _MenuDispatchCallbacks, _HSLR_RequestedGeneration
	Label := Records[1]["label"]
	AssertContains(Label, t("menu.hotstrings.title"))
	AssertContains(Label, "(" . FmtCount(_HS_ComputeGrandTotal()) . ")", "the parent counts the hotstrings in force")
	AssertEqual(2, Records.Length, "the row is ticked while the category is on")
	AssertEqual("check", Records[2]["kind"])
	GateRow := _TMCR_Find(Child, "menu.hotstrings.enable")
	Assert(IsObject(GateRow), "the submenu opens with its switch")
	AssertTrue(_CTC_IsChecked(GateRow.menu, GateRow.position))
	Before := _HSLR_RequestedGeneration
	AssertTrue(_TMCR_Command(Child, "menu.hotstrings.enable").Call(), "the switch is stored and applied")
	AssertFalse(IsCategoryGated("Hotstrings"), "one click turns the Hotstrings category off")
	AssertEqual(Before + 1, _HSLR_RequestedGeneration, "the hotstrings are registered again")
}
Test("hotstrings stage: the parent counts and ticks, the switch turns the category off",
	_TMIH_WithStage.Bind(_TMIH_Parent))

_TMIH_Search(Records, Child, Fixture) {
	Original := WebViewHost.GetOwnPropDesc("TryOpen")
	Opened := []
	try {
		WebViewHost.DefineProp("TryOpen", {Call: (Self, AppId, *) => (Opened.Push(AppId), "")})
		_TMCR_Command(Child, "menu.hotstrings.palette").Call()
		AssertEqual(1, Opened.Length, "the search row opens one window")
		AssertContains(Opened[1], "palette", "the quick search")
	} finally WebViewHost.DefineProp("TryOpen", Original)
}
Test("hotstrings stage: the quick search row opens the search window", _TMIH_WithStage.Bind(_TMIH_Search))

; The dictionary says at every start which languages wait for their words: only
; this submenu is built again, never the tray.
_TMIH_Stale(Records, Child, Fixture) {
	global _TrayRootRequestedGeneration, _MenuDeferredChildren
	Before := _TrayRootRequestedGeneration
	Rows := TrayMenuItemCount(Child)
	_MI_HotstringsStale()
	AssertEqual(1, TrayMenuItemCount(Child), "its rows are replaced by the placeholder until it opens")
	AssertEqual(Before, _TrayRootRequestedGeneration, "the rest of the tray is not built again")
	Entry := _MenuDeferredChildren.Delete(Child.Handle)
	Child.Delete()
	Entry.BuildFn.Call(Child)
	AssertEqual(Rows, TrayMenuItemCount(Child), "its next open draws every row again")
}
Test("hotstrings stage: news of the dictionary build only this submenu again (computers-joined)",
	_TMIH_WithStage.Bind(_TMIH_Stale))





; =================================
; =================================
; ======= 3/ Parameter rows =======
; =================================
; =================================

; Each check row flips its own setting and leaves the four others as they were.
_TMIH_Checks(Records, Child, Fixture) {
	Readers := Map(
		"menu.hotstrings.repeat_key_toggle",
			() => ReadFeatureStateV2(ConfigKey.HOTSTRINGS_REPEAT_KEY_ENABLED).Get("enabled", false),
		"menu.hotstrings.magic_key_space_enabled", () => HSE_MagicKeySpaceEnabledCurrent(),
		"menu.hotstrings.typed_sums_enabled", () => HSE_TypedSumsEnabledCurrent(),
		"menu.hotstrings.backspace_restore_enabled", () => HSE_BackspaceRestoreEnabledCurrent(),
		"menu.hotstrings.click_resets_word", () => HSE_ClickResetsWordCurrent(),
		"menu.hotstrings.arrow_resets_word", () => HSE_WordResetFlagCurrent(ConfigLeaf.ARROW_RESETS_WORD),
		"menu.hotstrings.shortcut_resets_word", () => HSE_WordResetFlagCurrent(ConfigLeaf.SHORTCUT_RESETS_WORD),
		"menu.hotstrings.tap_hold_resets_word", () => HSE_WordResetFlagCurrent(ConfigLeaf.TAP_HOLD_RESETS_WORD))
	for Key, Read in Readers {
		Row := _TMCR_Find(Child, Key)
		Assert(IsObject(Row), Key)
		AssertEqual(Read.Call() ? true : false, _CTC_IsChecked(Row.menu, Row.position), Key . " shows its setting")
		Before := Map()
		for Other, OtherRead in Readers
			Before[Other] := OtherRead.Call() ? true : false
		_TMCR_Command(Child, Key).Call("", 1, Row.menu)
		for Other, OtherRead in Readers
			AssertEqual(Other == Key ? !Before[Other] : Before[Other], OtherRead.Call() ? true : false,
				"clicking " . Key . " and reading " . Other)
		_TMCR_Command(Child, Key).Call("", 1, Row.menu)
	}
}
Test("hotstrings stage: each parameter checkbox flips its own setting", _TMIH_WithStage.Bind(_TMIH_Checks))

; Clicks every unticked preset of a choice row and returns the values read back.
_TMIH_EachChoice(Child, Key, Read) {
	Seen := Map(Read.Call(), true)
	Clicked := 0
	for Choice in _TMIH_Choices(Child, Key) {
		if Choice.checked || InStr(Choice.label, "…")
			continue
		_TMIH_Click(Choice.id)
		Clicked += 1
		Seen[Read.Call()] := true
	}
	Assert(Clicked > 0, Key . " offers other values")
	AssertEqual(Clicked + 1, Seen.Count, Key . ": each preset stores its own value")
}

_TMIH_ChoiceRows(Records, Child, Fixture) {
	_TMIH_EachChoice(Child, "menu.hotstrings.backspace_restore_window", HSE_BackspaceRestoreWindowMsCurrent)
	_TMIH_EachChoice(Child, "menu.hotstrings.idle_reset", HSE_IdleResetSecondsCurrent)
	_TMIH_EachChoice(Child, "menu.hotstrings.cascade_max_arrows", HSE_CascadeMaxArrowsCurrent)
	_TMIH_EachChoice(Child, "menu.hotstrings.reminder_mode", HSE_ReminderModeCurrent)
}
Test("hotstrings stage: each parameter choice stores the value of its row", _TMIH_WithStage.Bind(_TMIH_ChoiceRows))

; Answers the input dialog with Text.
_TMIH_Type(Asked, Text, Prompt, *) {
	Asked.Push(Prompt)
	return {Result: "OK", Value: Text}
}

; The free-value rows ask for a number and store what was typed.
_TMIH_CustomRows(Records, Child, Fixture) {
	for Spec in [["menu.hotstrings.backspace_restore_window", "1234", HSE_BackspaceRestoreWindowMsCurrent],
			["menu.hotstrings.idle_reset", "7", HSE_IdleResetSecondsCurrent]] {
		Choices := _TMIH_Choices(Child, Spec[1])
		Custom := Choices[Choices.Length]
		Asked := []
		TestInputBoxResponder(_TMIH_Type.Bind(Asked, Spec[2]))
		try _TMIH_Click(Custom.id)
		finally TestInputBoxResponder("")
		AssertEqual(1, Asked.Length, Spec[1] . " asks for a value")
		AssertEqual(Integer(Spec[2]), Spec[3].Call(), Spec[1] . " stores what was typed")
	}
}
Test("hotstrings stage: the free-value rows store the typed number", _TMIH_WithStage.Bind(_TMIH_CustomRows))
