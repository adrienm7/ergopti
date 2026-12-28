; tests/unit/menu/builder/test_menu_init_about_rows.ahk

; ==============================================================================
; MODULE: Update Rows of the About Submenu, Row by Row
; DESCRIPTION:
; Every row the About submenu draws for the updates, in order: the version, the
; channel, then for a source run the grayed source check, the mode and the
; frequency, and when the last check ran, grayed; for an installed build the
; check-and-update row, the mode and the frequency, and when the last check
; ran, grayed.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMIAR_HasAction(Rows, Action) {
	for Row in Rows
		if Row.Get("action", 0) == Action
			return true
	return false
}

_TMIAR_Local() {
	Identity := Map("kind", "local", "version", "", "commit", "abcdef123")
	Rows := _MI_AboutUpdateRows(true, (*) => 0, () => Identity)
	Version := Updater_VersionRowLabel("local", "", "abcdef123")
	AssertEqual(Version, Rows[1]["label"], "the version row names the source build")
	AssertEqual(true, Rows[1].Get("disabled", false), "and opens nothing")
	Last := Rows[Rows.Length]
	AssertEqual(Updater_LastCheckRowLabel(0), Last["label"], "the last row says when a check last ran")
	AssertEqual(true, Last.Get("disabled", false), "and is no command")
	Mode := _MI_UpdateModeRow(0, true), Frequency := _MI_FrequencyPickerRow(0, true)
	AssertEqual(Mode["label"], Rows[Rows.Length - 2]["label"], "the mode comes before the frequency")
	AssertEqual(Frequency["label"], Rows[Rows.Length - 1]["label"])
	Source := Rows[Rows.Length - 3]
	AssertEqual("menu.about.source_run_reason", Source.Get("disabled_reason_key", ""),
		"the source check is drawn before them, grayed with why")
	AssertEqual(true, Source.Get("disabled", false))
	AssertFalse(_TMIAR_HasAction(Rows, Updater_OneClickUpdate), "a source run has no check-and-update row")
}
Test("about rows: a source run draws its version, source check, mode, frequency and last check", _TMIAR_Local)

_TMIAR_Installed() {
	global UPDATER_LATEST_RELEASE
	Saved := IsSet(UPDATER_LATEST_RELEASE) ? UPDATER_LATEST_RELEASE : ""
	Identity := Map("kind", "release", "version", "1.2.3", "commit", "abcdef123")
	try {
		UPDATER_LATEST_RELEASE := ""
		Rows := _MI_AboutUpdateRows(false, (*) => 0, () => Identity)
		Last := Rows[Rows.Length]
		AssertEqual(Updater_MenuLastCheckLabel(), Last["label"], "the last row says when a check last ran")
		AssertEqual(true, Last.Get("disabled", false), "and is no command")
		AssertEqual(_MI_UpdateModeRow(0, false)["label"], Rows[Rows.Length - 2]["label"], "the mode, then the frequency")
		AssertEqual(_MI_FrequencyPickerRow(0, false)["label"], Rows[Rows.Length - 1]["label"])
		AssertEqual(Updater_GetUpdateMenuLabel(), Rows[Rows.Length - 3]["label"], "after the check-and-update row")
	} finally UPDATER_LATEST_RELEASE := Saved
}
Test("about rows: an installed build draws its check, mode, frequency and last check", _TMIAR_Installed)
