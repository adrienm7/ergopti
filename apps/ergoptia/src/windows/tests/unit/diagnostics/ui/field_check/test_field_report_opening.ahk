; tests/unit/diagnostics/ui/field_check/test_field_report_opening.ahk

; ==============================================================================
; MODULE: Field Report Opening Tests
; DESCRIPTION:
; The field report window and its command as the driver starts them: the shipped
; collaborators, a machine without a web view and the line each outcome logs.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The Window =======
; =============================
; =============================

_FRO_Open(Heard, Built) {
	Loaded := []
	Manifest := WebViewHost.GetOwnPropDesc("_LoadManifest")
	WebViewHost.DefineProp("_LoadManifest", { Call: (*) => Loaded.Push(1) })
	Opened := () => (Heard.Push(FieldReportWindow.Open(_FRWE_Owner([]))),
		Heard.Push(IsObject(FieldReportWindow.Current) ? FieldReportWindow.Current.AppId : "none"))
	try _FRWE_Opening(Map(), Built, Opened)
	finally WebViewHost.DefineProp("_LoadManifest", Manifest)
	Heard.Push(Loaded.Length)
}

_FRO_Said() {
	Heard := []
	_FRO_Open(Heard, true)
	AssertEqual("1|field_report|1|", _CWL_Join(Heard))
	Said := _ENR_Logged()
	AssertContains(Said, "Opening the field report window…")
	AssertContains(Said, "Field report window opened.")
	AssertFalse(InStr(Said, "could not"))
	_FRO_Open(Heard, false)
	AssertContains(_ENR_Logged(), "The field report window could not open.")
	_FRO_Open(Heard, "raise")
	AssertContains(_ENR_Logged(), "The field report window could not be created: no web view.")
}
Test("field report opening: the window says how it opened (field-report-opening-said)", _LEX_Isolated.Bind(_FRO_Said))

_FRO_NoWebView() {
	Asked := [], Heard := []
	Refuse := (Self, Name) => (Asked.Push(Name), false)
	_LXO_With(WebView_RequireAvailable, Refuse, () => AssertEqual(false, FieldReportWindow.Open(_FRWE_Owner(Heard))))
	AssertEqual("field report window|", _CWL_Join(Asked), "the notice names the window")
	AssertEqual(0, Heard.Length, "no window is bound to the run")
}
Test("field report opening: without a web view nothing is opened (field-report-opening-no-view)", _FRO_NoWebView)

_FRO_Explorer() {
	Refuse := () => AssertEqual(false, _FieldReport_OpenFolder("D:\none"))
	_LXO_With(ShellRunner_OpenFolder, _CWRU_Throw.Bind("no shell"), Refuse)
	AssertContains(_ENR_Logged(), "Explorer could not open the results folder: no shell")
}
Test("field report opening: a folder that cannot be shown is logged (field-report-opening-folder)",
	_LEX_Isolated.Bind(_FRO_Explorer))





; ==============================
; ==============================
; ======= 2/ The Command =======
; ==============================
; ==============================

_FRO_Defaults() {
	Deps := _FieldReport_DefaultDeps(), Asked := []
	_LXO_With(Ui_MsgBox, (Self, Args*) => Asked.Push(_CWL_Join(Args)), () => Deps["busy"].Call("words"))
	AssertEqual("words|" . t(FIELD_REPORT_TITLE) . "|Icon!|", Asked[1])
	AssertTrue(HasMethod(Deps["window"], "Call"))
	_LXO_With(HealthCheck_ReportFieldRun, (Self, Args*) => Asked.Push(_CWL_Join(Args)),
		() => Deps["effects"]["issue"].Call("line", "text"))
	AssertEqual("line|text|", Asked[2])
}
Test("field report opening: the shipped collaborators (field-report-opening-defaults)", _FRO_Defaults)

_FRO_Run() {
	return Map("request_id", "app-9", "dir", "D:\k", "steps", [], "not_run", [])
}

_FRO_Command() {
	Box := _FRC_Box(), Armed := [], Asked := []
	Deps := _FRC_Deps(_FRC_Fake(_FRO_Run()), Box)
	Deps["ask"] := (Args*) => Asked.Push(Args)
	try {
		AssertTrue(FieldReport_Command(Deps))
		_LXO_With(TimerArmOneShotMs, (Self, Fn, Ms) => Armed.Push([Fn, Ms]), () => Box.Progress.Ports["confirm_stop"].Call(0))
		AssertEqual(1, Armed[1][2], "asked at once, from its own thread")
		Armed[1][1].Call()
		AssertEqual(t("field_report.confirm_stop.body"), Asked[1][2])
	} finally _FieldReport_SetBusy(false)
	AssertContains(_ENR_Logged(), "In-app field report started…")
}
Test("field report opening: the command starts a run and can ask to stop it (field-report-opening-command)",
	_LEX_Isolated.Bind(_FRO_Command))

_FRO_Refused() {
	Box := _FRC_Box(), Deps := _FRC_Deps(0, Box)
	Deps["session"] := _FRC_Raise
	FieldReport_Command(Deps)
	AssertContains(_ENR_Logged(), "The field report cannot run: no field run session or coverage (not available).")
	FieldReport_Command(_FRC_Deps(_FRC_Fake(0, "duplicate_request"), Box))
	AssertContains(_ENR_Logged(), "The field report refused by the field run session: duplicate_request.")
}
Test("field report opening: a refused start is logged with its reason (field-report-opening-refused)",
	_LEX_Isolated.Bind(_FRO_Refused))

_FRO_Unseen() {
	Box := _FRC_Box(), Session := _FRC_Fake(_FRO_Run()), Deps := _FRC_Deps(Session, Box)
	Deps["window"] := (*) => false
	try {
		AssertTrue(FieldReport_Command(Deps))
		Session.Observer["finished"].Call(Map("request_id", "app-9", "interrupted", true), "D:\k")
	} finally _FieldReport_SetBusy(false)
	Said := _ENR_Logged()
	AssertContains(Said, "The field report window could not open; the run stops.")
	AssertContains(Said, "its window is gone (window_unavailable).")
	AssertContains(Said, "The field report window is not open; the report opens in a dialog.")
	AssertEqual(1, Box.Shown.Length)
}
Test("field report opening: a run without a window stops and shows its report (field-report-opening-unseen)",
	_LEX_Isolated.Bind(_FRO_Unseen))

_FRO_Interrupted() {
	Asked := 0
	Nothing := (*) => (Asked += 1, 0)
	_LXO_With(FieldRun_TakeInterruptedInApp, Nothing, () => AssertEqual(false, FieldReport_ShowInterruptedRun()))
	AssertEqual(1, Asked, "the last run is looked for")
	AssertFalse(InStr(_ENR_Logged(), "could not be read"))
}
Test("field report opening: the start looks for an interrupted run (field-report-opening-interrupted)",
	_LEX_Isolated.Bind(_FRO_Interrupted))
