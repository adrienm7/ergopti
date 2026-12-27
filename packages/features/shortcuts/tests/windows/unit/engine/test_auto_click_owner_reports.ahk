; tests/unit/shortcuts/engine/test_auto_click_owner_reports.ahk

; ==============================================================================
; MODULE: Anti-Sleep Presets Owner, Reports (Windows)
; DESCRIPTION:
; What shortcuts/engine/auto_click.ahk reports: why the document was not
; written, the reason a refused edit leaves, what it answers when no window is
; in front, and what a stopped run leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAOR_WriteReason(Folder, Lines) {
	DirCreate(Folder . "\auto_click\presets.json.partial\kept")
	AssertFalse(AutoClickEdit(KeepAwakePresetsSetActive, "vscode"))
	AssertTrue(_TACO_Logged(Lines, "The presets document could not be written: the sibling file "
		. _TACO_Index(Folder) . ".partial could not be written."), "the whole reason")
}
Test("anti-sleep owner: the log names the sibling file it could not write (auto-click-report-partial)",
	() => _TACO_With(_TAOR_WriteReason))

_TAOR_ReplaceReason(Folder, Lines) {
	DirCreate(_TACO_Index(Folder) . "\kept")
	AutoClickOwner.doc := KeepAwakePresetsLoad(_AutoClickShared("shortcuts\data\keep_awake_presets.json"), "")
	AssertFalse(AutoClickEdit(KeepAwakePresetsSetActive, "vscode"))
	Prefix := "[AutoClick] The presets document could not be written: the sibling file could not replace "
		. _TACO_Index(Folder) . " "
	Found := ""
	for Line in Lines {
		At := InStr(Line, Prefix, true)
		if At
			Found := RTrim(SubStr(Line, At + StrLen(Prefix)), " `r`n")
	}
	AssertTrue(RegExMatch(Found, "^\(error [1-9][0-9]*\)\.") == 1, "the system error number: <" . Found . ">")
}
Test("anti-sleep owner: the log gives the system error of a refused replace (auto-click-report-replace)",
	() => _TACO_With(_TAOR_ReplaceReason))

; An edit that refuses without saying why.
_TAOR_Silent(Doc, &Reason) {
	return false
}

_TAOR_NoReason(Folder, Lines) {
	AutoClickOwner.last_refusal := "old"
	AssertFalse(AutoClickEdit(_TAOR_Silent))
	AssertEqual("", AutoClickOwner.last_refusal, "no reason is made up")
	AssertTrue(_TACO_Logged(Lines, "Preset edit refused: reason=."))
}
Test("anti-sleep owner: a refusal without a reason leaves an empty one (auto-click-report-silent)",
	() => _TACO_With(_TAOR_NoReason))

_TAOR_Foreground() {
	Window := 0, Name := "a.exe"
	WIGetForegroundHwnd.DefineProp("Call", {Call: (Self, *) => Window})
	WIGetProcessName.DefineProp("Call", {Call: (Self, *) => Name})
	try {
		AssertEqual("", _AutoClickForeground(), "no window in front")
		Window := 11, Name := ""
		AssertEqual("", _AutoClickForeground(), "a window whose process cannot be named")
		Name := "a.exe"
		Front := _AutoClickForeground()
		AssertEqual(11, Front["window"])
		AssertEqual("a.exe", Front["app_id"])
	} finally {
		WIGetForegroundHwnd.DeleteProp("Call")
		WIGetProcessName.DeleteProp("Call")
	}
}
Test("anti-sleep owner: without a nameable window the foreground port answers nothing (auto-click-report-front)",
	_TAOR_Foreground)

_TAOR_Stopped(Scans, Lines) {
	AutoClickStart(_TACR_Plan())
	AutoClickStop()
	AssertEqual(0, AutoClickOwner.session, "no session is left")
	AssertEqual(0, AutoClickOwner.timer, "no timer is left")
}
Test("anti-sleep run: a stopped run leaves no session and no timer (auto-click-report-stopped)",
	() => _TACR_With(_TAOR_Stopped))
