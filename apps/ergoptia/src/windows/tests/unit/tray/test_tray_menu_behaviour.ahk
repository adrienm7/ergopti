; tests/unit/tray/test_tray_menu_behaviour.ahk

; ==============================================================================
; MODULE: Tray Menu Boot Owner Behaviour
; DESCRIPTION:
; The gesture auto-configure row's outcomes and the category tables the tray
; owner declares. The configuration is made to fail on a refused backup, so
; no touchpad value is ever written.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Points the touchpad owner at a private folder holding a backup it must refuse,
; so the real auto-configure fails before writing any value.
_TMB_WithRefusedBackup(Scenario) {
	global _ConfigDir, _AhkSubDir
	HadDir := IsSet(_ConfigDir), HadSub := IsSet(_AhkSubDir)
	SavedDir := HadDir ? _ConfigDir : "", SavedSub := HadSub ? _AhkSubDir : ""
	Root := A_Temp . "\tmb_fixture_" . A_TickCount . "_" . A_ScriptHwnd . "\"
	DirCreate(Root)
	_ConfigDir := Root, _AhkSubDir := ""
	Dialogs := []
	TestMsgBoxResponder((Text, Title, Options) => (Dialogs.Push({Text: Text, Title: Title, Options: Options}), ""))
	try {
		FileAppend("not a backup`n", TouchpadRegistryBackupPath(), "UTF-8")
		Scenario.Call(Dialogs)
	} finally {
		TestMsgBoxResponder("")
		_ConfigDir := HadDir ? SavedDir : unset
		_AhkSubDir := HadSub ? SavedSub : unset
		DirDelete(Root, true)
	}
}





; =========================================
; =========================================
; ======= 2/ Gesture auto-configure =======
; =========================================
; =========================================

_TMB_AssertErrorDialog(Dialog) {
	AssertEqual(t("dialog.gestures.auto_configure_error"), Dialog.Text)
	Assert(InStr(Dialog.Title, t("common.error_title")), "the dialog is captioned as an error")
	AssertEqual("Icon!", Dialog.Options)
}

_TMB_DoneScenario(Dialogs) {
	_GestureAutoConfigureActionDone(true)
	AssertEqual(0, Dialogs.Length, "success is shown by the menu status alone")
	_GestureAutoConfigureActionDone(false)
	AssertEqual(1, Dialogs.Length, "a failed restart is told")
	_TMB_AssertErrorDialog(Dialogs[1])
}
Test("tray menu: the auto-configure completion reports failures only",
	_TMB_WithRefusedBackup.Bind(_TMB_DoneScenario))

_TMB_FailureScenario(Dialogs) {
	GestureAutoConfigureAction()
	AssertEqual(1, Dialogs.Length, "a configuration that could not start is told")
	_TMB_AssertErrorDialog(Dialogs[1])
}
Test("tray menu: an auto-configure that cannot start shows the error",
	_TMB_WithRefusedBackup.Bind(_TMB_FailureScenario))

_TMB_PausedScenario(Dialogs) {
	Previous := A_IsSuspended
	Suspend(true)
	try GestureAutoConfigureAction()
	finally Suspend(Previous)
	AssertEqual(0, Dialogs.Length, "a paused driver does not attempt the configuration")
}
Test("tray menu: auto-configure is refused while paused",
	_TMB_WithRefusedBackup.Bind(_TMB_PausedScenario))





; ==================================
; ==================================
; ======= 3/ Category tables =======
; ==================================
; ==================================

_TMB_FlatCategories() {
	global _FLAT_HOTSTRING_V1_CATS, _V1CatToV2CatMap, _LegacyTopCategoryMap, HotstringCategories
	AssertEqual(5, _FLAT_HOTSTRING_V1_CATS.Length)
	AssertEqual(_FLAT_HOTSTRING_V1_CATS.Length, _V1CatToV2CatMap.Count, "one v2 name per flat category")
	for Category in _FLAT_HOTSTRING_V1_CATS
		AssertEqual(_LegacyTopCategoryMap[Category], "hotstrings." . _V1CatToV2CatMap[Category],
			Category . " reaches the same section through both tables")
	Catalogue := Map()
	for Category in MenuManifest_LoadHotstringGroups().all
		Catalogue[Category] := true
	AssertEqual(Catalogue.Count, HotstringCategories.Length, "the tray lists the shared catalogue's categories")
	for Category in HotstringCategories
		AssertTrue(Catalogue.Has(Category), Category)
}
Test("tray menu: flat hotstring categories agree between the two section tables", _TMB_FlatCategories)
