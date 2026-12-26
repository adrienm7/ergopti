; tests/unit/layouts/layout_manager/test_composer_check_records_behaviour.ahk

; ==============================================================================
; MODULE: Composer Check Records Behavior
; DESCRIPTION:
; What a check leaves behind it: the message of a refused step, one record per
; step, nothing after a settled run, a log line for every failure, the tray tip
; of a copied report and the controls of its window.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Fn and returns what it raised.
_LCKR_Raised(Fn) {
	try Fn.Call()
	catch as Err
		return Err
	return 0
}

; Runs Fn and returns every line it logged.
_LCKR_Logged(Fn) {
	global _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED
	Lines := []
	SavedSink := _LOGGER_TEST_SINK, SavedInfo := _LOGGER_INFO_ENABLED
	LoggerSetTestSink((Line) => Lines.Push(Line))
	_LOGGER_INFO_ENABLED := true
	try Fn.Call()
	finally {
		_LOGGER_TEST_SINK := SavedSink
		_LOGGER_INFO_ENABLED := SavedInfo
	}
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}





; ==========================
; ==========================
; ======= 2/ Records =======
; ==========================
; ==========================

_LCKR_Messages() {
	Report := ComposerCheck_NewReport()
	AssertContains(_LCKR_Raised(() => ComposerCheck_Step(Report, "", "pass")).Message, "needs an identity")
	Unknown := _LCKR_Raised(() => ComposerCheck_Step(Report, "a", "done"))
	AssertContains(Unknown.Message, "Unknown composer check step state")
	ComposerCheck_Step(Report, "a", "pass")
	AssertContains(_LCKR_Raised(() => ComposerCheck_Step(Report, "a", "pass")).Message, "recorded twice: a")
}
Test("composer check records: a refused step says why", _LCKR_Messages)

_LCKR_Once() {
	Run := { Report: ComposerCheck_NewReport(), Settled: false, Deps: Map(), OnDone: (*) => 0 }
	_ComposerCheck_Record(Run, "composer_mode", "info", "fresh")
	_ComposerCheck_Record(Run, "composer_mode", "fail", "late")
	AssertEqual(1, Run.Report["steps"].Length, "a late record of the same step is ignored")
	AssertEqual("info", Run.Report["steps"][1]["state"])
}
Test("composer check records: a step is recorded once", _LCKR_Once)

_LCKR_Settled() {
	Calls := []
	Run := { Report: ComposerCheck_NewReport(), Settled: true, Deps: Map(), Fresh: true,
		OnDone: (Report) => Calls.Push(Report) }
	Result := Map("action", "composer_save", "ok", false, "code", "late")
	_ComposerCheck_OnSaved(Run, Result)
	_ComposerCheck_OnRemoved(Run, Result)
	_ComposerCheck_Finish(Run)
	AssertEqual(0, Run.Report["steps"].Length, "a settled run takes no more steps")
	AssertEqual(0, Calls.Length, "and reports nothing again")
}
Test("composer check records: a settled run ignores what arrives late", _LCKR_Settled)

_LCKR_Defaults() {
	global _ConfigDir
	Deps := _ComposerCheck_Deps(0)
	AssertEqual(_ConfigDir, Deps["config_dir"])
	AssertEqual(LayoutRegistry_LocalDir(_ConfigDir), Deps["local_dir"])
	AssertTrue(Deps["selected"] == KeylayoutEmulation_SelectedId)
	Selected := () => "mine"
	Run := { Deps: Map("config_dir", "C:\c\", "local_dir", "C:\l\", "selected", Selected) }
	Host := _ComposerCheck_HandleDeps(Run, "composer_save", (*) => 0)
	AssertTrue(Host["selected"] == Selected, "the composer asks the run which layout is selected")
}
Test("composer check records: the collaborators a run hands on", _LCKR_Defaults)





; =======================
; =======================
; ======= 3/ Logs =======
; =======================
; =======================

_LCKR_Busy() {
	global _ComposerCheckBusy
	Saved := _ComposerCheckBusy
	_ComposerCheckBusy := true
	try AssertContains(_LCKR_Logged(() => ComposerCheck_Run((*) => 0)), "another one is still running")
	finally _ComposerCheckBusy := Saved
}
Test("composer check records: a refused run is logged", _LCKR_Busy)

_LCKR_Failure(Overrides) {
	Seen := []
	return _LCKR_Logged(() => ComposerCheck_Run((*) => 0, _LKB_Deps(Seen, Overrides)))
}

_LCKR_RefusingHandle(Action, Payload, HostDeps) {
	_LKB_Answer(HostDeps, Action, 0, "refused_here")
	return true
}

_LCKR_SaveThenRefuse(Action, Payload, HostDeps) {
	_LKB_Answer(HostDeps, Action, Action == "composer_save", "kept_here")
	return true
}

_LCKR_FailureLogs() {
	for Overrides, Wanted in Map(
		Map("fixture", _LKB_Raise), "check composition cannot be read: raised by the test",
		Map("installed", _LKB_Raise), "installed layouts cannot be read: raised by the test",
		Map("handle", _LCKR_RefusingHandle), "was not installed (refused_here)",
		Map("read_local", _LKB_Raise), "fails its record: raised by the test",
		Map("ready", _LKB_Raise), "would refuse the installed composition: raised by the test",
		Map("handle", _LCKR_SaveThenRefuse), "was not removed (kept_here)",
		Map("handle", _LKB_Raise), "composer check raised: raised by the test")
		AssertContains(_LCKR_Failure(Overrides), Wanted)
}
Test("composer check records: each failure of a run is logged", _LCKR_FailureLogs)





; ==================================
; ==================================
; ======= 4/ Copy and window =======
; ==================================
; ==================================

_LCKR_Copy() {
	global _NotifierDisplaySink
	Saved := _NotifierDisplaySink
	Shown := []
	_NotifierDisplaySink := (Message, Title, Flag) => (Shown.Push(Map("message", Message,
		"title", Title, "flag", Flag)), 1)
	try {
		Refused := _LCKR_Logged(() => ComposerCheck_CopyReport("a", (Text) => false))
		AssertContains(Refused, "the clipboard refused the write")
		AssertEqual(0, Shown.Length, "a refused copy announces nothing")
		AssertContains(_LCKR_Logged(() => ComposerCheck_CopyReport("a", (Text) => true)),
			"Report copied to the clipboard")
		AssertEqual(1, Shown.Length)
		AssertEqual(t("field_check.copied"), Shown[1]["message"])
		AssertEqual(t("menu.debug.composer_check"), Shown[1]["title"], "titled after the check")
		AssertEqual(0, Shown[1]["flag"] & NOTIFIER_MUTE_FLAG, "with a sound")
	} finally _NotifierDisplaySink := Saved
}
Test("composer check records: a copied report is announced", _LCKR_Copy)

_LCKR_Controls() {
	Saved := A_DetectHiddenWindows
	Hwnd := 0
	try {
		_ComposerCheck_ShowWindow("caption of the report", "body")
		Hwnd := WinWait(WindowTitle("caption of the report") . " ahk_class AutoHotkeyGUI", ,
			TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000)
		Window := "ahk_id " . Hwnd
		AssertEqual("caption of the report", ControlGetText("Static1", Window), "the box is named")
		ControlGetPos(, , &EditWidth, &EditHeight, "Edit1", Window)
		AssertTrue(Abs(EditWidth - 560 * A_ScreenDPI // 96) <= 2, "a box wide enough for a report line")
		AssertTrue(EditHeight > 100 * A_ScreenDPI // 96, "and several lines high")
		AssertTrue(ControlGetStyle("Edit1", Window) & 0x0800, "read only")
		AssertTrue(ControlGetStyle("Edit1", Window) & 0x0080, "its long lines are not wrapped")
		ControlGetPos(&CopyX, &CopyY, &CopyWidth, , "Button1", Window)
		ControlGetPos(&CloseX, &CloseY, &CloseWidth, , "Button2", Window)
		AssertTrue(Abs(CopyWidth - 140 * A_ScreenDPI // 96) <= 2)
		AssertEqual(CopyWidth, CloseWidth)
		AssertEqual(CopyY, CloseY, "the two buttons share a row")
		AssertTrue(Abs(CloseX - CopyX - CopyWidth - 10 * A_ScreenDPI // 96) <= 2)
		AssertTrue((ControlGetStyle("Button1", Window) & 0xF) == 1, "copying is the default button")
		WinClose(Window)
		DetectHiddenWindows(true)
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while WinExist(Window) && A_TickCount < Deadline
			Sleep(10)
		AssertFalse(WinExist(Window), "closing destroys the window, it does not only hide it")
	} finally {
		DetectHiddenWindows(true)
		if Hwnd && WinExist("ahk_id " . Hwnd)
			WinKill("ahk_id " . Hwnd)
		DetectHiddenWindows(Saved)
	}
}
Test("composer check records: the report window holds a named, readable box", _LCKR_Controls)
