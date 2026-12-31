; tests/unit/diagnostics/ui/error_dialog/test_window_words.ahk

; ==============================================================================
; MODULE: Error Window Word Tests
; DESCRIPTION:
; What the error window logs as it starts, is set, closes and refuses; the report it
; builds from a machine that answers little, and the actions of its page.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ The Setting =======
; ==============================
; ==============================

_EDWW_Start() {
	global _ED_Policy
	_EDX_Init(0)
	Said := _EDX_Logged()
	AssertTrue(RegExMatch(Said, "\[START\] \[ErrorDialog\] Initiali\w+ the error window…") > 0)
	AssertContains(Said, "[SUCCESS] [ErrorDialog] Error window ready (disabled).")
	Read := (Raw) => _LXO_Message(_ErrorDialog_ReadSetting.Bind(Map("script", Map("show_error_dialog", Raw))))
	AssertEqual("script.show_error_dialog must be a boolean.", Read(2))
	for Entry in [0, Map()]
		_LXO_With(ManifestFindEntryByPath, ((Answer, Args*) => Answer).Bind(Entry), () => AssertEqual(
			"The features manifest declares no default for script.show_error_dialog.",
			_LXO_Message(_ErrorDialog_ReadSetting.Bind(Map()))))
}
Test("error window words: it says how it started (error-words-start)", _EDX_Isolated.Bind(_EDWW_Start))

_EDWW_Setting() {
	global LOGGER_MIN_LEVEL
	Saved := LOGGER_MIN_LEVEL, Asked := [], Rebuilt := []
	LOGGER_MIN_LEVEL := "DEBUG", _LoggerRefreshFastFlags()
	Commit := (Accepted) => (Path, Updates, What, Args*) => (Asked.Push(What . " " . Updates[1].Value), Accepted)
	Set(Enabled, Accepted, Rebuild := 0) => _HCPW_WithStubs([[ConfigCommitUpdates, Commit(Accepted)],
		[RebuildTrayMenu, (*) => Rebuilt.Push("menu")]], () => ErrorDialog_SetEnabled(Enabled, , , Rebuild))
	try {
		AssertEqual(true, Set("yes", true))
		AssertEqual(true, Set(0, true, (*) => Rebuilt.Push("given")))
		AssertEqual(false, Set(1, false))
	} finally LOGGER_MIN_LEVEL := Saved, _LoggerRefreshFastFlags()
	AssertEqual("the error window setting 1|the error window setting 0|the error window setting 1|", _CWL_Join(Asked))
	AssertEqual("menu|given|", _CWL_Join(Rebuilt), "the menu is drawn again after a saved setting only")
	Said := _EDX_Logged()
	AssertContains(Said, "Error window enabled.")
	AssertContains(Said, "Error window disabled.")
	AssertContains(Said, "The error window setting could not be saved; it is unchanged.")
}
Test("error window words: a changed setting is said, saved and drawn (error-words-setting)",
	_EDX_Isolated.Bind(_EDWW_Setting))





; =============================
; =============================
; ======= 2/ The Errors =======
; =============================
; =============================

_EDWW_Errors() {
	global _ED_Session, _ED_WebView, _ED_ResetDone, _ED_WindowEpoch, _ED_Policy, _ED_Enabled, _ED_PendingRecord
	Timers := _EDX_Init(), Decided := []
	Decide(Self, State, Policy, Error) {
		Decided.Push(Error)
		return Func.Prototype.Call.Call(Self, State, Policy, Error)
	}
	Clock := (*) => 5000
	_LXO_With(ErrorPolicy_Decide, Decide, () => _LXO_With(_HealthCheck_NowMs, Clock, () => ErrorDialog_OnError("A", "one", 12, 34)))
	AssertEqual(5, Decided[1]["at"], "seconds")
	AssertEqual(true, Decided[1]["enabled"])
	AssertEqual("String String", Type(_ED_PendingRecord["message"]) . " " . Type(_ED_PendingRecord["time"]))
	AssertEqual("error", _ED_PendingRecord["kind"])
	AssertEqual(-Max(1, _ED_Policy["present_delay_ms"]), Timers[1].Period)
	ErrorDialog_OnError("B", "two", "two", "t")
	AssertEqual(1, Timers.Length, "no page to tell yet")
	Page := _EDX_Page()
	_ED_WebView := Page, _ED_ResetDone := false, _ED_Session := Map("epoch", _ED_WindowEpoch)
	ErrorDialog_OnError("C", "three", "three", "t")
	AssertEqual(-1, Timers[2].Period)
	Timers[2].Fn.Call()
	AssertEqual(_EDLGM_Sent('{"type":"more","count":2}'), Page.Scripts[1])
	_ErrorDialog_CloseWindow()
	Shortest := _ED_Policy.Clone(), Shortest["present_delay_ms"] := 0, _ED_Policy := Shortest
	ErrorDialog_OnError("D", "four", "four", "t")
	AssertEqual(-1, Timers[3].Period, "a policy without a delay still leaves the logging call first")
	AssertContains(_EDX_Logged(), "[INFO] [ErrorDialog] Error window closed.")
}
Test("error window words: each error is decided, then told to the open page (error-words-errors)",
	_EDX_Isolated.Bind(_EDWW_Errors))

_EDWW_Ready() {
	global _DriverBootPhase, _DriverStartupSmokeDir, _ED_PendingRecord
	Timers := _EDX_Init(), Opened := []
	Record := Map("module", "m"), _ED_PendingRecord := Record
	Present := () => _LXO_With(_ErrorDialog_Open, (Self, Given) => Opened.Push(Given == Record), _ErrorDialog_Present.Bind(Record))
	_DriverBootPhase := "ready", _DriverStartupSmokeDir := ""
	Present()
	_DriverStartupSmokeDir := unset
	Present()
	AssertEqual("1|1|", _CWL_Join(Opened))
	_LXO_With(ReloadTerminalHandoffActive, (*) => true, Present)
	_DriverBootPhase := unset
	Present()
	AssertEqual(2, Opened.Length, "neither in a reload nor before the boot")
	AssertEqual(2, Timers.Length, "it looks again later")
}
Test("error window words: a ready driver opens the window (error-words-ready)", _EDX_Isolated.Bind(_EDWW_Ready))





; =============================
; =============================
; ======= 3/ The Report =======
; =============================
; =============================

_EDWW_Bare() {
	Snapshot := Map("driver", "windows", "schema_version", 2, "detailed", false, "generated_at", 7,
		"sections", Map("paths", Map("errors_today", "D:\e.log")))
	Composed := [], Completed := []
	Compose := (Self, Error, Identity) => (Composed.Push(Error, Identity), "report")
	Record := Map("kind", "error", "module", "m", "message", "x", "time", "t")
	Build := () => _ErrorDialog_BuildReport(Record, (*) => Snapshot, (*) => Completed.Push(1))
	Fields := _LXO_With(ErrorReport_Compose, Compose, Build)
	AssertEqual(0, Completed.Length)
	Identity := Composed[2]
	AssertEqual("unknown||unknown|windows|7|0|0|", _CWL_Join([Identity["version"], Identity["commit"], Identity["os"],
		Identity["driver"], Identity["generated_utc"], Identity["warn_count"], Identity["err_count"]]))
	AssertEqual(0, Composed[1]["recent"].Length)
	AssertEqual("report", Fields["report"])
	Snapshot["probes"] := Map("configuration", Map())
	_LXO_With(ErrorReport_Compose, Compose, Build)
	AssertEqual(0, Completed.Length, "a probe without a state is not pending")
	Snapshot["sections"].Delete("paths")
	AssertEqual("The file this error is logged in is unknown.", _LXO_Message(Build))
}
Test("error window words: a machine that answers little is described as unknown (error-words-bare)", _EDWW_Bare)

_EDWW_Shipped() {
	Record := Map("kind", "error", "module", "updater", "message", "x", "time", "t"), Asked := []
	Answer := (Args*) => (Asked.Push(Args), Map("ok", true))
	Build := (*) => Map("snapshot", _EDLGM_Snapshot(), "config", HealthCheck_Config(), "paths", Map("p", 1))
	_HCPW_WithStubs([[_ErrorDialog_BuildReport, Build], [HealthCheck_PerformAction, Answer]],
		() => AssertEqual(true, ErrorDialog_Report(Record)))
	AssertEqual("report", Asked[1][1]["action"])
	AssertEqual(1, Asked[1][2]["p"])
	AssertEqual(0, Asked[1][4], "no page asked for it")
	Titles := []
	_LXO_With(Gui_Create, (Self, Args*) => Titles.Push(_CWL_Join(Args)), _ErrorDialog_NewWindow)
	AssertEqual("+Resize +MinSize440x320|" . t("common.error_title") . "|", Titles[1])
	Boxes := []
	_LXO_With(Ui_MsgBox, (Self, Args*) => Boxes.Push(Args), () => _ErrorDialog_AnnounceWithoutWindow(Record, Map(), "why"))
	AssertEqual("Iconx", Boxes[1][3])
	AssertEqual(t("error_dialog.heading") . "`n`nx", Boxes[1][1], "no file is named without its path")
}
Test("error window words: another window's report goes the same way (error-words-shipped)",
	_EDX_Isolated.Bind(_EDWW_Shipped))





; ===========================
; ===========================
; ======= 4/ The Page =======
; ===========================
; ===========================

_EDWW_Page() {
	global _ED_WindowEpoch, _ED_Session
	Page := _EDLGM_Session(), Performed := []
	Perform := (Args*) => (Performed.Push(Args), Map("ok", true))
	for Name in ["copy", "report", "open_log"]
		_ErrorDialog_HandleMessage(_ED_WindowEpoch, '{"action":"' . Name . '"}', Perform)
	AssertEqual("copy|report|open_path|", _CWL_Join([Performed[1][1]["action"], Performed[2][1]["action"], Performed[3][1]["action"]]))
	Shared := HealthCheck_ShareDocument(_ED_Session["snapshot"], _ED_Session["config"]["schema"])
	AssertEqual(Shared["text"], Performed[1][1]["text"])
	AssertEqual(Shared["text"], Performed[2][1]["text"])
	AssertTrue(Performed[2][1]["fields"] is Map)
	AssertEqual("errors_today", Performed[3][1]["id"])
	AssertTrue(Performed[1][2] == _ED_Session["paths"] && Performed[1][5] == _ED_Session["snapshot"])
	AssertEqual(0, Performed[1][4])
	AssertContains(_EDX_Logged(), "[INFO] [ErrorDialog] Error window action: open_log.")
	_HCPW_WithStubs([[HealthCheck_PerformAction, Perform]],
		() => _ErrorDialog_HandleMessage(_ED_WindowEpoch, '{"action":"copy"}'))
	AssertEqual(4, Performed.Length, "the shipped action when none is given")
	Names := []
	_HCPW_WithStubs([[WebView_RunScriptAsync, (View, Script, Name) => Names.Push(Name)]], () => _ErrorDialog_Send(_ED_WindowEpoch, "1"))
	AssertEqual("ErrorDialog", Names[1])
	_LXO_With(_ErrorDialog_InitJson, _CWRU_Throw.Bind("no report"), () => _ErrorDialog_HandleMessage(_ED_WindowEpoch, "ready"))
	AssertTrue(RegExMatch(_EDX_Logged(), "The error window could not be initiali\w+: no report") > 0)
}
Test("error window words: each action acts on the report the host holds (error-words-page)",
	_EDX_Isolated.Bind(_EDWW_Page))

_EDWW_Late() {
	global _ED_WindowEpoch, _ED_Session, _ED_ResetDone, LOGGER_MIN_LEVEL
	Page := _EDLGM_Session(), Performed := [], Handled := []
	Perform := (Args*) => (Performed.Push(1), Map("ok", true))
	Session := _ED_Session
	; The window closes while the text to copy is prepared.
	Closing := (Self, Args*) => (_ErrorDialog_CloseWindow(), Map("text", "t", "fields", Map()))
	_LXO_With(HealthCheck_ShareDocument, Closing, () => _ErrorDialog_Perform(_ED_WindowEpoch, "copy", Perform))
	_ErrorDialog_Perform(_ED_WindowEpoch, "copy", Perform)
	AssertEqual(0, Performed.Length, "nothing is copied for a closed window")
	Epoch := _ED_WindowEpoch, _ED_ResetDone := false, _ED_Session := Session
	Read := (Self) => (_ED_ResetDone := true, "ready")
	Args := {}, Args.DefineProp("TryGetWebMessageAsString", { Call: Read })
	Receive := (Given) => _LXO_With(_ErrorDialog_HandleMessage, (Self, Args*) => Handled.Push(_CWL_Join(Args)), () => (
		_ErrorDialog_OnWebMessage(Epoch, 0, Given), SetTimer(() => Handled.Push("later"), -1), _CRWT_WaitUntil(() => Handled.Length
			&& Handled[Handled.Length] == "later")))
	Receive(Args)
	AssertEqual("later|", _CWL_Join(Handled), "a window closed while its message is read")
	_ED_ResetDone := false, Handled.Length := 0
	Saved := LOGGER_MIN_LEVEL, LOGGER_MIN_LEVEL := "DEBUG", _LoggerRefreshFastFlags()
	try {
		Receive(_EDLGM_Args("ready", []))
		AssertFalse(InStr(_EDX_Logged(), "arrived while suspended"))
		Suspend(true)
		_ErrorDialog_OnWebMessage(Epoch, 0, _EDLGM_Args("ready", []))
	} finally Suspend(false), LOGGER_MIN_LEVEL := Saved, _LoggerRefreshFastFlags()
	AssertEqual(Epoch . "|ready|", Handled[1])
	AssertContains(_EDX_Logged(), "An error window message arrived while suspended; the window stays usable.")
}
Test("error window words: a message that comes as the window closes (error-words-late)",
	_EDX_Isolated.Bind(_EDWW_Late))
