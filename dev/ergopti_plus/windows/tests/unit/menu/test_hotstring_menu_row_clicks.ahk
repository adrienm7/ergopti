; tests/unit/menu/test_hotstring_menu_row_clicks.ahk

; ==============================================================================
; MODULE: Hotstrings Menu Row Clicks
; DESCRIPTION:
; Clicks two rows of the Hotstrings menu: the Magic key row, which must open its
; editor, and a language's « all sections » checkbox, which must switch that
; language alone on in the stored configuration.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ The Magic key row ========
; =====================================
; =====================================

_HMRC_MagicKeyRowOpensItsEditor() {
	global ScriptInformation, _MagicKeyEditorInputHook, _MagicKeyEditorGui
	HadInformation := IsSet(ScriptInformation)
	Prior := HadInformation ? ScriptInformation : false
	Seen := { title: "" }
	Ticks := 0
	; The click waits for the next typed key, so a timer observes the open editor
	; and closes it; the tick limit keeps a broken editor from hanging the suite.
	CloseEditor() {
		Ticks += 1
		if IsObject(_MagicKeyEditorInputHook) && IsObject(_MagicKeyEditorGui) {
			Seen.title := _MagicKeyEditorGui.Title
			SetTimer(, 0)
			_MagicKeyEditorStopOwned(_MagicKeyEditorInputHook)
		} else if Ticks > 500 {
			SetTimer(, 0)
		}
	}
	try {
		ScriptInformation := HadInformation ? Prior.Clone() : Map()
		ScriptInformation["MagicKey"] := "★"
		ScriptInformation["MagicKeyDefault"] := "★"
		Rows := _HS_MagicKeyRows()
		AssertEqual(1, Rows.Length, "Windows draws the Magic key row")
		SetTimer(CloseEditor, 10)
		Rows[1]["action"].Call()
		AssertTrue(InStr(Seen.title, t("dialog.magic_key.title")) > 0,
			"the click opens the Magic key editor, got « " . Seen.title . " »")
		AssertFalse(IsObject(_MagicKeyEditorInputHook), "a cancelled editor keeps no capture")
	} finally {
		SetTimer(CloseEditor, 0)
		if HadInformation
			ScriptInformation := Prior
		else
			ScriptInformation := unset
	}
}
Test("hotstrings menu: the Magic key row opens its editor (menu-row-click)",
	_HMRC_MagicKeyRowOpensItsEditor)





; ====================================================
; ====================================================
; ======= 2/ A language's « all sections » row =======
; ====================================================
; ====================================================

_HMRC_LanguageCheckboxSwitchesItsLanguage() {
	global SubMenus, _FmtCountCache, _I18nFlagExistsCache
	SavedMenus := IsSet(SubMenus) ? SubMenus : unset
	SavedCounts := IsSet(_FmtCountCache) ? _FmtCountCache : unset
	SavedFlags := IsSet(_I18nFlagExistsCache) ? _I18nFlagExistsCache : unset
	Packs := HotstringsLanguageCategories()
	Assert(Packs.Length >= 2, "one language to click and one to leave alone")
	Gates := Map("Hotstrings", true)
	for Pack in Packs
		for Cat in Pack["categories"]
			Gates[Cat["v1"]] := false
	try {
		SubMenus := Map(), _FmtCountCache := Map(), _I18nFlagExistsCache := Map()
		_HSCS_WithLiveConfig("[category_enabled]`nhotstrings = true`n", Gates, Check)
	} finally {
		SubMenus := IsSet(SavedMenus) ? SavedMenus : unset
		_FmtCountCache := IsSet(SavedCounts) ? SavedCounts : unset
		_I18nFlagExistsCache := IsSet(SavedFlags) ? SavedFlags : unset
	}
	Check(Fixture, Options, Calls) {
		global _HSLR_Active, _HSLR_RequestedGeneration, HSE_RebuildInProgress, _LegacyTopCategoryMap
		; The fixture maps only its own categories; the real languages join them.
		for Pack in Packs
			for Cat in Pack["categories"]
				_LegacyTopCategoryMap[Cat["v1"]] := "hotstrings." . Cat["v2"]
		; A click that had to restart the driver would restart the test run.
		Assert(_ConfigBuildHotstringIntentPlan("language", Packs[1], true).live,
			"the clicked language must apply in-process")
		Row := _MLG_FindRow([_HS_LanguageRows()[1]], t("menu.hotstrings.enable_all_sections"))
		Assert(Row is Map, "the language opens with its checkbox")
		AssertFalse(Row["checked"], "nothing of the language is on yet")
		SavedActive := _HSLR_Active, SavedRebuilding := HSE_RebuildInProgress
		Before := _HSLR_RequestedGeneration
		try {
			; A rebuild already running takes the request, so the click writes the
			; real configuration and asks for the rebuild without running one here.
			_HSLR_Active := true
			Row["action"].Call()
			AssertEqual(Before + 1, _HSLR_RequestedGeneration, "one click asks for one live rebuild")
		} finally {
			_HSLR_Active := SavedActive, HSE_RebuildInProgress := SavedRebuilding
			_HSLR_RequestedGeneration := Before
		}
		Parsed := TOML_ParseFreshFile(Fixture.path)
		for Cat in Packs[1]["categories"] {
			AssertTrue(_HSCS_Stored(Parsed, "category_enabled", _CategoryEnabledKey(Cat["v1"])),
				"the clicked language is switched on: " . Cat["v1"])
			for Path in _HS_SectionPaths("hotstrings." . Cat["v2"])
				AssertTrue(_HSCS_Stored(Parsed, Path), "every section of the language is selected: " . Path)
		}
		for Cat in Packs[2]["categories"]
			Assert(!Parsed["category_enabled"].Get(_CategoryEnabledKey(Cat["v1"]), false),
				"another language is left alone: " . Cat["v1"])
	}
}
Test("hotstrings menu: a language's checkbox switches that language on (menu-row-click)",
	_HMRC_LanguageCheckboxSwitchesItsLanguage)
